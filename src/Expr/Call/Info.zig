const std = @import("std");

const Check = @import("../../Check.zig");
const Expr = @import("../../Expr.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const Typ = @import("../../typ.zig").Typ;

callee_typ: Typ,
args: []Expr,
context: Expr.Call.Context,
maybe_first: ?Expr.Checked,
location: Location,

pub fn check(self: @This(), hint: Typ, ctx: Check.Fun) !Expr.Info {
    const fun = self.callee_typ.getFun(self.location, &ctx.s.failer) orelse {
        for (self.args) |*arg| {
            _ = try arg.check(.{}, ctx);
        }
        return .{
            .typ = .err,
            .mutable = false,
        };
    };
    // to propagate hint to generics
    _ = fun.ret_typ.unifyOrNull(hint, .active);
    var params = fun.params;
    if (self.maybe_first) |first| {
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
        ctx.s.failer.wrongCount(self.location, params.len, self.args.len);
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
                    _ = outer.typ.unify(param.typ, self.location, &ctx.s.failer);
                    const item = try Item.Info.getNamed(outer.name, ctx.global());
                    item.?.used = true;
                    break;
                }
            } else {
                ctx.s.failer.notInit(self.location, param.name, "ctx");
            }
        }
    }
    return .{
        .typ = fun.ret_typ.*,
        .mutable = false,
    };
}
