const std = @import("std");

const ok = @import("ok.zig");
const Error = ok.Error;

const Pos = @This();
line: u32,
symbol: u32,

pub fn makePoses(code: []const u8) Error![]const Pos {
    var res = try ok.arena.allocator().alloc(Pos, code.len + 1);
    var current = start;
    for (code, res[0..code.len]) |c, *pos| {
        pos.* = current;
        if (c == '\n') {
            current.line += 1;
            current.symbol = 1;
        } else current.symbol += 1;
    }
    res[code.len] = current;
    return res;
}

pub fn format(self: Pos, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.print("{}:{}", .{ self.line, self.symbol });
}

pub const start = Pos{ .line = 1, .symbol = 1 };

pub fn eql(self: Pos, other: Pos) bool {
    return self.line == other.line and self.symbol == other.symbol;
}
