const ok = @import("ok.zig");
const Error = ok.Error;
const PtrHashMap = @import("ptr_hash_map.zig").PtrHashMap;
const SliceHashMap = @import("slice_hash_map.zig").SliceHashMap;

pub fn Memo(T: type) type {
    return struct {
        map: PtrHashMap(T, void) = .empty,
        slice_map: SliceHashMap(T, void) = .empty,

        const Self = @This();

        pub fn deinit(self: *Self) void {
            self.map.deinit(ok.gpa);
            self.slice_map.deinit(ok.gpa);
            self.* = .{};
        }

        pub fn box(self: *Self, val: T) Error!*const T {
            if (self.map.getKey(&val)) |ptr| {
                return ptr;
            }
            const ptr = try ok.arena.allocator().create(T);
            ptr.* = val;
            try self.map.put(ok.gpa, ptr, {});
            return ptr;
        }

        pub fn save(self: *Self, slice: []const T) Error![]const T {
            if (self.slice_map.getKey(slice)) |res| {
                return res;
            }
            const res = try ok.arena.allocator().dupe(T, slice);
            try self.slice_map.put(ok.gpa, res, {});
            return res;
        }
    };
}
