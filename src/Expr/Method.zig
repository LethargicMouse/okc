const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

expr: Expr,
vari: Expr.Var,
postfix: Expr.Call.Postfix,
name_location: Location,
caller: Typ.Name = .{ .name = "<unknown>" },

const Method = @This();

pub fn parsePostfix(ctx: *Parser) !Expr.Postfix {
    try ctx.expect(.dot, .quiet);
    const location = Location.get(ctx);
    const name = try ctx.parseName(.quiet);
    const postfix = try Expr.Call.Postfix.parse(ctx);
    return .{
        .location = ctx.tmp_location,
        .kind = .{ .method = .{
            .vari = .{ .name = name },
            .postfix = postfix,
            .name_location = location,
        } },
    };
}

pub fn gen(self: Method, ctx: *Codegen) !Val.Typed {
    const old = ctx.module;
    ctx.module = try .get(self.caller.name, ctx);
    const callee = try self.vari.kind.fun.gen(self.vari.name, ctx);
    ctx.module = old;
    const first = if (self.postfix.args.len != callee.typ.fun.params.len)
        try self.expr.gen(ctx)
    else
        null;
    return self.postfix.gen(callee, first, ctx);
}

pub fn check(self: *Method, hint: Typ, ctx: Check.Fun) !Expr.Info {
    var caller = try self.expr.check(.{}, ctx);
    if (caller.typ == .err) {
        return self.postfix.checkBad(ctx);
    }
    var mfirst: ?Expr.Checked = null;
    if (caller.typ == .typ) {
        caller.typ = .{ .name = .{ .name = self.expr.kind.vari.name } };
    } else {
        mfirst = .{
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
    return self.postfix.check(.{
        .callee = callee.typ,
        .hint = hint,
        .location = self.name_location,
        .mfirst = mfirst,
    }, ctx);
}

pub const Postfix = struct {
    vari: Expr.Var,
    postfix: Expr.Call.Postfix,
    name_location: Location,
};
