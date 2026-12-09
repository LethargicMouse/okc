const Block = @import("../Block.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const CondBlock = @import("../CondBlock.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

branch: CondBlock,
else_ifs: []CondBlock,
else_block: Block,

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.iff, .quiet);
    const branch: CondBlock = try .parse(ctx);
    const else_ifs = try ctx.many(parseElseIf, .{});
    const else_branch = try ctx.maybe(parseElse, .{}) orelse Block{ .stmts = &.{}, .loop = false };
    return .{
        .location = location,
        .kind = .{ .iff = .{
            .branch = branch,
            .else_ifs = else_ifs,
            .else_block = else_branch,
        } },
    };
}

fn parseElseIf(ctx: *Parser) Parser.Error!CondBlock {
    try ctx.expect(.els, .quiet);
    try ctx.expect(.iff, .quiet);
    return .parse(ctx);
}

fn parseElse(ctx: *Parser) Parser.Error!Block {
    try ctx.expect(.els, .loud);
    return .parse(ctx);
}

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!void {
    const end_label = ctx.counter.next();
    try self.branch.gen(end_label, .simple, ctx);
    for (self.else_ifs) |branch| {
        try branch.gen(end_label, .simple, ctx);
    }
    try self.else_block.gen(ctx);
    try ctx.uncond(end_label, end_label);
}

pub fn check(self: *@This(), ctx: Check) main.Error!Stmt.ControlFlow {
    var res = try self.branch.check(.simple, ctx);
    for (self.else_ifs) |*branch| {
        const control_flow = try branch.check(.simple, ctx);
        if (@backingInt(control_flow) < @backingInt(res)) {
            res = control_flow;
        }
    }
    const control_flow = try self.else_block.check(ctx);
    if (@backingInt(control_flow) < @backingInt(res)) {
        res = control_flow;
    }
    return res;
}
