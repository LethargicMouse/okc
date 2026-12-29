const std = @import("std");
const ascii = std.ascii;
const fmt = std.fmt;
const mem = std.mem;
const assert = std.debug.assert;
const ArrayList = std.ArrayList;
const testing = std.testing;

const Lexeme = @import("lexeme.zig").Lexeme;
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Pos = @import("Pos.zig");
const Source = @import("Source.zig");

source: Source,
poses: []const Pos,
cursor: usize = 0,

const Lexer = @This();

pub fn init(source: Source) Error!Lexer {
    const poses = try Pos.makePoses(source.code);
    return .{
        .source = source,
        .poses = poses,
    };
}

pub fn lex(self: *Lexer) Error![]const Token {
    var vec = ArrayList(Token).empty;
    errdefer vec.deinit(ok.gpa);
    try self.populate(&vec);
    return vec.toOwnedSlice(ok.gpa);
}

fn populate(self: *Lexer, res: *ArrayList(Token)) !void {
    while (true) {
        const before_skip = self.cursor;
        self.skip();
        if (self.cursor == self.source.code.len) {
            // so that eof is right after last lexeme
            self.cursor = before_skip;
            try res.append(ok.gpa, self.makeToken(.eof, 0));
            break;
        }
        if (self.lexNext()) |token| {
            try res.append(ok.gpa, token);
            continue;
        }
        try res.append(ok.gpa, self.makeToken(.invalid, 1));
        break;
    }
}

fn skip(self: *Lexer) void {
    var dirty = true;
    while (dirty) {
        dirty = false;
        self.skipSpaces(&dirty);
        self.skipComment(&dirty);
    }
}

fn skipSpaces(self: *Lexer, dirty: *bool) void {
    const spaces = self.takeWhile(ascii.isWhitespace);
    if (spaces.len > 0) {
        dirty.* = true;
        self.cursor += spaces.len;
    }
}

fn skipComment(self: *Lexer, dirty: *bool) void {
    if (mem.startsWith(u8, self.getRest(), "//")) {
        dirty.* = true;
        while (self.cursor < self.source.code.len and self.source.code[self.cursor] != '\n') {
            self.cursor += 1;
        }
        if (self.cursor != self.source.code.len) {
            self.cursor += 1;
        }
    }
}

fn lexNext(self: *Lexer) ?Token {
    return self.lexByList() orelse
        self.lexVerbal() orelse
        self.lexInt() orelse
        self.lexStr() orelse
        self.lexChar() orelse
        self.lexBuiltin();
}

fn lexBuiltin(self: *Lexer) ?Token {
    if (self.getRest()[0] != '#') {
        return null;
    }
    self.cursor += 1;
    const name = self.takeWhile(isNameChar);
    self.cursor -= 1;
    if (name.len == 0 or !isNameFirstChar(name[0])) {
        return self.makeToken(.hash, 1);
    }
    if (mem.eql(u8, name, "size")) {
        return self.makeToken(.sizeof, 5);
    }
    return self.makeToken(.bad_builtin, 1 + name.len);
}

test lexChar {
    ok.reinit(testing.io, testing.allocator);
    ok.arena = .init(ok.gpa);
    defer ok.arena.deinit();
    try testLexChar("'a", .unclosed_char, 2);
    try testLexChar("'ab'", .unclosed_char, 2);
    try testLexChar("'a'x", .{ .char = 'a' }, 3);
    try testLexChar("'\\", .unclosed_char, 2);
    try testLexChar("'\\\\", .unclosed_char, 3);
    try testLexChar("'\\z", .unclosed_char, 3);
    try testLexChar("'\\z'", .invalid_char, 4);
    try testLexChar("'\\n'", .{ .char = '\n' }, 4);
}

fn testLexChar(code: []const u8, res: ?Lexeme, len: u64) !void {
    assert(ok.initialized);
    var lexer = Lexer{ .poses = try Pos.makePoses(code), .source = try .new("<test>", code) };
    const mtok = lexer.lexChar();
    if (mtok) |tok| {
        try testing.expectEqual(res, tok.lexeme);
        try testing.expectEqual(len, tok.location.end.symbol - tok.location.start.symbol);
    } else try testing.expectEqual(res, null);
}

fn lexChar(self: *Lexer) ?Token {
    const rest = self.getRest();
    if (!mem.startsWith(u8, rest, "'")) return null;
    if (rest.len == 1) return self.makeToken(.unclosed_char, 1);
    if (rest.len == 2) return self.makeToken(.unclosed_char, 2);
    if (rest[1] != '\\') {
        if (rest[2] != '\'') return self.makeToken(.unclosed_char, 2);
        return self.makeToken(.{ .char = rest[1] }, 3);
    }
    const msc = makeControlChar(rest[2]);
    if (rest.len == 3 or rest[3] != '\'') return self.makeToken(.unclosed_char, 3);
    const special_char = msc orelse return self.makeToken(.invalid_char, 4);
    return self.makeToken(.{ .char = special_char }, 4);
}

fn makeControlChar(c: u8) ?u7 {
    return switch (c) {
        'n' => '\n',
        else => null,
    };
}

