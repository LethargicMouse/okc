const std = @import("std");
const Writer = std.Io.Writer;

const ok = @import("../ok.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const util = @import("../util.zig");

typ: *const Typ,
mutable: bool,

const Ptr = @This();

pub fn parseTyp(ctx: Parse) Parse.Error!Typ {
    try Parse.expect(.amp, .quiet, ctx);
    var mutable = false;
    if (try Parse.maybe(Parse.expect, .{ .mut, .quiet }, ctx)) |_| {
        mutable = true;
    }
    const typ: Typ = try .parse(ctx);
    const ptr = try util.box(typ, ok.arena.allocator());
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
