const std = @import("std");

const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;

name: []const u8,
generics: []const Typ = &.{},

pub fn parseGenericTyp(ctx: *Parser) !Typ {
    const location = Location.get(ctx);
    const name = try ctx.parseName(.quiet);
    try ctx.expect(.les, .quiet);
    const generics = try ctx.sep(Typ.parse, .{});
    try ctx.expect(.mor, .loud);
    return .{ .loc_name = .{
        .bare = .{
            .name = name,
            .generics = generics,
        },
        .location = location,
    } };
}

pub fn updateGenerics(
    self: @This(),
    fun: anytype,
    args: anytype,
    gpa: std.mem.Allocator,
    arena: *std.heap.ArenaAllocator,
) !@This() {
    const generics = try gpa.alloc(Typ, self.generics.len);
    defer gpa.free(generics);
    for (generics, self.generics) |*target, generic| {
        target.* = try @call(.auto, fun, .{generic} ++ args);
    }
    return .{
        .name = self.name,
        .generics = try Typ.memo.save(generics, arena),
    };
}

pub fn eql(a: @This(), b: @This()) bool {
    if (!std.mem.eql(u8, a.name, b.name)) {
        return false;
    }
    for (a.generics, b.generics) |atyp, btyp| {
        if (!atyp.eql(btyp)) {
            return false;
        }
    }
    return true;
}

pub fn hashIn(self: @This(), hasher: *std.hash.Wyhash) void {
    hasher.update(self.name);
    // `self.name` determines number of `self.generics`
    for (self.generics) |gen| {
        gen.hashIn(hasher);
    }
}

pub fn format(self: @This(), writer: *std.Io.Writer) !void {
    try writer.writeAll(self.name);
    if (self.generics.len != 0) {
        try writer.print("<{f}", .{self.generics[0]});
        for (self.generics[1..]) |generic| {
            try writer.print(", {f}", .{generic});
        }
        try writer.writeByte('>');
    }
}

const Name = @This();

pub const Located = struct {
    bare: Name,
    location: Location,
};
