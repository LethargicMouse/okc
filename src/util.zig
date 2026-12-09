const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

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
