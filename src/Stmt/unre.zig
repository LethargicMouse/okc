const Codegen = @import("../Codegen.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.unre, .quiet);
    try ctx.expect(.semi, .loud);
    return .{
        .location = location,
        .kind = .unre,
    };
}

pub fn gen(ctx: *Codegen) Codegen.Error!void {
    try ctx.buffer.appendSlice(ctx.gpa, "\n  unreachable");
}
