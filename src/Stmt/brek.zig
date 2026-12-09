const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const CondBlock = @import("../CondBlock.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.brek, .quiet);
    try ctx.expect(.semi, .loud);
    return .{
        .location = location,
        .kind = .brek,
    };
}

pub fn gen(ctx: *Codegen) Codegen.Error!void {
    const label = ctx.counter.next();
    try ctx.uncond(ctx.loop_ends.getLast(), label);
}

pub fn check(location: Location, ctx: Check) main.Error!Stmt.ControlFlow {
    if (ctx.loops_nested == 0) {
        ctx.s.failer.fail(location, "`break` outside of loop", .{});
        return .cont;
    }
    return .brek;
}
