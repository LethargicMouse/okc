const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

branch: Stmt.Branch,

pub fn parseStmt(ctx: *Parser) !Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.whi, .quiet);
    const branch: Stmt.Branch = try .parse(ctx);
    return .{ .location = location, .kind = .{ .whi = .{ .branch = branch } } };
}

pub fn gen(self: @This(), ctx: *Codegen) !void {
    const condition_label = ctx.counter.next();
    try Stmt.Branch.uncond(condition_label, condition_label, ctx);
    try self.branch.gen(condition_label, .loop, ctx);
}

pub fn check(self: *@This(), ctx: Check.Fun) !Stmt.ControlFlow {
    return try self.branch.check(.loop, ctx);
}
