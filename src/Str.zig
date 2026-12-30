const std = @import("std");
const ArrayList = std.ArrayList;
const Writer = std.Io.Writer;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

const Str = @This();
b: []const u8,

pub const GenInfo = struct {
    len: usize,
    tmp: u32,
};

pub const Unescaped = struct {
    len: usize,
    repr: []const u8,
};

const Escaped = struct {
    b: []const u8,

    pub fn format(self: Escaped, writer: *Writer) Writer.Error!void {
        for (self.b) |c| try writer.print("\\{x:0>2}", .{c});
    }
};

pub fn genDecl(self: Str, ctx: *Codegen) Codegen.Error!GenInfo {
    const tmp = ctx.counter.next();
    try ctx.writer.interface.print(
        "\n@.s{} = private unnamed_addr constant [{} x i8] c\"{f}\\00\", align 1",
        .{ tmp, self.b.len + 1, Escaped{ .b = self.b } },
    );
    return .{ .len = self.b.len, .tmp = tmp };
}

pub fn gen(self: Str, ctx: *Codegen) Codegen.Error!Val.Typed {
    const info = try self.genDecl(ctx);
    const ptr_u8 = try Typ.box(.{ .prime = .u8 });
    var res = Val.Typed{
        .typ = .{ .slice = .{
            .typ = ptr_u8,
            .sized = true,
            .mutable = false,
        } },
        .b = .undef,
    };
    try res.genIV(.{
        .typ = .{ .ptr = .{
            .typ = ptr_u8,
            .mutable = false,
        } },
        .b = .{ .str = info.tmp },
    }, 0, ctx);
    try res.genIV(.{
        .typ = .{ .prime = .u64 },
        .b = .{ .int = info.len },
    }, 1, ctx);
    return res;
}

pub fn genConst(self: Str, ctx: *Codegen) Codegen.Error!Typ {
    const info = try self.genDecl(ctx);
    try ctx.buffer.print(
        ok.gpa,
        "%\"[]\" {{ ptr @.s{d}, i64 {d} }}",
        .{ info.tmp, info.len },
    );
    return .{ .slice = .{
        .typ = try ok.typ_memo.box(.{ .prime = .u8 }),
        .sized = true,
        .mutable = false,
    } };
}

pub fn check(self: *Str, loc: Location, ctx: Check) Error!Expr.Info {
    const ptr = try ok.typ_memo.box(.{ .prime = .u8 });
    const info = Expr.Info{ .typ = .{ .slice = .{
        .typ = ptr,
        .sized = true,
        .mutable = false,
    } }, .mutable = false };

    var unescaped = ArrayList(u8).empty;
    defer unescaped.deinit(ok.gpa);
    while (self.b.len != 0) {
        const c = unescapeChar(&self.b) orelse {
            ctx.s.failer.fail(loc, "bad character: `{s}`", .{self.b[0..@min(self.b.len, 2)]});
            return info;
        };
        try unescaped.append(ok.gpa, c);
    }
    self.b = try ok.arena.allocator().dupe(u8, unescaped.items);
    return info;
}

pub fn unescapeChar(s: *[]const u8) ?u8 {
    if (s.len == 0) return null;
    if (s.*[0] != '\\') {
        defer s.* = s.*[1..];
        return s.*[0];
    }
    if (s.len == 1) return null;
    if (makeControlChar(s.*[1])) |c| {
        s.* = s.*[2..];
        return c;
    }
    return null;
}

fn makeControlChar(c: u8) ?u8 {
    return switch (c) {
        'n' => '\n',
        'e' => '\x1b',
        else => null,
    };
}
