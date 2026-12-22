const std = @import("std");
const Writer = std.Io.Writer;

const ok = @import("../ok.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const util = @import("../util.zig");

typ: *const Typ,
sized: bool,
mutable: bool,

pub fn parseTyp(ctx: Parse) Parse.Error!Typ {
    try Parse.expect(.bral, .quiet, ctx);
    var sized = false;
    try Parse.maybe(Parse.expect, .{ .star, .quiet }, ctx) orelse {
        sized = true;
    };
    try Parse.expect(.brar, .loud, ctx);
    var mutable = true;
    try Parse.maybe(Parse.expect, .{ .mut, .quiet }, ctx) orelse {
        mutable = false;
    };
    const typ: Typ = try .parse(ctx);
    const ptr = try util.box(typ, ok.arena.allocator());
    return .{ .slice = .{ .typ = ptr, .sized = sized, .mutable = mutable } };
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
