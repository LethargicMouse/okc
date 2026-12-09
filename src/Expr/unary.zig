const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parse = @import("../Parse.zig");
const Lexeme = @import("../lexeme.zig").Lexeme;

pub const Unary = enum {
    deref,
    neg,
    notb,
    ptr,

    pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
        const start = Location.get(ctx);
        const unary: Expr.Unary = try .parse(ctx);
        const expr: Expr = try .parsePosted(ctx, .loud);
        return .{
            .location = start.combine(expr.location),
            .kind = try .makeUnary(unary, expr, ctx.arena),
        };
    }

    fn parse(ctx: Parse) !@This() {
        ctx.s.cursor += 1;
        return fromLexeme(ctx.tokens[ctx.s.cursor - 1].lexeme) orelse error.ParseFailed;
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
