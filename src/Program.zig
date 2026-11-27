const std = @import("std");

const okc = @import("okc");

ast_modules: std.ArrayList(okc.Module) = .empty,
map: std.StringHashMap(usize),
modules: std.ArrayList(okc.Module.Info) = .empty,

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
