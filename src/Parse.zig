const std = @import("std");
const math = std.math;
const Io = std.Io;
const ArrayList = std.ArrayList;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const Lexeme = @import("lexeme.zig").Lexeme;
const Lexer = @import("Lexer.zig");
const Location = @import("Location.zig");
const Memo = @import("memo.zig").Memo;
const Typ = @import("typ.zig").Typ;
const main = @import("main.zig");

gpa: Allocator,
tokens: []const Lexer.Token,
typ_memo: *Memo(Typ),
arena: *ArenaAllocator,
s: *State,

pub const Error = error{ParseFailed} || main.Error;

pub const State = struct {
    err_msgs: ArrayList([]const u8) = .empty,
    tmp_name: []const u8 = undefined,
    tmp_location: Location = undefined,
    cursor: usize = 0,
    err_cursor: usize = 0,

    pub fn deinit(self: *State, gpa: Allocator) void {
        self.err_msgs.deinit(gpa);
        self.* = undefined;
    }
};

pub const ErrMsgsPrinter = struct {
    msgs: []const []const u8,
    found: []const u8,

    pub fn format(self: ErrMsgsPrinter, writer: *Io.Writer) Io.Writer.Error!void {
        if (self.msgs.len == 1) {
            try writer.print("     expected  {s}\n        found  {s}", .{ self.msgs[0], self.found });
            return;
        }
        try writer.writeAll("     expected:");
        for (self.msgs) |msg| {
            try writer.print("\n       - {s}", .{msg});
        }
        try writer.print("\n     found  {s}", .{self.found});
    }
};

pub const Mode = enum {
    loud,
    quiet,
};

const Parse = @This();

pub fn sep(self: Parse, parse: anytype, args: anytype) main.Error![]ParseRes(parse) {
    var vec = ArrayList(ParseRes(parse)).empty;
    defer vec.deinit(self.gpa);
    if (try self.maybe(parse, args)) |first| {
        try vec.append(self.gpa, first);
        while (true) {
            try self.maybe(expect, .{ .comma, .quiet }) orelse break;
            if (try self.maybe(parse, args)) |item| {
                try vec.append(self.gpa, item);
            } else break;
        }
    }
    const slice = try self.arena.allocator().dupe(ParseRes(parse), vec.items);
    return slice;
}

pub fn either(self: Parse, comptime parses: anytype) Error!ParseRes(parses[0]) {
    inline for (parses) |parse| {
        if (try self.maybe(parse, .{})) |res| {
            return res;
        }
    }
    return error.ParseFailed;
}

pub fn many(self: Parse, parse: anytype, args: anytype) Error![]ParseRes(parse) {
    var vec = ArrayList(ParseRes(parse)).empty;
    defer vec.deinit(self.gpa);
    return self.manyTo(&vec, parse, args);
}

pub fn manyTo(self: Parse, vec: anytype, parse: anytype, args: anytype) Error![]ParseRes(parse) {
    while (try self.maybe(parse, args)) |item| {
        try vec.append(self.gpa, item);
    }
    const slice = try self.arena.allocator().dupe(ParseRes(parse), vec.items);
    return slice;
}

fn ParseRes(fun: anytype) type {
    return @typeInfo(@typeInfo(@TypeOf(fun)).@"fn".return_type.?).error_union.payload;
}

pub fn maybe(self: Parse, parse: anytype, args: anytype) main.Error!?ParseRes(parse) {
    const cursor_before = self.s.cursor;
    const res = @call(.auto, parse, .{self} ++ args) catch |err| switch (err) {
        error.ParseFailed => {
            self.s.cursor = cursor_before;
            return null;
        },
        error.OutOfMemory => return error.OutOfMemory,
        error.Handled => return error.Handled,
    };
    return res;
}

pub fn parseName(self: Parse, mode: Mode) Error![]const u8 {
    return self.parseLexeme(.name, if (mode == .loud) "<name>" else null);
}

pub fn parseInt(self: Parse) Error!u64 {
    return self.parseLexeme(.int, null);
}

fn parseLexeme(
    self: Parse,
    comptime tag: @typeInfo(Lexeme).@"union".tag_type.?,
    fail_msg: ?[]const u8,
) Error!@typeInfo(Lexeme).@"union".field_types[@backingInt(tag)] {
    const next = self.tokens[self.s.cursor].lexeme;
    if (next == tag) {
        self.s.cursor += 1;
        return @field(next, @tagName(tag));
    }
    if (fail_msg) |msg| {
        try self.fail(msg);
    }
    return error.ParseFailed;
}

pub fn expect(self: Parse, lexeme: @typeInfo(Lexeme).@"union".tag_type.?, mode: Mode) Error!void {
    if (self.tokens[self.s.cursor].lexeme == lexeme) {
        self.s.cursor += 1;
    } else {
        if (mode == .loud) {
            try self.fail(Lexeme.describe(lexeme));
        }
        return error.ParseFailed;
    }
}

pub fn fail(self: Parse, msg: []const u8) main.Error!void {
    switch (math.order(self.s.cursor, self.s.err_cursor)) {
        .lt => {},
        .eq => {
            try self.s.err_msgs.append(self.gpa, msg);
        },
        .gt => {
            self.s.err_msgs.clearRetainingCapacity();
            try self.s.err_msgs.append(self.gpa, msg);
            self.s.err_cursor = self.s.cursor;
        },
    }
}
