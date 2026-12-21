const std = @import("std");
const Writer = std.Io.Writer;

const Typ = @import("../typ.zig").Typ;

const Lazy = @This();
typ: *Typ,

pub fn from(typ: *Typ) Lazy {
    const res = Lazy{ .typ = typ };
    std.log.debug("=> {f}", .{res});
    return res;
}

pub fn shorten(self: Lazy) Lazy {
    if (self.typ.* == .lazy) {
        self.typ.lazy = self.typ.lazy.shorten();
        std.log.debug("=> {f}", .{self});
        return self.typ.lazy;
    } else {
        return self;
    }
}

const debug = true;

pub fn set(self: Lazy, typ: Typ) void {
    self.typ.* = typ;
    std.log.debug("=> {f}", .{Typ{ .lazy = self }});
}

pub fn format(self: Lazy, writer: *Writer) Writer.Error!void {
    if (debug) {
        try writer.print("@{x}<{f}>", .{ @intFromPtr(self.typ) & 0xffff, self.typ.* });
    } else {
        try self.typ.format(writer);
    }
}
