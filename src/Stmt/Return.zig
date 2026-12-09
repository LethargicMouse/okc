const std = @import("std");
const log = std.log;

const main = @import("../main.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parse = @import("../Parse.zig");
const Stmt = @import("../Stmt.zig");

expr: ?Expr,

const Return = @This();

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.ret, .quiet, ctx);
    const expr = try Parse.maybe(Expr.parse, .{.loud}, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .location = location,
        .kind = .{ .ret = .{
            .expr = expr,
        } },
    };
}

pub fn gen(self: Return, ctx: *Codegen) Codegen.Error!void {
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

pub fn check(ret: *Return, location: Location, ctx: Check) main.Error!Stmt.ControlFlow {
    log.debug("ret stmt, expect `{f}`", .{ctx.header.ret_typ});
    if (ret.expr) |*expr| {
        const info = try expr.check(.{ .typ = ctx.header.ret_typ }, ctx);
        _ = info.typ.unify(ctx.header.ret_typ, expr.location, &ctx.s.failer);
    } else if (!ctx.header.ret_typ.isVoid()) {
        ctx.s.failer.fail(location, "should return a value", .{});
    }
    return .ret;
}
