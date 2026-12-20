const std = @import("std");

const ok = @import("ok.zig");
const Error = ok.Error;

line: u32,
symbol: u32,

pub fn makePoses(gpa: std.mem.Allocator, code: []const u8) Error![]const @This() {
    var vec = try std.ArrayList(@This()).initCapacity(gpa, code.len + 1);
    var current = start;
    for (code) |c| {
        try vec.append(gpa, current);
        if (c == '\n') {
            current.line += 1;
            current.symbol = 1;
        } else {
            current.symbol += 1;
        }
    }
    try vec.append(gpa, current);
    return vec.toOwnedSlice(gpa);
}

pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.print("{}:{}", .{ self.line, self.symbol });
}

pub const start = @This(){ .line = 1, .symbol = 1 };

pub fn eql(self: @This(), other: @This()) bool {
    return self.line == other.line and self.symbol == other.symbol;
}
