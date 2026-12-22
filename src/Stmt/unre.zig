const Codegen = @import("../Codegen.zig");
const Location = @import("../Location.zig");
const ok = @import("../ok.zig");
const Parse = @import("../Parse.zig");
const Stmt = @import("../Stmt.zig");

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.unre, .quiet, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .location = location,
        .kind = .unre,
    };
}

pub fn gen(ctx: *Codegen) Codegen.Error!void {
    try ctx.buffer.appendSlice(ok.gpa, "\n  unreachable");
}
