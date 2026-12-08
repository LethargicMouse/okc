const std = @import("std");
const Writer = std.Io.Writer;

const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;

typ: *const Typ,
mutable: bool,

const Ptr = @This();

pub fn parseTyp(ctx: *Parser) Parser.Error!Typ {
    try ctx.expect(.amp, .quiet);
    var mutable = false;
    if (try ctx.maybe(Parser.expect, .{ .mut, .quiet })) |_| {
        mutable = true;
    }
    const typ: Typ = try .parse(ctx);
    const ptr = try ctx.typ_memo.box(typ, ctx.gpa, ctx.arena);
    return .{ .ptr = .{
        .typ = ptr,
        .mutable = mutable,
    } };
}

pub fn eql(a: Ptr, b: Ptr) bool {
    return a.typ == b.typ and a.mutable == b.mutable;
}

pub fn hashIn(self: Ptr, hasher: *std.hash.Wyhash) void {
    hasher.update(std.mem.asBytes(&self.typ));
    hasher.update(&.{@intFromBool(self.mutable)});
}

pub fn format(self: Ptr, writer: *Writer) Writer.Error!void {
    if (self.mutable) {
        try writer.print("&mut {f}", .{self.typ});
    } else {
        try writer.print("&{f}", .{self.typ});
    }
}
