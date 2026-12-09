const std = @import("std");
const Writer = std.Io.Writer;

const parseName = Parse.parseName;
const Codegen = @import("../Codegen.zig");
const Item = @import("../Item.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const TypDecl = @import("../TypDecl.zig");

index: Index,
typ: *const Typ,

const Array = @This();

pub fn getLen(self: Array, ctx: *Codegen) Codegen.Error!u64 {
    switch (self.index) {
        .len => |len| return len,
        .enumm => |name| {
            try TypDecl.genNamed(.{ .name = name }, ctx);
            return ctx.typ_decls.get(.{ .name = name }).?.variants.count();
        },
    }
}

pub fn parseTyp(ctx: Parse) Parse.Error!Typ {
    try Parse.expect(.bral, .quiet, ctx);
    const index: Index = try .parse(ctx);
    try Parse.expect(.brar, .loud, ctx);
    const typ = try Parse.maybe(Typ.parse, .{}, ctx) orelse .any;
    const ptr = try ctx.typ_memo.box(typ, ctx.gpa, ctx.arena);
    return .{ .array = .{
        .index = index,
        .typ = ptr,
    } };
}

pub fn eql(a: Array, b: Array) bool {
    return a.index.eql(b.index) and a.typ == b.typ;
}

pub fn hashIn(self: Array, hasher: *std.hash.Wyhash) void {
    hasher.update(std.mem.asBytes(&self));
}

pub fn format(self: Array, writer: *Writer) Writer.Error!void {
    try writer.print("[{f}]{f}", .{ self.index, self.typ });
}

pub const Index = union(enum) {
    enumm: []const u8,
    len: u64,

    pub fn getTyp(self: Index) Typ {
        return switch (self) {
            .len => .{ .prime = .u64 },
            .enumm => |name| .{ .name = .{ .name = name } },
        };
    }

    pub fn eql(self: Index, other: Index) bool {
        return switch (self) {
            .len => |len| other == .len and other.len == len,
            .enumm => |name| other == .enumm and std.mem.eql(u8, other.enumm, name),
        };
    }

    pub fn parse(ctx: Parse) Parse.Error!Index {
        return Parse.either(.{ parseLen, parseEnumm }, ctx);
    }

    fn parseLen(ctx: Parse) Parse.Error!Index {
        const len = try ctx.parseInt();
        return .{ .len = len };
    }

    fn parseEnumm(ctx: Parse) Parse.Error!Index {
        const enumm = try parseName(.quiet, ctx);
        return .{ .enumm = enumm };
    }

    pub fn format(self: Index, writer: *Writer) Writer.Error!void {
        switch (self) {
            .len => |len| try writer.print("{}", .{len}),
            .enumm => |enumm| try writer.print("{s}", .{enumm}),
        }
    }
};
