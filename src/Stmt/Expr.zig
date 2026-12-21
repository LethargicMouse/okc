const std = @import("std");
const log = std.log;

const Assign = @import("../Assign.zig");
const Check = @import("../Check.zig");
const Expr = @import("../Expr.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Parse = @import("../Parse.zig");
const Stmt = @import("../Stmt.zig");

expr: Expr,

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const expr = try Expr.parse(.quiet, ctx);
    const postfix: Stmt.Expr.Postfix = try .parse(ctx);
    try Parse.expect(.semi, .loud, ctx);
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

pub fn check(self: *Stmt.Expr, ctx: Check) Error!Stmt.ControlFlow {
    // no type hints to disallow `undefined;`
    const info = try self.expr.check(.{}, ctx);
    const typ = info.typ.unify(.{ .prime = .void }, self.expr.location, &ctx.s.failer);
    log.debug("stmt expr: {f}", .{typ});
    if (typ == .never) {
        return .never;
    }
    return .cont;
}

pub const Postfix = union(enum) {
    assign: Expr,
    none,
    op_assign: Stmt.OpAssign.Postfix,

    pub fn parse(ctx: Parse) Parse.Error!Postfix {
        return Parse.either(.{
            Assign.parseStmtPostfix,
            Stmt.OpAssign.parsePostfix,
        }, ctx) catch .none;
    }
};
