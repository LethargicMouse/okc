const Expr = @import("../../Expr.zig");
const Location = @import("../../Location.zig");
const Parser = @import("../../Parser.zig");

fields: []Field,

pub fn parse(ctx: *Parser) !@This() {
    try ctx.expect(.ctx, .quiet);
    try ctx.expect(.curl, .loud);
    const fields = try ctx.sep(Field.parse, .{});
    const prev = ctx.tokens[ctx.cursor - 1].lexeme;
    const endmode: Parser.Mode = if (prev == .comma or prev == .curl) .quiet else .loud;
    try ctx.expect(.curr, endmode);
    return .{ .fields = fields };
}

pub const Field = struct {
    name: []const u8,
    expr: Expr,
    location: Location,

    pub fn parse(ctx: *Parser) !@This() {
        const location = Location.get(ctx);
        const name = try ctx.parseName(.quiet);
        try ctx.expect(.equ, .loud);
        const expr = try Expr.parse(ctx, .loud);
        return .{
            .name = name,
            .expr = expr,
            .location = location,
        };
    }
};
