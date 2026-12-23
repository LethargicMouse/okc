const std = @import("std");
const Writer = std.Io.Writer;

const Array = @import("Array.zig");
const Codegen = @import("Codegen.zig");
const Typ = @import("typ.zig").Typ;

pub const Val = union(enum) {
    ext: []const u8,
    global: Typ.Id,
    int: u64,
    nullptr,
    str: usize,
    tmp: u32,
    undef,

    pub const Ref = @import("val/Ref.zig");
    pub const Typed = @import("val/Typed.zig");

    pub fn castArrayToSlice(val: Val, typ: Array.Typ, ctx: *Codegen) Codegen.Error!Val.Typed {
        std.log.debug("cast array ptr {f} to slice", .{typ});
        var res = Val.Typed{
            .typ = .{ .slice = .{
                .typ = typ.typ,
                .sized = true,
                .mutable = false,
            } },
            .b = .undef,
        };
        const len = try typ.getLen(ctx);
        const ptr_typ = Typ{ .slice = .{ .typ = typ.typ, .mutable = false, .sized = false } };
        if (len == 0) {
            try res.genIV(.{ .typ = ptr_typ, .b = .nullptr }, 0, ctx);
        } else {
            try res.genIV(.{ .typ = ptr_typ, .b = val }, 0, ctx);
        }
        try res.genIV(.{ .typ = .{ .prime = .u64 }, .b = .{ .int = len } }, 1, ctx);
        return res;
    }

    pub fn format(val: Val, writer: *Writer) Writer.Error!void {
        switch (val) {
            .ext => |ext| try writer.print("@{s}", .{ext}),
            .int => |int| try writer.print("{d}", .{int}),
            .str => |str| try writer.print("@.s{}", .{str}),
            .tmp => |tmp| try writer.print("%t{}", .{tmp}),
            .global => |name| try writer.print("@\"{f}\"", .{name}),
            .undef => try writer.writeAll("poison"),
            .nullptr => try writer.writeAll("null"),
        }
    }
};
