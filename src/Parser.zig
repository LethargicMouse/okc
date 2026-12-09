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
err_msgs: ArrayList([]const u8) = .empty,
tmp_name: []const u8 = undefined,
tmp_location: Location = undefined,
cursor: usize = 0,
err_cursor: usize = 0,

pub const Error = error{ParseFailed} || main.Error;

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

const Parser = @This();

pub fn init(
    gpa: Allocator,
    arena: *ArenaAllocator,
    typ_memo: *Memo(Typ),
    tokens: []const Lexer.Token,
) Parser {
    return .{
        .gpa = gpa,
        .arena = arena,
        .tokens = tokens,
        .typ_memo = typ_memo,
    };
}

pub fn sep(self: *Parser, parse: anytype, args: anytype) main.Error![]ParseRes(parse) {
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

pub fn either(self: *Parser, comptime parses: anytype) Error!ParseRes(parses[0]) {
    inline for (parses) |parse| {
        if (try self.maybe(parse, .{})) |res| {
            return res;
        }
    }
    return error.ParseFailed;
}

pub fn many(self: *Parser, parse: anytype, args: anytype) Error![]ParseRes(parse) {
    var vec = ArrayList(ParseRes(parse)).empty;
    defer vec.deinit(self.gpa);
    return self.manyTo(&vec, parse, args);
}

pub fn manyTo(self: *Parser, vec: anytype, parse: anytype, args: anytype) Error![]ParseRes(parse) {
    while (try self.maybe(parse, args)) |item| {
        try vec.append(self.gpa, item);
    }
    const slice = try self.arena.allocator().dupe(ParseRes(parse), vec.items);
    return slice;
}

fn ParseRes(fun: anytype) type {
    return @typeInfo(@typeInfo(@TypeOf(fun)).@"fn".return_type.?).error_union.payload;
}

pub fn maybe(self: *Parser, parse: anytype, args: anytype) main.Error!?ParseRes(parse) {
    const cursor_before = self.cursor;
    const res = @call(.auto, parse, .{self} ++ args) catch |err| switch (err) {
        error.ParseFailed => {
            self.cursor = cursor_before;
            return null;
        },
        error.OutOfMemory => return error.OutOfMemory,
        error.Handled => return error.Handled,
    };
    return res;
}

pub fn parseName(self: *Parser, mode: Mode) Error![]const u8 {
    return self.parseLexeme(.name, if (mode == .loud) "<name>" else null);
}

pub fn parseInt(self: *Parser) Error!u64 {
    return self.parseLexeme(.int, null);
}

fn parseLexeme(
    self: *Parser,
    comptime tag: @typeInfo(Lexeme).@"union".tag_type.?,
    fail_msg: ?[]const u8,
) Error!@typeInfo(Lexeme).@"union".field_types[@backingInt(tag)] {
    const next = self.tokens[self.cursor].lexeme;
    if (next == tag) {
        self.cursor += 1;
        return @field(next, @tagName(tag));
    }
    if (fail_msg) |msg| {
        try self.fail(msg);
    }
    return error.ParseFailed;
}

pub fn deinit(self: *Parser) void {
    self.gpa.free(self.tokens);
    self.err_msgs.deinit(self.gpa);
    self.* = undefined;
}

pub fn expect(self: *Parser, lexeme: @typeInfo(Lexeme).@"union".tag_type.?, mode: Mode) Error!void {
    if (self.tokens[self.cursor].lexeme == lexeme) {
        self.cursor += 1;
    } else {
        if (mode == .loud) {
            try self.fail(Lexeme.describe(lexeme));
        }
        return error.ParseFailed;
    }
}

pub fn fail(self: *Parser, msg: []const u8) main.Error!void {
    switch (math.order(self.cursor, self.err_cursor)) {
        .lt => {},
        .eq => {
            try self.err_msgs.append(self.gpa, msg);
        },
        .gt => {
            self.err_msgs.clearRetainingCapacity();
            try self.err_msgs.append(self.gpa, msg);
            self.err_cursor = self.cursor;
        },
    }
}
