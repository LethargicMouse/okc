const std = @import("std");
const mem = std.mem;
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
    return a.mod_id == b.mod_id and a.item == b.item and a.generics.len == b.generics.len and
        (a.generics.len == 0 or a.generics.ptr == b.generics.ptr);
}

pub fn hashIn(self: Id, hasher: *Wyhash) void {
    hasher.update(mem.asBytes(&self.mod_id));
    hasher.update(mem.asBytes(&self.item));
    if (self.generics.len != 0) hasher.update(mem.asBytes(&self.generics));
}

pub fn format(self: Id, writer: *Writer) Writer.Error!void {
    try ok.mods.items[self.mod_id].displayPath().format(writer);
    if (!mem.eql(u8, self.item.name.b, "Self")) {
        try writer.print(".{s}", .{self.item.name.b});
    }
    if (self.generics.len != 0) {
        try writer.print("<{f}", .{self.generics[0]});
        for (self.generics[1..]) |generic| {
            try writer.print(", {f}", .{generic});
        }
        try writer.writeByte('>');
    }
}
