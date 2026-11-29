const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

vari: []const u8,
start: Expr,
end: Expr,
body: Stmt.Block,
vari_location: Location,

pub fn gen(self: @This(), ctx: *Codegen) !void {
    // int i = start
    try Stmt.Declare.Named.gen(.{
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
    try Stmt.Branch.uncond(cond_label, start_label, ctx);
    // i++
    const ival = try ctx.vars.get(self.vari).?.loadTypVal(ctx);
    const inew = try Expr.Binary.genOnVals(.add, ival.typ, ival.bare, .{ .int = 1 }, ctx);
    try Val.Typed.store(
        .{ .typ = ival.typ, .bare = .{ .tmp = inew } },
        ctx.vars.get(self.vari).?.val,
        ctx,
    );
    // goto cond
    // cond:
    try Stmt.Branch.uncond(cond_label, cond_label, ctx);
    // cond = i != end
    const ival_ = try ctx.vars.get(self.vari).?.loadTypVal(ctx);
    const at_end = try Expr.Binary.genOnVals(.neq, ival.typ, ival_.bare, end.bare, ctx);
    // if cond, body, end
    // body:
    const body_label = ctx.counter.next();
    const end_label = ctx.counter.next();
    try Stmt.Branch.cond(.{ .tmp = at_end }, body_label, end_label, ctx);
    // <body>
    try self.body.gen(ctx);
    // goto start
    // end:
    try Stmt.Branch.uncond(start_label, end_label, ctx);
}

pub fn check(self: *@This(), ctx: Check.Fun) !Stmt.ControlFlow {
    var start = try self.start.check(.{}, ctx);
    if (!start.typ.isNumber()) {
        ctx.s.failer.wrongTyp(self.start.location, .int, start.typ);
        start.typ = .err;
    }
    const end = try self.end.check(.{}, ctx);
    const typ = end.typ.unify(start.typ, self.end.location, &ctx.s.failer);
    try Stmt.Declare.Info.reg(.{
        .typ = typ,
        .mutable = false,
        .can_be_mutable = false,
    }, self.vari, self.vari_location, ctx.s);
    defer {
        const module = Module.Info.getCurrent(ctx.s);
        std.debug.assert(module.map.remove(self.vari));
        const item = module.items.pop().?;
        std.debug.assert(std.mem.eql(u8, item.name, self.vari));
        Stmt.Declare.freeVar(item, ctx.s);
    }
    return self.body.checkLoop(ctx);
}
