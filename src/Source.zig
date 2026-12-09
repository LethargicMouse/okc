const std = @import("std");

const Location = @import("Location.zig");
const main = @import("main.zig");

code: []const u8,
name: []const u8,
lines: []const []const u8,

const Source = @This();

pub fn read(
    io: std.Io,
    gpa: std.mem.Allocator,
    arena: *std.heap.ArenaAllocator,
    path: []const u8,
    maybe_location: ?Location,
) main.Error!Source {
    const code = std.Io.Dir.cwd().readFileAlloc(io, path, arena.allocator(), .unlimited) catch {
        if (maybe_location) |location| {
            std.log.err("{f}\n     failed to read `{s}`", .{ location, path });
        } else {
            std.log.err("failed to read `{s}`", .{path});
        }
        return error.Handled;
    };
    var vec = std.ArrayList([]const u8).empty;
    defer vec.deinit(gpa);
    var iter = std.mem.splitAny(u8, code, "\r\n");
    while (iter.next()) |line| {
        try vec.append(gpa, line);
    }
    const lines = try arena.allocator().dupe([]const u8, vec.items);
    return .{
        .code = code,
        .name = path,
        .lines = lines,
    };
}
