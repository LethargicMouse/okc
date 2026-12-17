const Block = @import("../Block.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const CondBlock = @import("../CondBlock.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Error = main.Error;
const Parse = @import("../Parse.zig");
const Stmt = @import("../Stmt.zig");
const util = @import("../util.zig");

expr: Expr,
branches: []const Branch,

const Switch = @This();

pub fn gen(self: Switch, ctx: *Codegen) Codegen.Error!void {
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

pub fn check(self: *Switch, ctx: Check) Error!Stmt.ControlFlow {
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

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.swi, .quiet, ctx);
    try Parse.expect(.parl, .loud, ctx);
    const expr = try Expr.parse(.loud, ctx);
    try Parse.expect(.parr, .loud, ctx);
    try Parse.expect(.curl, .loud, ctx);
    const branches = try Parse.many(Branch.parse, .{}, ctx);
    try Parse.expect(.curr, .quiet, ctx);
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

    fn parse(ctx: Parse) Parse.Error!Branch {
        try Parse.expect(.case, .loud, ctx);
        const variants = try Parse.sepCollect(Expr.parse, .{.loud}, ctx);
        const body = try Block.parse(ctx);
        return .{ .variants = variants, .body = body };
    }
};
