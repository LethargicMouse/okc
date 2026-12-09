const std = @import("std");
const Writer = std.Io.Writer;

const Typ = @import("typ.zig").Typ;
const Codegen = @import("Codegen.zig");

pub const Val = union(enum) {
    global: Typ.Name,
    int: u64,
    nullptr,
    str: usize,
    tmp: u32,
    undef,

    pub const Ref = @import("val/Ref.zig");
    pub const Typed = @import("val/Typed.zig");

    pub fn castArrayToSlice(val: Val, typ: Typ.Array, ctx: *Codegen) Codegen.Error!Val.Typed {
        std.log.debug("cast array ptr {f} to slice", .{typ});
        var res = Val.Typed{
            .typ = .{ .slice = .{
                .typ = typ.typ,
                .sized = true,
                .mutable = false,
            } },
            .bare = .undef,
        };
        const len = try typ.getLen(ctx);
        const ptr_typ = Typ{ .slice = .{ .typ = typ.typ, .mutable = false, .sized = false } };
        if (len == 0) {
            try res.genIV(.{ .typ = ptr_typ, .bare = .nullptr }, 0, ctx);
        } else {
            try res.genIV(.{ .typ = ptr_typ, .bare = val }, 0, ctx);
        }
        try res.genIV(.{ .typ = .{ .prime = .u64 }, .bare = .{ .int = len } }, 1, ctx);
        return res;
    }

    pub fn format(val: Val, writer: *Writer) Writer.Error!void {
        switch (val) {
            .int => |int| try writer.print("{d}", .{int}),
            .str => |str| try writer.print("@.s{}", .{str}),
            .tmp => |tmp| try writer.print("%t{}", .{tmp}),
            .global => |name| try writer.print("@\"{f}\"", .{name}),
            .undef => try writer.writeAll("poison"),
            .nullptr => try writer.writeAll("null"),
        }
    }
};
