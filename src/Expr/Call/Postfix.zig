const std = @import("std");

const Check = @import("../../Check.zig");
const Codegen = @import("../../Codegen.zig");
const Expr = @import("../../Expr.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const Parser = @import("../../Parser.zig");
const Typ = @import("../../typ.zig").Typ;
const Val = @import("../../val.zig").Val;

args: []Expr,
context: Expr.Call.Context,

const Postfix = @This();

pub fn parse(ctx: *Parser) !Postfix {
    try ctx.expect(.parl, .quiet);
    const args = try ctx.sep(Expr.parse, .{.loud});
    const location = Location.get(ctx);
    const prev = ctx.tokens[ctx.cursor - 1].lexeme;
    const endmode: Parser.Mode = if (prev == .comma or prev == .parl) .quiet else .loud;
    try ctx.expect(.parr, endmode);
    const context = try ctx.maybe(Expr.Call.Context.parse, .{}) orelse
        Expr.Call.Context{ .fields = &.{} };
    ctx.tmp_location = location;
    return .{
        .args = args,
        .context = context,
    };
}

pub fn check(
    self: Postfix,
    sur: struct {
        callee: Typ,
        mfirst: ?Expr.Checked,
        hint: Typ,
        location: Location,
    },
    ctx: Check.Fun,
) !Expr.Info {
    const fun = sur.callee.getFun(sur.location, &ctx.s.failer) orelse {
        for (self.args) |*arg| {
            _ = try arg.check(.{}, ctx);
        }
        return .{
            .typ = .err,
            .mutable = false,
        };
    };
    // to propagate hint to generics
    _ = fun.ret_typ.unifyOrNull(sur.hint, .active);
    var params = fun.params;
    if (sur.mfirst) |first| {
        params = fun.params[1..];
        var fstyp = first.info.typ;
        if (fun.params[0] == .ptr and first.info.typ != .ptr) {
            fstyp = .{ .ptr = .{
                .typ = try Typ.memo.box(first.info.typ, ctx.arena),
                .mutable = first.info.mutable,
            } };
            if (first.info.mutable) {
                try first.expr.markMutable(ctx.global());
                const ptr = try ctx.arena.allocator().create(Expr.Ptr);
                ptr.* = .{ .expr = first.expr.* };
                first.expr.kind = .{ .ptr = ptr };
            }
        }
        _ = fstyp.unify(fun.params[0], first.expr.location, &ctx.s.failer);
    }
    var args = self.args;
    if (self.args.len != params.len) {
        ctx.s.failer.wrongCount(sur.location, params.len, self.args.len);
        if (params.len < self.args.len) {
            args = self.args[0..params.len];
        } else {
            params = params[0..args.len];
        }
    }
    for (args, params) |*arg, param| {
        const info = try arg.check(.{ .typ = param }, ctx);
        _ = info.typ.unify(param, arg.location, &ctx.s.failer);
    }
    var defined: std.StringHashMap(Location) = .init(ctx.gpa);
    defer defined.deinit();
    for (self.context.fields) |*field| {
        for (fun.context) |param| {
            if (std.mem.eql(u8, field.name, param.name)) {
                const info = try field.expr.check(.{ .typ = param.typ }, ctx);
                _ = info.typ.unify(param.typ, field.expr.location, &ctx.s.failer);
                if (defined.get(param.name)) |prev| {
                    ctx.s.failer.alreadyDeclared(field.location, param.name, prev);
                } else {
                    try defined.put(param.name, field.location);
                }
                break;
            }
        } else {
            _ = try field.expr.check(.{}, ctx);
            ctx.s.failer.fail(field.location, "unused context", .{});
        }
    }
    for (fun.context) |param| {
        if (!defined.contains(param.name)) {
            for (ctx.header.context) |outer| {
                if (std.mem.eql(u8, outer.name, param.name)) {
                    _ = outer.typ.unify(param.typ, sur.location, &ctx.s.failer);
                    const item = try Item.Info.getNamed(outer.name, ctx.global());
                    item.?.used = true;
                    break;
                }
            } else {
                ctx.s.failer.notInit(sur.location, param.name, "ctx");
            }
        }
    }
    return .{
        .typ = fun.ret_typ.*,
        .mutable = false,
    };
}

pub fn gen(
    self: Postfix,
    callee: Val.Typed,
    first: ?Val.Typed,
    ctx: *Codegen,
) !Val.Typed {
    var arg_typ_vals = try ctx.gpa.alloc(
        Val.Typed,
        self.args.len +
            callee.typ.fun.context.len +
            @intFromBool(first != null),
    );
    defer ctx.gpa.free(arg_typ_vals);
    var arg_typ_vals_to_fill = arg_typ_vals;
    var params = callee.typ.fun.params;
    if (first) |val| {
        arg_typ_vals[0] = val;
        arg_typ_vals_to_fill = arg_typ_vals[1..];
        params = params[1..];
    }
    for (arg_typ_vals_to_fill[0..self.args.len], self.args, params) |*target, arg, param| {
        target.* = try arg.gen(ctx);
        if (param == .slice and target.typ == .ptr) {
            std.log.debug("cast array ptr {f} to slice", .{target.typ});
            target.* = try Expr.Array.castToSlice(target.typ.ptr.typ.array, target.bare, ctx);
        }
    }
    for (
        arg_typ_vals[self.args.len + @intFromBool(first != null) ..],
        callee.typ.fun.context,
    ) |*target, param| {
        for (self.context.fields) |field| {
            if (std.mem.eql(u8, field.name, param.name)) {
                target.* = try field.expr.gen(ctx);
                break;
            }
        } else for (ctx.header.context) |outer| {
            if (std.mem.eql(u8, outer.name, param.name)) {
                target.* = try ctx.vars.get(outer.name).?.loadTypVal(ctx);
                break;
            }
        } else unreachable;
    }
    const ret_tmp = ctx.counter.next();
    if (callee.typ.fun.ret_typ.isVoid() or callee.typ.fun.ret_typ.* == .never) {
        try ctx.buffer.print(ctx.gpa, "\n  ", .{});
    } else {
        try ctx.buffer.print(ctx.gpa, "\n  %t{} = ", .{ret_tmp});
    }
    try ctx.buffer.print(ctx.gpa, "call {f} {f} (", .{
        Typ.LLPrinter{ .typ = callee.typ.fun.ret_typ.* },
        callee.bare,
    });
    if (arg_typ_vals.len != 0) {
        try ctx.buffer.print(ctx.gpa, "{f}", .{arg_typ_vals[0]});
        for (arg_typ_vals[1..]) |val| {
            try ctx.buffer.print(ctx.gpa, ", {f}", .{val});
        }
    }
    try ctx.buffer.print(ctx.gpa, ")", .{});
    return .{
        .typ = callee.typ.fun.ret_typ.*,
        .bare = .{ .tmp = ret_tmp },
    };
}

pub fn checkBad(self: Postfix, ctx: Check.Fun) !Expr.Info {
    for (self.args) |*expr| {
        _ = try expr.check(.{}, ctx);
    }
    return .{
        .typ = .err,
        .mutable = false,
    };
}
