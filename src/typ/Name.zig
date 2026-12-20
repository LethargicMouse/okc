const std = @import("std");
const Writer = std.Io.Writer;

const Location = @import("../Location.zig");
const ok = @import("../ok.zig");
const Parse = @import("../Parse.zig");
const parseName = Parse.parseName;
const Typ = @import("../typ.zig").Typ;

name: []const u8,
generics: []const Typ = &.{},

pub const Located = struct {
    bare: Name,
    location: Location,
};

const Name = @This();

pub fn parseGenericTyp(ctx: Parse) Parse.Error!Typ {
    const location = Location.get(ctx);
    const name = try parseName(.quiet, ctx);
    try Parse.expect(.les, .quiet, ctx);
    const generics = try Parse.sepCollect(Typ.parse, .{}, ctx);
    try Parse.expect(.mor, .loud, ctx);
    return .{ .loc_name = .{
        .bare = .{
            .name = name,
            .generics = generics,
        },
        .location = location,
    } };
}

pub fn updateGenerics(self: Name, fun: anytype, args: anytype) Typ.UpdateError(fun)!Name {
    const generics = try ok.gpa.alloc(Typ, self.generics.len);
    defer ok.gpa.free(generics);
    for (generics, self.generics) |*target, generic| {
        target.* = try @call(.auto, fun, .{generic} ++ args);
    }
    return .{ .name = self.name, .generics = try ok.typ_memo.save(generics) };
}

pub fn eql(a: Name, b: Name) bool {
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

pub fn hashIn(self: Name, hasher: *std.hash.Wyhash) void {
    hasher.update(self.name);
    // `self.name` determines number of `self.generics`
    for (self.generics) |gen| {
        gen.hashIn(hasher);
    }
}

pub fn format(self: Name, writer: *Writer) Writer.Error!void {
    try writer.writeAll(self.name);
    if (self.generics.len != 0) {
        try writer.print("<{f}", .{self.generics[0]});
        for (self.generics[1..]) |generic| {
            try writer.print(", {f}", .{generic});
        }
        try writer.writeByte('>');
    }
}
