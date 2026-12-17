const std = @import("std");
const math = std.math;
const Io = std.Io;
const ArrayList = std.ArrayList;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const Lexeme = @import("lexeme.zig").Lexeme;
const Lexer = @import("Lexer.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Memo = @import("memo.zig").Memo;
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;
const util = @import("util.zig");

const Parse = @This();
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

fn Sep(parse: anytype, Args: type) type {
    return struct {
        first: bool = true,
        args: Args,
        ctx: Parse,

        pub fn next(self: *@This()) main.Error!?ParseRes(parse) {
            if (self.first) {
                self.first = false;
                return maybe(parse, self.args, self.ctx);
            }
            try maybe(expect, .{ .comma, .quiet }, self.ctx) orelse return null;
            return maybe(parse, self.args, self.ctx);
        }
    };
}

pub fn sep(parse: anytype, args: anytype, ctx: Parse) Sep(parse, @TypeOf(args)) {
    return .{ .args = args, .ctx = ctx };
}

pub fn sepCollect(parse: anytype, args: anytype, ctx: Parse) main.Error![]ParseRes(parse) {
    var iter = sep(parse, args, ctx);
    return util.collect(&iter, ctx.gpa, ctx.arena);
}

pub fn either(comptime parses: anytype, ctx: Parse) Error!ParseRes(parses[0]) {
    inline for (parses) |parse| {
        if (try maybe(parse, .{}, ctx)) |res| {
            return res;
        }
    }
    return error.ParseFailed;
}

pub fn many(parse: anytype, args: anytype, ctx: Parse) Error![]ParseRes(parse) {
    var vec = ArrayList(ParseRes(parse)).empty;
    defer vec.deinit(ctx.gpa);
    return Parse.manyTo(&vec, parse, args, ctx);
}

pub fn manyTo(vec: anytype, parse: anytype, args: anytype, ctx: Parse) Error![]ParseRes(parse) {
    while (try maybe(parse, args, ctx)) |item| {
        try vec.append(ctx.gpa, item);
    }
    const slice = try ctx.arena.allocator().dupe(ParseRes(parse), vec.items);
    return slice;
}

fn ParseRes(fun: anytype) type {
    return @typeInfo(@typeInfo(@TypeOf(fun)).@"fn".return_type.?).error_union.payload;
}

pub fn maybe(parse: anytype, args: anytype, ctx: Parse) main.Error!?ParseRes(parse) {
    const cursor_before = ctx.s.cursor;
    const res = @call(.auto, parse, args ++ .{ctx}) catch |err| switch (err) {
        error.ParseFailed => {
            ctx.s.cursor = cursor_before;
            return null;
        },
        error.OutOfMemory => return error.OutOfMemory,
        error.Handled => return error.Handled,
    };
    return res;
}

pub fn parseName(mode: Mode, ctx: Parse) Error![]const u8 {
    return parseLexeme(.name, if (mode == .loud) "<name>" else null, ctx);
}

pub fn parseInt(ctx: Parse) Error!u64 {
    return parseLexeme(.int, null, ctx);
}

fn parseLexeme(
    comptime tag: @typeInfo(Lexeme).@"union".tag_type.?,
    fail_msg: ?[]const u8,
    ctx: Parse,
) Error!@typeInfo(Lexeme).@"union".field_types[@backingInt(tag)] {
    const next = ctx.tokens[ctx.s.cursor].lexeme;
    if (next == tag) {
        ctx.s.cursor += 1;
        return @field(next, @tagName(tag));
    }
    if (fail_msg) |msg| {
        try Parse.fail(msg, ctx);
    }
    return error.ParseFailed;
}

pub fn expect(lexeme: @typeInfo(Lexeme).@"union".tag_type.?, mode: Mode, ctx: Parse) Error!void {
    if (ctx.tokens[ctx.s.cursor].lexeme == lexeme) {
        ctx.s.cursor += 1;
    } else {
        if (mode == .loud) {
            try Parse.fail(Lexeme.describe(lexeme), ctx);
        }
        return error.ParseFailed;
    }
}

pub fn fail(msg: []const u8, ctx: Parse) main.Error!void {
    switch (math.order(ctx.s.cursor, ctx.s.err_cursor)) {
        .lt => {},
        .eq => {
            try ctx.s.err_msgs.append(ctx.gpa, msg);
        },
        .gt => {
            ctx.s.err_msgs.clearRetainingCapacity();
            try ctx.s.err_msgs.append(ctx.gpa, msg);
            ctx.s.err_cursor = ctx.s.cursor;
        },
    }
}
