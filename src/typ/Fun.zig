const std = @import("std");
const Writer = std.Io.Writer;

const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;
const Item = @import("../Item.zig");

params: []const Typ,
context: []Item.Fun.Param = &.{},
ret_typ: *const Typ,

const Fun = @This();

pub fn parseTyp(ctx: *Parser) Parser.Error!Typ {
    try ctx.expect(.fun, .quiet);
    try ctx.expect(.parl, .loud);
    const params = try ctx.sep(Typ.parse, .{});
    try ctx.expect(.parr, .loud);
    const ret_typ: Typ = try .parse(ctx);
    const ptr = try ctx.typ_memo.box(ret_typ, ctx.gpa, ctx.arena);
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
