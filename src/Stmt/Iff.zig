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

branch: Stmt.Branch,
else_ifs: []Stmt.Branch,
else_block: Stmt.Block,

pub fn parseStmt(ctx: *Parser) !Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.iff, .quiet);
    const branch: Stmt.Branch = try .parse(ctx);
    const else_ifs = try ctx.many(parseElseIf, .{});
    const else_branch = try ctx.maybe(parseElse, .{}) orelse Stmt.Block.empty;
    return .{
        .location = location,
        .kind = .{ .iff = .{
            .branch = branch,
            .else_ifs = else_ifs,
            .else_block = else_branch,
        } },
    };
}

fn parseElseIf(ctx: *Parser) !Stmt.Branch {
    try ctx.expect(.els, .quiet);
    try ctx.expect(.iff, .quiet);
    return .parse(ctx);
}

fn parseElse(ctx: *Parser) !Stmt.Block {
    try ctx.expect(.els, .loud);
    return .parse(ctx);
}

pub fn gen(self: @This(), ctx: *Codegen) !void {
    const end_label = ctx.counter.next();
    try self.branch.gen(end_label, .simple, ctx);
    for (self.else_ifs) |branch| {
        try branch.gen(end_label, .simple, ctx);
    }
    try self.else_block.gen(ctx);
    try Stmt.Branch.uncond(end_label, end_label, ctx);
}

pub fn check(self: *@This(), ctx: Check.Fun) !Stmt.ControlFlow {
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
