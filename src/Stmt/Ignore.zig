const std = @import("std");

const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Error = main.Error;
const Parse = @import("../Parse.zig");
const Stmt = @import("../Stmt.zig");

const Ignore = @This();
expr: Expr,

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.wild, .quiet, ctx);
    try Parse.expect(.equ, .loud, ctx);
    const expr = try Expr.parse(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .location = location,
        .kind = .{ .ignore = .{
            .expr = expr,
        } },
    };
}

pub fn check(self: *Ignore, location: Location, ctx: Check) Error!void {
    const info = try self.expr.check(.{}, ctx);
    if (info.typ.isVoid()) {
        ctx.s.failer.fail(location, "redundant ignore", .{});
        std.log.info("remove `_ =` before expr\n", .{});
    }
}
