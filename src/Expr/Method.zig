const Call = @import("../Call.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Parse = @import("../Parse.zig");
const parseName = Parse.parseName;
const Ref = @import("../Ref.zig");
const Typ = @import("../typ.zig").Typ;
const TypDecl = @import("../TypDecl.zig");
const Val = @import("../val.zig").Val;

expr: Expr,
ref: Ref,
call: Call,
name_location: Location,
mod_id: u32 = undefined,

pub const Postfix = struct {
    ref: Ref,
    call: Call,
    name_location: Location,
};

const Method = @This();

pub fn parsePostfix(ctx: Parse) Parse.Error!Expr.Postfix {
    try Parse.expect(.dot, .quiet, ctx);
    const location = Location.get(ctx);
    const name = try parseName(.quiet, ctx);
    const call = try Call.parse(ctx);
    return .{ .location = call.loc, .kind = .{ .method = .{
        .ref = .{ .name = name },
        .call = call.b,
        .name_location = location,
    } } };
}

pub fn gen(self: Method, ctx: *Codegen) Codegen.Error!Val.Typed {
    const old = ctx.mod_id;
    ctx.mod_id = self.mod_id;
    const callee = try self.ref.kind.fun.gen(ctx);
    ctx.mod_id = old;
    const first = if (self.call.args.len != callee.typ.fun.params.len)
        try self.expr.gen(ctx)
    else
        null;
    return self.call.gen(callee, first, ctx);
}

pub fn check(self: *Method, hint: Typ, ctx: Check) Error!Expr.Info {
    var caller = try self.expr.check(.{}, ctx);
    if (caller.typ == .err) return self.call.checkBad(ctx);
    var mcaller: ?Expr.Checked = null;
    if (caller.typ == .typ) {
        caller.typ = try TypDecl.checkTyped(.{ .name = .{
            .b = self.expr.kind.ref.name,
            .loc = self.expr.location,
        }, .generics = &.{} }, .fake, ctx);
    } else mcaller = .{
        .info = caller,
        .expr = &self.expr,
    };
    // now can mutate caller, mcaller does not depend on it
    if (caller.typ == .ptr) caller.typ = caller.typ.ptr.typ.*;
    const callee = try self.ref.checkIn(caller.typ, self.name_location, .constant, ctx);
    if (callee.typ != .err) self.mod_id = caller.typ.getMod() orelse undefined;
    return self.call.apply(mcaller, callee.typ).check(hint, self.name_location, ctx);
}
