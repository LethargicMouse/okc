const Block = @import("Block.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const main = @import("main.zig");
const Parser = @import("Parser.zig");
const Stmt = @import("Stmt.zig");
const Val = @import("val.zig").Val;

condition: Expr,
body: Block,

pub const Kind = enum {
    loop,
    simple,
};

const CondBlock = @This();

pub fn parse(ctx: *Parser) Parser.Error!CondBlock {
    const condition = try Expr.parse(ctx, .loud);
    const body = try Block.parse(ctx);
    return .{
        .condition = condition,
        .body = body,
    };
}

pub fn gen(self: CondBlock, end_label: u32, kind: Kind, ctx: *Codegen) Codegen.Error!void {
    const condition = try self.condition.gen(ctx);
    const then_label = ctx.counter.next();
    const else_label = ctx.counter.next();
    if (kind == .loop) {
        try ctx.loop_ends.append(ctx.gpa, else_label);
    }
    try ctx.cond(condition.bare, then_label, else_label);
    try self.body.gen(ctx);
    try ctx.uncond(end_label, else_label);
    if (kind == .loop) {
        _ = ctx.loop_ends.pop();
    }
}

pub fn check(self: *CondBlock, kind: Kind, ctx: Check) main.Error!Stmt.ControlFlow {
    const info = try self.condition.check(.{}, ctx);
    _ = info.typ.unify(.{ .prime = .bool }, self.condition.location, &ctx.s.failer);
    if (kind == .loop) {
        return self.body.checkLoop(ctx);
    } else {
        return self.body.check(ctx);
    }
}
