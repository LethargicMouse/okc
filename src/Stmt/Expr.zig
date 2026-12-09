const std = @import("std");

const main = @import("../main.zig");
const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

expr: Expr,

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const expr: Expr = try .parse(ctx, .quiet);
    const postfix: Stmt.Expr.Postfix = try .parse(ctx);
    try ctx.expect(.semi, .loud);
    switch (postfix) {
        .none => return .{
            .location = expr.location,
            .kind = .{ .expr = .{ .expr = expr } },
        },
        .assign => |right| {
            return .{
                .location = expr.location.combine(right.location),
                .kind = .{ .assign = .{
                    .left = expr,
                    .expr = right,
                } },
            };
        },
        .op_assign => |op_assign| {
            const location = expr.location.combine(op_assign.expr.location);
            return .{
                .location = location,
                .kind = .{ .op_assign = .{
                    .left = expr,
                    .kind = op_assign.kind,
                    .right = op_assign.expr,
                } },
            };
        },
    }
}

pub fn check(self: *Stmt.Expr, ctx: Check) main.Error!Stmt.ControlFlow {
    // no type hints to disallow `undefined;`
    const info = try self.expr.check(.{}, ctx);
    const typ = info.typ.unify(.{ .prime = .void }, self.expr.location, &ctx.s.failer);
    std.log.debug("stmt expr: {f}\n", .{typ});
    if (typ == .never) {
        return .never;
    }
    return .cont;
}

pub const Postfix = union(enum) {
    assign: Expr,
    none,
    op_assign: Stmt.OpAssign.Postfix,

    pub fn parse(ctx: *Parser) Parser.Error!Postfix {
        return ctx.either(.{
            Stmt.Assign.parseStmtPostfix,
            Stmt.OpAssign.parsePostfix,
        }) catch .none;
    }
};
