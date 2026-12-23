const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;
const Ref = @import("../Ref.zig");

const Member = @This();
vari: Ref,
typ: Typ = .any,

pub fn gen(self: Member, ctx: *Codegen) Codegen.Error!Val.Typed {
    const ref = try self.genRef(ctx);
    return ref.loadTypVal(ctx);
}

pub fn genRef(self: Member, ctx: *Codegen) Codegen.Error!Val.Ref {
    return self.vari.genRefIn(self.typ.id, ctx);
}

pub fn check(
    self: *Member,
    location: Location,
    hint: Typ,
    mutability: Ref.Mutability,
    ctx: Check,
) Error!Expr.Info {
    if (hint == .any) {
        ctx.s.failer.cannotInfer(location, .any);
        return .{ .typ = .err, .mutable = true };
    }
    self.typ = hint;
    return self.vari.checkIn(hint, location, mutability, ctx);
}

pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
    try Parse.expect(.dot, .quiet, ctx);
    const location = Location.get(ctx);
    const ref = try Ref.parse(ctx, .quiet);
    return .{
        .location = location,
        .kind = .{ .member = .{ .vari = ref } },
    };
}
