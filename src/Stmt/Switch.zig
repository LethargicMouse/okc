const Block = @import("../Block.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const CondBlock = @import("../CondBlock.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");

expr: Expr,
branches: []const Branch,

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!void {
    const expr_ref = try self.expr.genRef(ctx);
    const tag = try expr_ref.loadTag(ctx);
    const swi_end_label = ctx.counter.next();
    try ctx.buffer.print(ctx.gpa, "\n  switch i32 %t{}, label %l{} [", .{ tag, swi_end_label });
    const labels = try ctx.gpa.alloc(u32, self.branches.len);
    defer ctx.gpa.free(labels);
    for (self.branches, labels) |branch, *label| {
        label.* = ctx.counter.next();
        for (branch.variants) |variant| {
            try ctx.buffer.appendSlice(ctx.gpa, "\n    ");
            const index = try variant.genInt(ctx);
            try ctx.buffer.print(ctx.gpa, "\n    i32 {}, label %l{}", .{ index, label.* });
        }
    }
    try ctx.buffer.print(ctx.gpa, "\n  ]\nl{}:", .{swi_end_label});
    const end_label = ctx.counter.next();
    for (self.branches, labels) |branch, label| {
        try ctx.uncond(end_label, label);
        try branch.body.gen(ctx);
    }
    try ctx.uncond(end_label, end_label);
}

pub fn check(self: *@This(), ctx: Check) main.Error!Stmt.ControlFlow {
    const expr = try self.expr.check(.{}, ctx);
    var res: Stmt.ControlFlow = .ret;
    for (self.branches) |branch| {
        for (branch.variants) |*variant| {
            const info = try variant.check(.{ .typ = expr.typ }, ctx);
            _ = info.typ.unify(expr.typ, variant.location, &ctx.s.failer);
        }
        const control_flow = try branch.body.check(ctx);
        if (@backingInt(control_flow) < @backingInt(res)) {
            res = control_flow;
        }
    }
    return res;
}

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.swi, .quiet);
    try ctx.expect(.parl, .loud);
    const expr: Expr = try .parse(ctx, .loud);
    try ctx.expect(.parr, .loud);
    try ctx.expect(.curl, .loud);
    const branches = try ctx.many(Branch.parse, .{});
    try ctx.expect(.curr, .quiet);
    return .{
        .location = location,
        .kind = .{ .swi = .{
            .expr = expr,
            .branches = branches,
        } },
    };
}

pub const Branch = struct {
    variants: []Expr,
    body: Block,

    fn parse(ctx: *Parser) Parser.Error!@This() {
        try ctx.expect(.case, .loud);
        const variants = try ctx.sep(Expr.parse, .{.loud});
        const body = try Block.parse(ctx);
        return .{
            .variants = variants,
            .body = body,
        };
    }
};
