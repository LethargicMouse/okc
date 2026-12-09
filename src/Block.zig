const std = @import("std");
const ArrayList = std.ArrayList;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const main = @import("main.zig");
const Parse = @import("Parse.zig");
const Scope = @import("Scope.zig");
const Stmt = @import("Stmt.zig");

stmts: []Stmt,
loop: bool,

const Block = @This();

pub fn parse(ctx: Parse) Parse.Error!Block {
    try Parse.expect(.curl, .loud, ctx);
    var vec = ArrayList(Stmt).empty;
    defer vec.deinit(ctx.gpa);
    const stmts = try Parse.manyTo(&vec, Stmt.parse, .{}, ctx.withStmts(&vec));
    try Parse.expect(.curr, .quiet, ctx);
    return .{ .stmts = stmts, .loop = false };
}

pub fn gen(self: Block, ctx: *Codegen) Codegen.Error!void {
    const rbp = ctx.defers.items.len;
    for (self.stmts) |stmt| {
        try stmt.gen(ctx);
    }
    while (ctx.defers.items.len > rbp) {
        try ctx.defers.pop().?.gen(ctx);
    }
}

pub fn checkLoop(self: Block, ctx: Check) main.Error!Stmt.ControlFlow {
    const res = try self.check(ctx.inLoop());
    switch (res) {
        .brek, .cont => return .cont,
        else => return res,
    }
}

pub fn check(self: Block, ctx: Check) main.Error!Stmt.ControlFlow {
    var res: Stmt.ControlFlow = .cont;
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);
    for (self.stmts, 0..) |*stmt, i| {
        const control_flow = try stmt.check(ctx.inScope(&scope));
        if (control_flow != .cont) {
            if (res == .cont) {
                res = control_flow;
            }
            if (i + 1 != self.stmts.len) {
                ctx.s.failer.fail(self.stmts[i + 1].location, "statement is unreachable", .{});
            }
        }
    }
    return res;
}
