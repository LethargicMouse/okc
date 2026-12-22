const std = @import("std");
const log = std.log;
const Writer = std.Io.Writer;

const Typ = @import("../typ.zig").Typ;

typ: Typ,

const LLPrinter = @This();

const debug = true;

pub fn format(self: LLPrinter, writer: *Writer) Writer.Error!void {
    if (debug) log.debug("llprint {f}", .{self.typ});
    switch (self.typ) {
        .generic => |generic| try writer.writeAll(generic),
        .prime => |prime| {
            const sprime = switch (prime) {
                .u8 => "i8",
                .i32, .u32 => "i32",
                .i64, .u64 => "i64",
                .bool => "i1",
                .void => "void",
            };
            try writer.writeAll(sprime);
        },
        .array => |array| {
            try writer.print("[{} x {f}]", .{
                array.index.len,
                @This(){ .typ = array.typ.* },
            });
        },
        .slice => |slice| if (slice.sized) {
            try writer.writeAll("%\"[]\"");
        } else {
            try writer.writeAll("ptr");
        },
        .ptr, .fun => try writer.writeAll("ptr"),
        .name => |name| try writer.print("%\"{f}\"", .{name}),
        .loc_name => |located| try writer.print("%\"{f}\"", .{located.bare}),
        .never => try writer.writeAll("void"),
        .maybe => |maybe| try writer.print("{{ i1, {f} }}", .{LLPrinter{ .typ = maybe.typ.* }}),
        .lazy, .any, .int, .err, .typ => unreachable,
    }
}
