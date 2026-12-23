const std = @import("std");
const meta = std.meta;
const autoHashStrat = std.hash.autoHashStrat;
const Wyhash = std.hash.Wyhash;
const Writer = std.Io.Writer;

const Item = @import("../Item.zig");
const Name = @import("../Name.zig");
const ok = @import("../ok.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;

const Id = @This();
mod_id: u32,
item: *Item,
generics: []const Typ,

pub const Named = struct {
    name: Name,
    generics: []const Typ,

    pub fn format(self: Named, writer: *Writer) Writer.Error!void {
        try writer.writeAll(self.name.b);
        if (self.generics.len != 0) {
            try writer.print("<{f}", .{self.generics[0]});
            for (self.generics[1..]) |generic| {
                try writer.print(", {f}", .{generic});
            }
            try writer.writeByte('>');
        }
    }
};

pub fn parseGenericTyp(ctx: Parse) Parse.Error!Typ {
    const name = try Name.parse(.quiet, ctx);
    try Parse.expect(.les, .quiet, ctx);
    const generics = try Parse.sepCollect(Typ.parse, .{}, ctx);
    try Parse.expect(.mor, .loud, ctx);
    return .{ .named = .{ .name = name, .generics = generics } };
}

pub fn eql(a: Id, b: Id) bool {
    return meta.eql(a, b);
}

pub fn hashIn(self: Id, hasher: *Wyhash) void {
    autoHashStrat(hasher, self, .Shallow);
}

pub fn format(self: Id, writer: *Writer) Writer.Error!void {
    try writer.print("{s}.{s}", .{ ok.mods.items[self.mod_id].name, self.item.name.b });
    if (self.generics.len != 0) {
        try writer.print("<{f}", .{self.generics[0]});
        for (self.generics[1..]) |generic| {
            try writer.print(", {f}", .{generic});
        }
        try writer.writeByte('>');
    }
}
