const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

expr: Expr,
vari: Expr.Var,
args: []Expr,
context: Expr.Call.Context,
name_location: Location,
caller: Typ.Name = .{ .name = "<unknown>" },

pub fn parsePostfix(ctx: *Parser) !Expr.Postfix {
    try ctx.expect(.dot, .quiet);
    const location = Location.get(ctx);
    const name = try ctx.parseName(.quiet);
    const call: Expr.Call.Postfix = try .parse(ctx);
    return .{
        .location = ctx.tmp_location,
        .kind = .{ .method = .{
            .vari = .{ .name = name },
            .args = call.args,
            .context = call.context,
            .name_location = location,
        } },
    };
}

pub fn gen(self: @This(), ctx: *Codegen) !Val.Typed {
    const old = ctx.module;
    ctx.module = try .get(self.caller.name, ctx);
    const callee = try self.vari.kind.fun.gen(self.vari.name, ctx);
    ctx.module = old;
    const first = if (self.args.len != callee.typ.fun.params.len)
        try self.expr.gen(ctx)
    else
        null;
    return Expr.Call.genWithVal(callee, first, self.args, self.context, ctx);
}

pub fn check(self: *@This(), hint: Typ, ctx: Check.Fun) !Expr.Info {
    var caller = try self.expr.check(.{}, ctx);
    if (caller.typ == .err) {
        for (self.args) |*expr| {
            _ = try expr.check(.{}, ctx);
        }
        return .{
            .typ = .err,
            .mutable = false,
        };
    }
    var first: ?Expr.Checked = null;
    if (caller.typ == .typ) {
        caller.typ = .{ .name = .{ .name = self.expr.kind.vari.name } };
    } else {
        first = .{
            .info = caller,
            .expr = &self.expr,
        };
    }
    // now can mutate caller, first does not depend on it
    if (caller.typ == .ptr) {
        caller.typ = caller.typ.ptr.typ.*;
    }
    const callee = try self.vari.checkIn(caller.typ, self.name_location, .constant, ctx.global());
    if (callee.typ != .err) {
        self.caller = caller.typ.name;
    }
    const info_call: Expr.Call.Info = .{
        .location = self.name_location,
        .callee_typ = callee.typ,
        .args = self.args,
        .context = self.context,
        .maybe_first = first,
    };
    return info_call.check(hint, ctx);
}

pub const Postfix = struct {
    vari: Expr.Var,
    args: []Expr,
    context: Expr.Call.Context,
    name_location: Location,
};
