const Expr = @import("Expr.zig");
const Name = @import("Name.zig");
const Parse = @import("Parse.zig");

const MaybeCapture = @This();
name: Name,
expr: Expr,

pub fn parse(ctx: Parse) Parse.Error!MaybeCapture {
    const name = try Name.parse(.quiet, ctx);
    try Parse.expect(.equ, .quiet, ctx);
    return .{ .name = name, .expr = try .parse(.loud, ctx) };
}
