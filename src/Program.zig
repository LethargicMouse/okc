const std = @import("std");
const ArrayList = std.ArrayList;
const StringHashMap = std.StringHashMapUnmanaged;
const Allocator = std.mem.Allocator;

const Module = @import("Module.zig");

const Program = @This();
ast_modules: ArrayList(Module) = .empty,
modules: ArrayList(Module.Info) = .empty,
map: StringHashMap(usize) = .empty,

pub fn deinit(self: *Program, gpa: Allocator) void {
    for (self.modules.items) |*mod| {
        mod.deinit(gpa);
    }
    self.modules.deinit(gpa);
    self.ast_modules.deinit(gpa);
    self.map.deinit(gpa);
    self.* = undefined;
}
