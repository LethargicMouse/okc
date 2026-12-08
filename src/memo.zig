const std = @import("std");

const PtrHashMap = @import("ptr_hash_map.zig").PtrHashMap;
const SliceHashMap = @import("slice_hash_map.zig").SliceHashMap;

pub fn Memo(T: type) type {
    return struct {
        map: PtrHashMap(T, void),
        slice_map: SliceHashMap(T, void),

        const Self = @This();

        pub fn init(gpa: std.mem.Allocator) Self {
            return .{
                .map = .init(gpa),
                .slice_map = .init(gpa),
            };
        }

        pub fn deinit(self: *Self) void {
            self.map.deinit();
            self.slice_map.deinit();
            self.* = undefined;
        }

        pub fn box(
            self: *Self,
            val: T,
            arena: *std.heap.ArenaAllocator,
        ) error{OutOfMemory}!*const T {
            if (self.map.getKey(&val)) |ptr| {
                return ptr;
            }
            const ptr = try arena.allocator().create(T);
            ptr.* = val;
            try self.map.put(ptr, {});
            return ptr;
        }

        pub fn save(
            self: *Self,
            slice: []const T,
            arena: *std.heap.ArenaAllocator,
        ) error{OutOfMemory}![]const T {
            if (self.slice_map.getKey(slice)) |res| {
                return res;
            }
            const res = try arena.allocator().dupe(T, slice);
            try self.slice_map.put(res, {});
            return res;
        }
    };
}
