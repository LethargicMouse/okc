const std = @import("std");
const Allocator = std.mem.Allocator;

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const main = @import("../main.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

bare: []const u8,

const Str = @This();

pub fn genDecl(self: Str, ctx: *Codegen) Codegen.Error!Expr.Str.GenInfo {
    const unescaped = try self.unescape(ctx.gpa);
    defer ctx.gpa.free(unescaped.repr);
    const tmp = ctx.counter.next();
    try ctx.writer.interface.print("\n@.s{} = private unnamed_addr constant [{} x i8] c\"{s}\\00\", align 1", .{
        tmp,
        unescaped.len + 1,
        unescaped.repr,
    });
    return .{
        .len = unescaped.len,
        .tmp = tmp,
    };
}

fn unescape(self: Str, gpa: Allocator) Allocator.Error!Unescaped {
    var vec = try std.ArrayList(u8).initCapacity(gpa, self.bare.len);
    var i: usize = 0;
    var len = self.bare.len;
    while (i < self.bare.len) : (i += 1) {
        if (self.bare[i] == '\\') {
            i += 1;
            len -= 1;
            switch (self.bare[i]) {
                'n' => try vec.appendSlice(gpa, "\\0A"),
                'x' => {
                    try vec.append(gpa, '\\');
                    try vec.appendSlice(gpa, self.bare[i + 1 .. i + 3]);
                    i += 2;
                    len -= 2;
                },
                else => {
                    std.log.err("bad escape symbol: `\\{c}`", .{self.bare[i]});
                    // supposed to be checked by `Checker`
                    unreachable;
                },
            }
        } else try vec.append(gpa, self.bare[i]);
    }
    const repr = try vec.toOwnedSlice(gpa);
    return .{ .len = len, .repr = repr };
}

pub fn gen(self: Str, ctx: *Codegen) Codegen.Error!Val.Typed {
    const info = try self.genDecl(ctx);
    const ptr_u8 = try ctx.typ_memo.box(.{ .prime = .u8 }, ctx.gpa, ctx.arena);
    var res = Val.Typed{
        .typ = .{ .slice = .{
            .typ = ptr_u8,
            .sized = true,
            .mutable = false,
        } },
        .bare = .undef,
    };
    try res.genIV(.{
        .typ = .{ .ptr = .{
            .typ = ptr_u8,
            .mutable = false,
        } },
        .bare = .{ .str = info.tmp },
    }, 0, ctx);
    try res.genIV(.{
        .typ = .{ .prime = .u64 },
        .bare = .{ .int = info.len },
    }, 1, ctx);
    return res;
}

pub fn genConst(self: Str, ctx: *Codegen) Codegen.Error!Typ {
    const info = try self.genDecl(ctx);
    try ctx.buffer.print(
        ctx.gpa,
        "%\"[]\" {{ ptr @.s{d}, i64 {d} }}",
        .{ info.tmp, info.len },
    );
    return .{ .slice = .{
        .typ = try ctx.typ_memo.box(.{ .prime = .u8 }, ctx.gpa, ctx.arena),
        .sized = true,
        .mutable = false,
    } };
}

pub fn check(ctx: Check) main.Error!Expr.Info {
    const ptr = try ctx.typ_memo.box(.{ .prime = .u8 }, ctx.gpa, ctx.arena);
    return .{
        .typ = .{ .slice = .{
            .typ = ptr,
            .sized = true,
            .mutable = false,
        } },
        .mutable = false,
    };
}

pub const GenInfo = struct {
    len: usize,
    tmp: u32,
};

pub const Unescaped = struct {
    len: usize,
    repr: []const u8,
};
