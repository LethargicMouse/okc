const Block = @import("Block.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Location = @import("Location.zig");
const MaybeCapture = @import("MaybeCapture.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Scope = @import("Scope.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;

branch: CondBlock,
else_ifs: []CondBlock,
else_block: Block,

const Cond = union(enum) {
    simple: Expr,
    maybe: MaybeCapture,

    fn check(self: *Cond, ctx: Check) Error!void {
        switch (self.*) {
            .simple => |*cond| {
                const info = try cond.check(.{}, ctx);
                _ = info.typ.unify(.{ .prime = .bool }, cond.location, &ctx.s.failer);
            },
            .maybe => |*capture| try capture.check(ctx),
        }
    }

    fn gen(self: Cond, else_label: u32, ctx: *Codegen) Codegen.Error!void {
        switch (self) {
            .simple => |cond| {
                const val = try cond.gen(ctx);
                const then_label = ctx.counter.next();
                try ctx.cond(val.b, then_label, else_label);
            },
            .maybe => unreachable,
        }
    }

    fn parse(ctx: Parse) Parse.Error!Cond {
        return Parse.either(.{ parseMaybe, parseSimple }, ctx);
    }

    fn parseMaybe(ctx: Parse) Parse.Error!Cond {
        return .{ .maybe = try .parse(ctx) };
    }

    fn parseSimple(ctx: Parse) Parse.Error!Cond {
        return .{ .simple = try .parse(.loud, ctx) };
    }
};

const CondBlock = struct {
    condition: Cond,
    body: Block,

    pub fn parse(ctx: Parse) Parse.Error!CondBlock {
        const condition = try Cond.parse(ctx);
        const body = try Block.parse(ctx);
        return .{
            .condition = condition,
            .body = body,
        };
    }

    pub fn gen(self: CondBlock, end_label: u32, ctx: *Codegen) Codegen.Error!void {
        const else_label = ctx.counter.next();
        try self.condition.gen(else_label, ctx);
        try self.body.gen(ctx);
        try ctx.uncond(end_label, else_label);
    }

    pub fn check(self: *CondBlock, ctx: Check) Error!Stmt.ControlFlow {
        var scope = Scope.init(ctx.scope);
        defer scope.deinit(ctx);

        try self.condition.check(ctx.inScope(&scope));
        return self.body.check(ctx.inScope(&scope));
    }
};

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.iff, .quiet, ctx);
    const branch: CondBlock = try .parse(ctx);
    const else_ifs = try Parse.many(parseElseIf, .{}, ctx);
    const else_branch = try Parse.maybe(parseElse, .{}, ctx) orelse Block{ .stmts = &.{}, .loop = false };
    return .{
        .location = location,
        .kind = .{ .iff = .{
            .branch = branch,
            .else_ifs = else_ifs,
            .else_block = else_branch,
        } },
    };
}

fn parseElseIf(ctx: Parse) Parse.Error!CondBlock {
    try Parse.expect(.els, .quiet, ctx);
    try Parse.expect(.iff, .quiet, ctx);
    return .parse(ctx);
}

fn parseElse(ctx: Parse) Parse.Error!Block {
    try Parse.expect(.els, .loud, ctx);
    return .parse(ctx);
}

pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!void {
    const end_label = ctx.counter.next();
    try self.branch.gen(end_label, ctx);
    for (self.else_ifs) |branch| {
        try branch.gen(end_label, ctx);
    }
    try self.else_block.gen(ctx);
    try ctx.uncond(end_label, end_label);
}

pub fn check(self: *@This(), ctx: Check) Error!Stmt.ControlFlow {
    var res = try self.branch.check(ctx);
    for (self.else_ifs) |*branch| {
        const control_flow = try branch.check(ctx);
        if (@backingInt(control_flow) < @backingInt(res)) {
            res = control_flow;
        }
    }
    const control_flow = try self.else_block.check(ctx);
    if (@backingInt(control_flow) < @backingInt(res)) {
        res = control_flow;
    }
    return res;
}
