const std = @import("std");
const Writer = std.Io.Writer;

const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;

typ: *const Typ,
sized: bool,
mutable: bool,

pub fn parseTyp(ctx: *Parser) Parser.Error!Typ {
    try ctx.expect(.bral, .quiet);
    var sized = false;
    try ctx.maybe(Parser.expect, .{ .star, .quiet }) orelse {
        sized = true;
    };
    try ctx.expect(.brar, .loud);
    var mutable = true;
    try ctx.maybe(Parser.expect, .{ .mut, .quiet }) orelse {
        mutable = false;
    };
    const typ: Typ = try .parse(ctx);
    const ptr = try ctx.typ_memo.box(typ, ctx.gpa, ctx.arena);
    return .{ .slice = .{
        .typ = ptr,
        .sized = sized,
        .mutable = mutable,
    } };
}

pub fn eql(a: @This(), b: @This()) bool {
    return a.typ == b.typ and a.mutable == b.mutable and a.sized == b.sized;
}

pub fn hashIn(self: @This(), hasher: *std.hash.Wyhash) void {
    hasher.update(std.mem.asBytes(&self.typ));
    hasher.update(&.{ @intFromBool(self.mutable), @intFromBool(self.sized) });
}

pub fn format(self: @This(), writer: *Writer) Writer.Error!void {
    try writer.writeByte('[');
    if (!self.sized) {
        try writer.writeByte('*');
    }
    try writer.writeByte(']');
    if (self.mutable) {
        try writer.writeAll("mut ");
    }
    try self.typ.format(writer);
}
