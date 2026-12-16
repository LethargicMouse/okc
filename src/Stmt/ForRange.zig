const Binary = @import("../Binary.zig");
const Block = @import("../Block.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const CondBlock = @import("../CondBlock.zig");
const Declare = @import("../Declare.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Scope = @import("../Scope.zig");
const Stmt = @import("../Stmt.zig");
const Val = @import("../val.zig").Val;

vari: []const u8,
start: Expr,
end: Expr,
body: Block,
vari_location: Location,

const ForRange = @This();

pub fn gen(self: ForRange, ctx: *Codegen) Codegen.Error!void {
    // int i = start
    try Declare.Named.gen(.{
        .name = self.vari,
        .bare = .{
            .expr = self.start,
            .typ = null,
            .mutable = false,
        },
    }, ctx);
    const end = try self.end.gen(ctx);
    // goto cond
    // start:
    const start_label = ctx.counter.next();
    const cond_label = ctx.counter.next();
    try ctx.uncond(cond_label, start_label);
    // i++
    const ival = try ctx.vars.get(self.vari).?.loadTypVal(ctx);
    const inew = try Binary.genOnVals(.add, ival.typ, ival.bare, .{ .int = 1 }, ctx);
    try Val.Typed.store(.{
        .typ = ival.typ,
        .bare = .{ .tmp = inew },
    }, ctx.vars.get(self.vari).?.val, ctx);
    // goto cond
    // cond:
    try ctx.uncond(cond_label, cond_label);
    // cond = i != end
    const ival_ = try ctx.vars.get(self.vari).?.loadTypVal(ctx);
    const at_end = try Binary.genOnVals(.neq, ival.typ, ival_.bare, end.bare, ctx);
    // if cond, body, end
    // body:
    const body_label = ctx.counter.next();
    const end_label = ctx.counter.next();
    try ctx.cond(.{ .tmp = at_end }, body_label, end_label);
    // <body>
    try self.body.gen(ctx);
    // goto start
    // end:
    try ctx.uncond(start_label, end_label);
}

pub fn check(self: *ForRange, ctx: Check) main.Error!Stmt.ControlFlow {
    var start = try self.start.check(.{}, ctx);
    if (!start.typ.isNumber()) {
        ctx.s.failer.wrongTyp(self.start.location, .int, start.typ);
        start.typ = .err;
    }
    const end = try self.end.check(.{}, ctx);
    const typ = end.typ.unify(start.typ, self.end.location, &ctx.s.failer);
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);
    try Declare.Info.reg(.{
        .typ = typ,
        .mutable = false,
        .can_be_mutable = false,
    }, self.vari, self.vari_location, ctx.inScope(&scope));
    return self.body.checkLoop(ctx.inScope(&scope));
}
