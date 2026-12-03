const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Lexeme = @import("../lexeme.zig").Lexeme;

pub const Unary = enum {
    deref,
    neg,
    notb,
    ptr,

    pub fn parseExpr(ctx: *Parser) error{
        OutOfMemory,
        ParseFailed,
    }!Expr {
        const start = Location.get(ctx);
        const unary: Expr.Unary = try .parse(ctx);
        const expr: Expr = try .parsePosted(ctx, .loud);
        return .{
            .location = start.combine(expr.location),
            .kind = try .makeUnary(unary, expr, ctx.arena),
        };
    }

    fn parse(ctx: *Parser) !@This() {
        ctx.cursor += 1;
        return fromLexeme(ctx.tokens[ctx.cursor - 1].lexeme) orelse error.ParseFailed;
    }

    fn fromLexeme(lexeme: Lexeme) ?@This() {
        return switch (lexeme) {
            .amp => .ptr,
            .star => .deref,
            .tild => .notb,
            .minus => .neg,
            else => null,
        };
    }
};
