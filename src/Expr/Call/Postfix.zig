const Location = @import("../../Location.zig");
const Expr = @import("../../Expr.zig");
const Parser = @import("../../Parser.zig");

args: []Expr,
context: Expr.Call.Context,

pub fn parse(ctx: *Parser) !@This() {
    try ctx.expect(.parl, .quiet);
    const args = try ctx.sep(Expr.parse, .{.loud});
    const location = Location.get(ctx);
    const prev = ctx.tokens[ctx.cursor - 1].lexeme;
    const endmode: Parser.Mode = if (prev == .comma or prev == .parl) .quiet else .loud;
    try ctx.expect(.parr, endmode);
    const context = try ctx.maybe(Expr.Call.Context.parse, .{}) orelse
        Expr.Call.Context{ .fields = &.{} };
    ctx.tmp_location = location;
    return .{
        .args = args,
        .context = context,
    };
}
