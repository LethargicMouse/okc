const std = @import("std");

const parseName = Parse.parseName;
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

args: []Expr,
context: Context,

pub const Simple = struct {
    expr: Expr,
    call: Call,

    pub fn check(self: *Simple, hint: Typ, ctx: Check) main.Error!Expr.Info {
        const callee = try self.expr.check(.{}, ctx);
        return self.call.apply(null, callee.typ).check(hint, self.expr.location, ctx);
    }

    pub fn gen(self: Simple, ctx: *Codegen) Codegen.Error!Val.Typed {
        const callee = try self.expr.gen(ctx);
        return self.call.gen(callee, null, ctx);
    }
};

pub const Context = struct {
    fields: []Field,

    pub fn parse(ctx: Parse) Parse.Error!Context {
        try Parse.expect(.ctx, .quiet, ctx);
        try Parse.expect(.curl, .loud, ctx);
        const fields = try Parse.sep(Field.parse, .{}, ctx);
        const prev = ctx.tokens[ctx.s.cursor - 1].lexeme;
        const endmode: Parse.Mode = if (prev == .comma or prev == .curl) .quiet else .loud;
        try Parse.expect(.curr, endmode, ctx);
        return .{ .fields = fields };
    }

    pub const Field = struct {
        name: []const u8,
        expr: Expr,
        location: Location,

        pub fn parse(ctx: Parse) Parse.Error!Field {
            const location = Location.get(ctx);
            const name = try parseName(.quiet, ctx);
            try Parse.expect(.equ, .loud, ctx);
            const expr = try Expr.parse(.loud, ctx);
            return .{
                .name = name,
                .expr = expr,
                .location = location,
            };
        }
    };
};

pub const Applied = struct {
    b: Call,
    callee: Typ,
    caller: ?Expr.Checked,

    pub fn check(
        self: Applied,
        hint: Typ,
        location: Location,
        ctx: Check,
    ) main.Error!Expr.Info {
        const fun = self.callee.getFun(location, &ctx.s.failer) orelse
            return self.b.checkBad(ctx);
        // to propagate hint to generics
        _ = fun.ret_typ.unifyOrNull(hint, .active);
        var params = fun.params;
        if (self.caller) |first| {
            params = fun.params[1..];
            var fstyp = first.info.typ;
            if (fun.params[0] == .ptr and first.info.typ != .ptr) {
                fstyp = .{ .ptr = .{
                    .typ = try ctx.typ_memo.box(first.info.typ, ctx.gpa, ctx.arena),
                    .mutable = first.info.mutable,
                } };
                if (first.info.mutable) {
                    try first.expr.markMutable(ctx);
                    const ptr = try ctx.arena.allocator().create(Expr.Ptr);
                    ptr.* = .{ .expr = first.expr.* };
                    first.expr.kind = .{ .ptr = ptr };
                }
            }
            _ = fstyp.unify(fun.params[0], first.expr.location, &ctx.s.failer);
        }
        var args = self.b.args;
        if (self.b.args.len != params.len) {
            ctx.s.failer.wrongCount(location, params.len, self.b.args.len);
            if (params.len < self.b.args.len) {
                args = self.b.args[0..params.len];
            } else params = params[0..args.len];
        }
        for (args, params) |*arg, param| {
            const info = try arg.check(.{ .typ = param }, ctx);
            _ = info.typ.unify(param, arg.location, &ctx.s.failer);
        }
        var defined: std.StringHashMap(Location) = .init(ctx.gpa);
        defer defined.deinit();
        for (self.b.context.fields) |*field| {
            for (fun.context) |param| {
                if (std.mem.eql(u8, field.name, param.name)) {
                    const info = try field.expr.check(.{ .typ = param.typ }, ctx);
                    _ = info.typ.unify(param.typ, field.expr.location, &ctx.s.failer);
                    if (defined.get(param.name)) |prev| {
                        ctx.s.failer.alreadyDeclared(field.location, param.name, prev);
                    } else try defined.put(param.name, field.location);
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
                        _ = outer.typ.unify(param.typ, location, &ctx.s.failer);
                        const item = try Item.Info.getNamed(outer.name, ctx);
                        item.?.used = true;
                        break;
                    }
                } else ctx.s.failer.notInit(location, param.name, "ctx");
            }
        }
        return .{
            .typ = fun.ret_typ.*,
            .mutable = false,
        };
    }
};

const Call = @This();

pub fn parsePostfix(ctx: Parse) Parse.Error!Expr.Postfix {
    const call = try Call.parse(ctx);
    return .{ .kind = .{ .call = call }, .location = ctx.s.tmp_location };
}

pub fn parse(ctx: Parse) Parse.Error!Call {
    try Parse.expect(.parl, .quiet, ctx);
    const args = try Parse.sep(Expr.parse, .{.loud}, ctx);
    const location = Location.get(ctx);
    const prev = ctx.tokens[ctx.s.cursor - 1].lexeme;
    const endmode: Parse.Mode = if (prev == .comma or prev == .parl) .quiet else .loud;
    try Parse.expect(.parr, endmode, ctx);
    const context = try Parse.maybe(Context.parse, .{}, ctx) orelse
        Context{ .fields = &.{} };
    ctx.s.tmp_location = location;
    return .{
        .args = args,
        .context = context,
    };
}

pub fn apply(self: Call, caller: ?Expr.Checked, callee: Typ) Applied {
    return .{
        .b = self,
        .caller = caller,
        .callee = callee,
    };
}

pub fn gen(
    self: Call,
    callee: Val.Typed,
    first: ?Val.Typed,
    ctx: *Codegen,
) Codegen.Error!Val.Typed {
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
            target.* = try target.bare.castArrayToSlice(target.typ.ptr.typ.array, ctx);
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

pub fn checkBad(self: Call, ctx: Check) main.Error!Expr.Info {
    for (self.args) |*expr| _ = try expr.check(.{}, ctx);
    return .{ .typ = .err, .mutable = false };
}
