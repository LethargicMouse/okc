const std = @import("std");

const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;

code: []const u8,
name: []const u8,
lines: []const []const u8,

const Source = @This();

pub fn new(name: []const u8, code: []const u8) Error!Source {
    var vec = std.ArrayList([]const u8).empty;
    defer vec.deinit(ok.gpa);
    var iter = std.mem.splitAny(u8, code, "\r\n");
    while (iter.next()) |line| try vec.append(ok.gpa, line);
    const lines = try ok.arena.allocator().dupe([]const u8, vec.items);
    return .{ .code = code, .name = name, .lines = lines };
}

pub fn read(path: []const u8, maybe_location: ?Location) Error!Source {
    const code = std.Io.Dir.cwd()
        .readFileAlloc(ok.io, path, ok.arena.allocator(), .unlimited) catch {
        if (maybe_location) |location| {
            std.log.err("{f}\n     failed to read `{s}`", .{ location, path });
        } else {
            std.log.err("failed to read `{s}`", .{path});
        }
        return error.Handled;
    };
    return new(path, code);
}
