const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const CondBlock = @import("CondBlock.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Parse = @import("Parse.zig");
const Stmt = @import("Stmt.zig");

body: CondBlock,

const While = @This();

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.forr, .quiet, ctx);
    const branch = try CondBlock.parse(ctx);
    return .{ .location = location, .kind = .{ .whi = .{ .body = branch } } };
}

pub fn gen(self: While, ctx: *Codegen) Codegen.Error!void {
    const condition_label = ctx.counter.next();
    try ctx.uncond(condition_label, condition_label);
    try self.body.gen(condition_label, .loop, ctx);
}

pub fn check(self: *While, ctx: Check) main.Error!Stmt.ControlFlow {
    return try self.body.check(.loop, ctx);
}
