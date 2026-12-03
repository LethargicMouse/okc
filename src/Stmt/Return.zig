const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

expr: ?Expr,

pub fn parseStmt(ctx: *Parser) !Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.ret, .quiet);
    const expr = try ctx.maybe(Expr.parse, .{.loud});
    try ctx.expect(.semi, .loud);
    return .{
        .location = location,
        .kind = .{ .ret = .{
            .expr = expr,
        } },
    };
}

pub fn gen(self: @This(), ctx: *Codegen) !void {
    var i = ctx.defers.items.len;
    while (i > 0) {
        i -= 1;
        try ctx.defers.items[i].gen(ctx);
    }
    if (self.expr) |expr| {
        const val = try expr.gen(ctx);
        try ctx.buffer.print(ctx.gpa, "\n  ret {f}", .{val});
    } else {
        try ctx.buffer.print(ctx.gpa, "\n  ret void", .{});
    }
}

pub fn check(ret: *@This(), location: Location, ctx: Check.Fun) !Stmt.ControlFlow {
    std.log.debug("ret stmt, expect `{f}`", .{ctx.header.ret_typ});
    if (ret.expr) |*expr| {
        const info = try expr.check(.{ .typ = ctx.header.ret_typ }, ctx);
        _ = info.typ.unify(ctx.header.ret_typ, expr.location, &ctx.s.failer);
    } else if (!ctx.header.ret_typ.isVoid()) {
        ctx.s.failer.fail(location, "should return a value", .{});
    }
    return .ret;
}
