const std = @import("std");
const ArenaAllocator = std.heap.ArenaAllocator;
const ArrayList = std.ArrayList;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

fn IterItem(iter: anytype) type {
    return @typeInfo(@typeInfo(Collect(iter)).error_union.payload).pointer.child;
}

fn Collect(iter: type) type {
    return switch (@typeInfo(IterRet(iter))) {
        .error_union => |u| (u.error_set || Allocator.Error)![]@typeInfo(u.payload).optional.child,
        .optional => |o| Allocator.Error![]o.child,
        else => @compileError("bad iterator"),
    };
}

fn IterRet(iter: type) type {
    return @TypeOf(@typeInfo(iter).pointer.child.next(undefined));
}

pub fn collect(
    iter: anytype,
    gpa: Allocator,
    arena: *ArenaAllocator,
) Collect(@TypeOf(iter)) {
    var vec = ArrayList(IterItem(@TypeOf(iter))).empty;
    defer vec.deinit(gpa);
    switch (@typeInfo(IterRet(@TypeOf(iter)))) {
        .error_union => while (try iter.next()) |item|
            try vec.append(gpa, item),
        .optional => while (iter.next()) |item|
            try vec.append(gpa, item),
        else => comptime unreachable,
    }
    return arena.allocator().dupe(IterItem(@TypeOf(iter)), vec.items);
}

pub const Concat = struct {
    items: []const []const u8,

    pub fn format(self: Concat, writer: *Writer) Writer.Error!void {
        if (self.items.len != 0) {
            try writer.writeAll(self.items[0]);
            for (self.items[1..]) |item| {
                try writer.print(" {s}", .{item});
            }
        }
    }
};

pub const Counter = struct {
    count: u32 = 0,

    pub fn next(self: *Counter) u32 {
        self.count += 1;
        return self.count + 1;
    }
};

pub fn box(val: anytype, gpa: Allocator) *@TypeOf(val) {
    const ptr = gpa.create(@TypeOf(val));
    ptr.* = val;
    return ptr;
}
