const std = @import("std");
const Writer = std.Io.Writer;

const Item = @import("../Item.zig");
const ok = @import("../ok.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const util = @import("../util.zig");

params: []const Typ,
context: []Item.Fun.Param = &.{},
ret_typ: *const Typ,

const Fun = @This();

pub fn parseTyp(ctx: Parse) Parse.Error!Typ {
    try Parse.expect(.fun, .quiet, ctx);
    try Parse.expect(.parl, .loud, ctx);
    const params = try Parse.sepCollect(Typ.parse, .{}, ctx);
    try Parse.expect(.parr, .loud, ctx);
    const ret_typ: Typ = try .parse(ctx);
    const ptr = try util.box(ret_typ, ok.arena.allocator());
    return .{ .fun = .{
        .params = params,
        .ret_typ = ptr,
    } };
}

pub fn eql(a: Fun, b: Fun) bool {
    if (a.ret_typ != b.ret_typ) {
        return false;
    }
    for (a.params, b.params) |ap, bp| {
        if (!ap.eql(bp)) {
            return false;
        }
    }
    return true;
}

pub fn hashIn(self: Fun, hasher: *std.hash.Wyhash) void {
    for (self.params) |param| {
        param.hashIn(hasher);
    }
    self.ret_typ.hashIn(hasher);
}

pub fn format(self: Fun, writer: *Writer) Writer.Error!void {
    try writer.writeAll("fn(");
    if (self.params.len != 0) {
        try self.params[0].format(writer);
        for (self.params[1..]) |param| {
            try writer.print(", {f}", .{param});
        }
    }
    try writer.print(") {f}", .{self.ret_typ});
}
