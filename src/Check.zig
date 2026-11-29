const std = @import("std");

const Failer = @import("Failer.zig");
const Item = @import("Item.zig");
const Program = @import("Program.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;

io: std.Io,
gpa: std.mem.Allocator,
arena: *std.heap.ArenaAllocator,
failer: Failer = .{},
program: *Program,
checked_mods: std.StringHashMap(void),
check_queue: std.Deque(usize) = .empty,
defers: std.ArrayList(Stmt) = .empty,
loops_nested: u16 = 0,
root: []const u8,
mod_id: usize,

pub const Fun = struct {
    s: *Check,
    header: Item.Fun.Header,
};

pub const Error = error{ OutOfMemory, Handled };

const Check = @This();

pub fn init(mod_id: usize, ctx: struct {
    io: std.Io,
    gpa: std.mem.Allocator,
    arena: *std.heap.ArenaAllocator,
    program: *Program,
    root: []const u8,
}) Check {
    return .{
        .io = ctx.io,
        .gpa = ctx.gpa,
        .arena = ctx.arena,
        .program = ctx.program,
        .checked_mods = .init(ctx.gpa),
        .root = ctx.root,
        .mod_id = mod_id,
    };
}

pub fn fun(self: *Check, header: Item.Fun.Header) Fun {
    return .{
        .s = self,
        .header = header,
    };
}

pub fn deinit(self: *Check) void {
    self.defers.deinit(self.gpa);
    self.check_queue.deinit(self.gpa);
    self.checked_mods.deinit();
    self.* = undefined;
}
