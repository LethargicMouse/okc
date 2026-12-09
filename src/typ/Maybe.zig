const std = @import("std");
const Writer = std.Io.Writer;

const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;

typ: *const Typ,

const Maybe = @This();

pub fn parseTyp(ctx: Parse) Parse.Error!Typ {
    try Parse.expect(.quest, .quiet, ctx);
    const typ = try Typ.parse(ctx);
    return .{ .maybe = .{ .typ = try ctx.typ_memo.box(typ, ctx.gpa, ctx.arena) } };
}

pub fn eql(self: Maybe, other: Maybe) bool {
    return self.typ == other.typ;
}

pub fn hashIn(self: Maybe, hash: *std.hash.Wyhash) void {
    hash.update(std.mem.asBytes(&self.typ));
}

pub fn format(self: Maybe, writer: *Writer) Writer.Error!void {
    try writer.print("?{f}", .{self.typ});
}
