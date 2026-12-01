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

pub fn parseStmt(ctx: *Parser) !Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.brek, .quiet);
    try ctx.expect(.semi, .loud);
    return .{
        .location = location,
        .kind = .brek,
    };
}

pub fn gen(ctx: *Codegen) !void {
    const label = ctx.counter.next();
    try Stmt.Branch.uncond(ctx.loop_ends.getLast(), label, ctx);
}

pub fn check(location: Location, ctx: Check) Check.Error!Stmt.ControlFlow {
    if (ctx.loops_nested == 0) {
        ctx.s.failer.fail(location, "`break` outside of loop", .{});
        return .cont;
    }
    return .brek;
}
