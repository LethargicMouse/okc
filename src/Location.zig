const std = @import("std");

const Parser = @import("Parser.zig");
const Pos = @import("Pos.zig");

name: []const u8,
start: Pos,
end: Pos,
lines: []const []const u8,

const Location = @This();

pub fn get(ctx: *Parser) Location {
    return ctx.tokens[ctx.cursor].location;
}

pub fn format(self: Location, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.print(
        \\`{s}` at {f}:
        \\     |
    , .{ self.name, self.start });
    try line(writer, self.start.line, self.lines);
    if (self.start.line == self.end.line) {
        try underline(writer, self.start.symbol, self.end.symbol);
        return;
    }
    try underline(writer, self.start.symbol, self.lines[self.start.line - 1].len + 1);
    for (self.start.line + 1..self.end.line + 1) |i| {
        try line(writer, i, self.lines);
    }
    try underline(writer, 0, self.end.symbol);
}

fn line(writer: *std.Io.Writer, number: usize, lines: []const []const u8) std.Io.Writer.Error!void {
    try writer.print("\n{:>4} | {s}", .{ number, lines[number - 1] });
}

fn underline(writer: *std.Io.Writer, start: usize, end: usize) std.Io.Writer.Error!void {
    try writer.writeAll("\n     |");
    for (0..start) |_| {
        try writer.writeByte(' ');
    }
    for (start..end) |_| {
        try writer.writeByte('`');
    }
}

pub fn combine(a: Location, b: Location) Location {
    return .{
        .name = a.name,
        .lines = a.lines,
        .start = a.start,
        .end = b.end,
    };
}

pub const fake = Location{
    .lines = &.{},
    .name = "<unknown>",
    .start = .start,
    .end = .start,
};

pub fn eql(self: Location, other: Location) bool {
    return self.start.eql(other.start) and self.end.eql(other.end) and
        std.mem.eql(u8, self.name, other.name);
}

pub fn hashIn(self: Location, hasher: *std.hash.Wyhash) void {
    hasher.update(self.name);
    hasher.update(std.mem.asBytes(&self.start));
    hasher.update(std.mem.asBytes(&self.end));
}
