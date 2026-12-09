const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const main = @import("main.zig");
const PtrHashMap = @import("ptr_hash_map.zig").PtrHashMap;
const SliceHashMap = @import("slice_hash_map.zig").SliceHashMap;

pub fn Memo(T: type) type {
    return struct {
        map: PtrHashMap(T, void) = .empty,
        slice_map: SliceHashMap(T, void) = .empty,

        const Self = @This();

        pub fn deinit(self: *Self, gpa: Allocator) void {
            self.map.deinit(gpa);
            self.slice_map.deinit(gpa);
            self.* = undefined;
        }

        pub fn box(
            self: *Self,
            val: T,
            gpa: Allocator,
            arena: *ArenaAllocator,
        ) main.Error!*const T {
            if (self.map.getKey(&val)) |ptr| {
                return ptr;
            }
            const ptr = try arena.allocator().create(T);
            ptr.* = val;
            try self.map.put(gpa, ptr, {});
            return ptr;
        }

        pub fn save(
            self: *Self,
            slice: []const T,
            gpa: Allocator,
            arena: *ArenaAllocator,
        ) main.Error![]const T {
            if (self.slice_map.getKey(slice)) |res| {
                return res;
            }
            const res = try arena.allocator().dupe(T, slice);
            try self.slice_map.put(gpa, res, {});
            return res;
        }
    };
}
