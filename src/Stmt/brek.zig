const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const CondBlock = @import("../CondBlock.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Parse = @import("../Parse.zig");
const Stmt = @import("../Stmt.zig");

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.brek, .quiet, ctx);
    try Parse.expect(.semi, .loud, ctx);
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
