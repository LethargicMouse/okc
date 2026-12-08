const std = @import("std");
const Writer = std.Io.Writer;

const Layout = @import("../Layout.zig");

pub const Prime = enum {
    bool,
    i32,
    i64,
    u32,
    u64,
    u8, // zlinter-disable-current-line field_naming
    void,

    pub fn getLayout(self: Prime) Layout {
        return switch (self) {
            .u8, .bool => .new(1, 1),
            .i32, .u32 => .new(4, 4),
            .i64, .u64 => .new(8, 8),
            .void => .new(0, 1),
        };
    }

    pub fn format(self: Prime, writer: *Writer) Writer.Error!void {
        try writer.writeAll(@tagName(self));
    }

    pub fn isNumber(self: Prime) bool {
        switch (self) {
            .i32, .i64, .u8, .u32, .u64 => return true,
            .bool, .void => return false,
        }
    }

    pub fn hashIn(self: Prime, hasher: *std.hash.Wyhash) void {
        hasher.update(&.{@backingInt(self)});
    }
};
