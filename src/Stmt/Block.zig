const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

stmts: []Stmt,

const Block = @This();

pub const empty = Block{ .stmts = @constCast(&.{}) };

pub fn parse(ctx: *Parser) error{ OutOfMemory, ParseFailed }!Stmt.Block {
    try ctx.expect(.curl, .loud);
    const stmts = try ctx.many(Stmt.parse, .{});
    try ctx.expect(.curr, .quiet);
    return .{ .stmts = stmts };
}

pub fn gen(self: Block, ctx: *Codegen) !void {
    const rbp = ctx.defers.items.len;
    for (self.stmts) |stmt| {
        try stmt.gen(ctx);
    }
    while (ctx.defers.items.len > rbp) {
        try ctx.defers.pop().?.gen(ctx);
    }
}

pub fn checkLoop(self: Block, ctx: Check.Fun) !Stmt.ControlFlow {
    ctx.s.loops_nested += 1;
    const res = try self.check(ctx);
    ctx.s.loops_nested -= 1;
    switch (res) {
        .brek, .cont => return .cont,
        else => return res,
    }
}

pub fn check(self: Block, ctx: Check.Fun) !Stmt.ControlFlow {
    var res: Stmt.ControlFlow = .cont;
    const rbp = Module.Info.getCurrent(ctx.s).items.items.len;
    defer Stmt.Declare.freeVars(rbp, ctx.s);
    for (self.stmts, 0..) |*stmt, i| {
        const control_flow = try stmt.check(ctx);
        if (control_flow != .cont) {
            if (res == .cont) {
                res = control_flow;
            }
            if (i + 1 != self.stmts.len) {
                ctx.s.failer.fail(self.stmts[i + 1].location, "statement is unreachable", .{});
            }
        }
    }
    return res;
}
