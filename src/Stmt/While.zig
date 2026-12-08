const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

branch: Stmt.Branch,

const While = @This();

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.whi, .quiet);
    const branch: Stmt.Branch = try .parse(ctx);
    return .{ .location = location, .kind = .{ .whi = .{ .branch = branch } } };
}

pub fn gen(self: While, ctx: *Codegen) Codegen.Error!void {
    const condition_label = ctx.counter.next();
    try Stmt.Branch.uncond(condition_label, condition_label, ctx);
    try self.branch.gen(condition_label, .loop, ctx);
}

pub fn check(self: *While, ctx: Check.Fun) Check.Error!Stmt.ControlFlow {
    return try self.branch.check(.loop, ctx);
}
