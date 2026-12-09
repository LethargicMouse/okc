const Call = @import("../Call.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;
const Var = @import("../Var.zig");
const main = @import("../main.zig");

const parseName = Parse.parseName;
expr: Expr,
vari: Var,
call: Call,
name_location: Location,
caller: Typ.Name = .{ .name = "<unknown>" },

pub const Postfix = struct {
    vari: Var,
    call: Call,
    name_location: Location,
};

const Method = @This();

pub fn parsePostfix(ctx: Parse) Parse.Error!Expr.Postfix {
    try Parse.expect(.dot, .quiet, ctx);
    const location = Location.get(ctx);
    const name = try parseName(.quiet, ctx);
    const call = try Call.parse(ctx);
    return .{
        .location = ctx.s.tmp_location,
        .kind = .{ .method = .{
            .vari = .{ .name = name },
            .call = call,
            .name_location = location,
        } },
    };
}

pub fn gen(self: Method, ctx: *Codegen) Codegen.Error!Val.Typed {
    const old = ctx.module;
    ctx.module = try .get(self.caller.name, ctx);
    const callee = try self.vari.kind.fun.gen(self.vari.name, ctx);
    ctx.module = old;
    const first = if (self.call.args.len != callee.typ.fun.params.len)
        try self.expr.gen(ctx)
    else
        null;
    return self.call.gen(callee, first, ctx);
}

pub fn check(self: *Method, hint: Typ, ctx: Check) main.Error!Expr.Info {
    var caller = try self.expr.check(.{}, ctx);
    if (caller.typ == .err) {
        return self.call.checkBad(ctx);
    }
    var mcaller: ?Expr.Checked = null;
    if (caller.typ == .typ) {
        caller.typ = .{ .name = .{ .name = self.expr.kind.vari.name } };
    } else {
        mcaller = .{
            .info = caller,
            .expr = &self.expr,
        };
    }
    // now can mutate caller, first does not depend on it
    if (caller.typ == .ptr) {
        caller.typ = caller.typ.ptr.typ.*;
    }
    const callee = try self.vari.checkIn(caller.typ, self.name_location, .constant, ctx);
    if (callee.typ != .err) {
        self.caller = caller.typ.name;
    }
    return self.call.apply(mcaller, callee.typ).check(hint, self.name_location, ctx);
}
