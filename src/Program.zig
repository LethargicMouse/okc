const std = @import("std");

const Failer = @import("Failer.zig");
const Module = @import("Module.zig");
const Stmt = @import("Stmt.zig");

ast_modules: std.ArrayList(Module) = .empty,
map: std.StringHashMap(usize),
modules: std.ArrayList(Module.Info) = .empty,

const Program = @This();

pub fn init(gpa: std.mem.Allocator) @This() {
    return .{
        .map = .init(gpa),
    };
}

pub fn deinit(self: *@This(), gpa: std.mem.Allocator) void {
    for (self.modules.items) |*mod| {
        mod.deinit(gpa);
    }
    self.modules.deinit(gpa);
    self.ast_modules.deinit(gpa);
    self.map.deinit();
    self.* = undefined;
}