fn lexStr(self: *Lexer) ?Token {
    if (self.source.code[self.cursor] != '"') {
        return null;
    }
    const start = self.cursor;
    self.cursor += 1;
    while (self.cursor < self.source.code.len and self.source.code[self.cursor] != '"') {
        self.cursor += 1;
    }
    if (self.cursor == self.source.code.len) {
        self.cursor = start;
        return self.makeToken(.unclosed_str, 1);
    }
    const end = self.cursor;
    self.cursor = start;
    const str = self.source.code[start + 1 .. end];
    return self.makeToken(.{ .str = str }, end + 1 - start);
}

fn lexInt(self: *Lexer) ?Token {
    const res = self.takeWhile(ascii.isDigit);
    if (res.len == 0) {
        return null;
    }
    const int = fmt.parseInt(u64, res, 10) catch {
        return self.makeToken(.int_too_big, res.len);
    };
    return self.makeToken(.{ .int = int }, res.len);
}

fn lexVerbal(self: *Lexer) ?Token {
    var res = self.lexName() orelse return null;
    const name = res.lexeme.name;
    inline for (verbal_list) |pair| {
        if (mem.eql(u8, name, pair.str)) {
            res.lexeme = pair.lexeme;
            break;
        }
    }
    return res;
}

const verbal_list = [_]LexPair{
    .{ .str = "none", .lexeme = .none },
    .{ .str = "defer", .lexeme = .deferr },
    .{ .str = "pub", .lexeme = .pubb },
    .{ .str = "ctx", .lexeme = .ctx },
    .{ .str = "case", .lexeme = .case },
    .{ .str = "switch", .lexeme = .swi },
    .{ .str = "use", .lexeme = .use },
    .{ .str = "type", .lexeme = .typ },
    .{ .str = "false", .lexeme = .fals },
    .{ .str = "for", .lexeme = .forr },
    .{ .str = "unreachable", .lexeme = .unre },
    .{ .str = "break", .lexeme = .brek },
    .{ .str = "true", .lexeme = .tru },
    .{ .str = "undefined", .lexeme = .undef },
    .{ .str = "mut", .lexeme = .mut },
    .{ .str = "_", .lexeme = .wild },
    .{ .str = "else", .lexeme = .els },
    .{ .str = "extern", .lexeme = .ext },
    .{ .str = "fn", .lexeme = .fun },
    .{ .str = "if", .lexeme = .iff },
    .{ .str = "val", .lexeme = .val },
    .{ .str = "var", .lexeme = .varr },
    .{ .str = "return", .lexeme = .ret },
};

fn lexByList(self: *Lexer) ?Token {
    inline for (lex_list) |pair| {
        if (mem.startsWith(u8, self.getRest(), pair.str)) {
            return self.makeToken(pair.lexeme, pair.str.len);
        }
    }
    return null;
}

const lex_list = [_]LexPair{
    .{ .str = "?", .lexeme = .quest },
    .{ .str = "!", .lexeme = .bang },
    .{ .str = ">=", .lexeme = .moreq },
    .{ .str = ">", .lexeme = .mor },
    .{ .str = "|", .lexeme = .pipe },
    .{ .str = "~", .lexeme = .tild },
    .{ .str = "]", .lexeme = .brar },
    .{ .str = "[", .lexeme = .bral },
    .{ .str = "..", .lexeme = .dot2 },
    .{ .str = ".", .lexeme = .dot },
    .{ .str = "%", .lexeme = .rem },
    .{ .str = "<", .lexeme = .les },
    .{ .str = "/", .lexeme = .slash },
    .{ .str = "-", .lexeme = .minus },
    .{ .str = "+", .lexeme = .plus },
    .{ .str = "==", .lexeme = .equ2 },
    .{ .str = "=", .lexeme = .equ },
    .{ .str = ",", .lexeme = .comma },
    .{ .str = "&", .lexeme = .amp },
    .{ .str = "*", .lexeme = .star },
    .{ .str = ":", .lexeme = .colon },
    .{ .str = ";", .lexeme = .semi },
    .{ .str = "(", .lexeme = .parl },
    .{ .str = ")", .lexeme = .parr },
    .{ .str = "{", .lexeme = .curl },
    .{ .str = "}", .lexeme = .curr },
};

fn getRest(self: Lexer) []const u8 {
    return self.source.code[self.cursor..];
}

fn lexName(self: *Lexer) ?Token {
    const res = self.takeWhile(isNameChar);
    if (res.len != 0 and isNameFirstChar(res[0])) {
        return self.makeToken(.{ .name = res }, res.len);
    }
    return null;
}

fn takeWhile(self: Lexer, predicate: fn (u8) bool) []const u8 {
    var i = self.cursor;
    while (i < self.source.code.len and predicate(self.source.code[i])) {
        i += 1;
    }
    return self.source.code[self.cursor..i];
}

fn isNameFirstChar(c: u8) bool {
    return ascii.isAlphabetic(c) or c == '_';
}

fn isNameChar(c: u8) bool {
    return isNameFirstChar(c) or ascii.isDigit(c);
}

fn makeToken(self: *Lexer, lexeme: Lexeme, len: usize) Token {
    var location = Location{
        .name = self.source.name,
        .start = self.poses[self.cursor],
        .end = self.poses[self.cursor + len],
        .lines = self.source.lines,
    };
    self.cursor += len;
    if (len == 0) {
        location.end.symbol += 1;
    }
    return .{ .lexeme = lexeme, .location = location };
}

pub const Token = struct { lexeme: Lexeme, location: Location };

const LexPair = struct { str: []const u8, lexeme: Lexeme };
