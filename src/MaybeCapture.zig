const Check = @import("Check.zig");
const Val = @import("val.zig").Val;
const Codegen = @import("Codegen.zig");
const Declare = @import("Declare.zig");
const Expr = @import("Expr.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;

const MaybeCapture = @This();
name: Name,
expr: Expr,

pub fn parse(ctx: Parse) Parse.Error!MaybeCapture {
    const name = try Name.parse(.quiet, ctx);
    try Parse.expect(.equ, .quiet, ctx);
    return .{ .name = name, .expr = try .parse(.loud, ctx) };
}

pub fn check(self: *MaybeCapture, ctx: Check) Error!void {
    const info = try self.expr.check(.{}, ctx);
    try Declare.Info.reg(.{
        .typ = getTyp(info.typ, self.expr.location, ctx),
        .mutable = false,
        .can_be_mutable = false,
    }, self.name, ctx);
}

fn getTyp(typ: Typ, location: Location, ctx: Check) Typ {
    if (typ == .maybe) return typ.maybe.typ.* else {
        ctx.s.failer.fail(location, "expected optional, found `{f}`", .{typ});
        return .err;
    }
}

pub fn gen(self: MaybeCapture, else_label: u32, ctx: *Codegen) Codegen.Error!void {
    const ref = try self.expr.genRef(ctx);
    const tag = try ref.loadTag(.bool, ctx);
    const then_label = ctx.counter.next();
    try ctx.cond(.{ .tmp = tag }, then_label, else_label);
    const payload = try ref.genGEPIB(.int(1), ctx);
    try ctx.vars.put(ctx.gpa, self.name.b, .{
        .inner_typ = ref.inner_typ.maybe.typ.*,
        .val = .{ .tmp = payload },
    });
}
