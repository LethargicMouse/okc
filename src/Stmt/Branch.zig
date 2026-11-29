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

condition: Expr,
body: Stmt.Block,

pub fn parse(ctx: *Parser) !Stmt.Branch {
    try ctx.expect(.parl, .loud);
    const condition: Expr = try .parse(ctx, .loud);
    try ctx.expect(.parr, .loud);
    const body: Stmt.Block = try .parse(ctx);
    return .{
        .condition = condition,
        .body = body,
    };
}

pub fn cond(
    condition: Val,
    then_label: u32,
    else_label: u32,
    ctx: *Codegen,
) !void {
    try ctx.buffer.print(ctx.gpa,
        \\
        \\  br i1 {f}, label %l{}, label %l{}
        \\l{}:
    , .{
        condition,
        then_label,
        else_label,
        then_label,
    });
}

pub fn uncond(to: u32, next: u32, ctx: *Codegen) !void {
    try ctx.buffer.print(ctx.gpa,
        \\
        \\  br label %l{}
        \\l{}:
    , .{ to, next });
}

pub fn gen(self: @This(), end_label: u32, kind: Kind, ctx: *Codegen) !void {
    const condition = try self.condition.gen(ctx);
    const then_label = ctx.counter.next();
    const else_label = ctx.counter.next();
    if (kind == .loop) {
        try ctx.loop_ends.append(ctx.gpa, else_label);
    }
    try cond(condition.bare, then_label, else_label, ctx);
    try self.body.gen(ctx);
    try uncond(end_label, else_label, ctx);
    if (kind == .loop) {
        _ = ctx.loop_ends.pop();
    }
}

pub fn check(self: *@This(), kind: Kind, ctx: Check.Fun) !Stmt.ControlFlow {
    const info = try self.condition.check(.{}, ctx);
    _ = info.typ.unify(.{ .prime = .bool }, self.condition.location, &ctx.s.failer);
    if (kind == .loop) {
        return self.body.checkLoop(ctx);
    } else {
        return self.body.check(ctx);
    }
}

pub const Kind = enum {
    loop,
    simple,
};
