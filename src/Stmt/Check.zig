const std = @import("std");

const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Program = @import("../Program.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;

gpa: std.mem.Allocator,
arena: *std.heap.ArenaAllocator,
program: *Program,
vars_stack: std.ArrayList([]const u8) = .empty,
defers: std.ArrayList(*const Stmt) = .empty,
loops_nested: u16 = 0,
failer: *Failer,
mod_id: usize,
header: Item.Fun.Header,

const Check = @This();

pub fn deinit(self: *Check) void {
    self.freeVars(0);
    self.vars_stack.deinit(self.gpa);
    self.defers.deinit(self.gpa);
    self.* = undefined;
}

pub fn declare(
    ctx: *Check,
    name: []const u8,
    location: Location,
    vari: Stmt.Declare.Info,
) !void {
    if (Item.Info.getNamed(name, ctx)) |prev| {
        ctx.failer.alreadyDeclared(location, name, prev.location);
        return;
    }
    try ctx.vars_stack.append(ctx.gpa, name);
    try Module.Info.getCurrent(ctx).items.put(name, .{
        .public = false,
        .used = false,
        .location = location,
        .kind = .{ .vari = vari },
    });
}

pub fn exprCheckCtx(self: Check) Expr.Check {
    return .{
        .gpa = self.gpa,
        .arena = self.arena,
        .program = self.program,
        .failer = self.failer,
        .mod_id = self.mod_id,
        .context = self.header.context,
    };
}

pub fn typCheckCtx(self: Check) Typ.Check {
    return .{
        .gpa = self.gpa,
        .failer = self.failer,
        .program = self.program,
        .mod_id = self.mod_id,
        .arena = self.arena,
    };
}

pub fn freeVars(self: *Check, rbp: usize) void {
    for (self.vars_stack.items[rbp..]) |name| {
        self.freeVar(name);
    }
    self.vars_stack.shrinkRetainingCapacity(rbp);
}

pub fn freeVar(ctx: Check, name: []const u8) void {
    const item = Module.Info.getCurrent(ctx).items.fetchRemove(name).?.value;
    item.checkUsage(name, ctx.failer);
}
