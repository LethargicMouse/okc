const std = @import("std");

const Codegen = @import("../Codegen.zig");
const ok = @import("../ok.zig");
const Typ = @import("../typ.zig").Typ;
const TypDecl = @import("../TypDecl.zig");
const Val = @import("../val.zig").Val;

const Typed = @This();
b: Val,
typ: Typ,

pub fn maybe(mval: ?Val, typ: Typ, ctx: *Codegen) Codegen.Error!Typed {
    var res = Val.Typed{ .typ = .{ .maybe = .{ .typ = try typ.box() } }, .b = .undef };
    try res.genIV(.{
        .typ = .{ .prime = .bool },
        .b = .{ .int = if (mval == null) 0 else 1 },
    }, 0, ctx);
    if (mval) |val| {
        try res.genIV(.{ .typ = typ, .b = val }, 1, ctx);
    }
    return res;
}

pub fn toStack(self: Typed, ctx: *Codegen) Codegen.Error!Val.Ref {
    if (self.typ == .name) {
        try TypDecl.genNamed(self.typ.name, ctx);
    }
    const tmp = ctx.counter.next();
    try ctx.extra_buffer.print(
        ok.gpa,
        "\n  %t{} = alloca {f}",
        .{ tmp, Typ.LLPrinter{ .typ = self.typ } },
    );
    try self.store(.{ .tmp = tmp }, ctx);
    return .{
        .val = .{ .tmp = tmp },
        .inner_typ = self.typ,
    };
}

pub fn store(self: Typed, val: Val, ctx: *Codegen) Codegen.Error!void {
    try ctx.buffer.print(ok.gpa, "\n  store {f}, ptr {f}", .{ self, val });
}

pub fn genIV(self: *Typed, val: Typed, index: u64, ctx: *Codegen) Codegen.Error!void {
    const tmp = ctx.counter.next();
    try ctx.buffer.print(
        ok.gpa,
        "\n  %t{} = insertvalue {f}, {f}, {d}",
        .{ tmp, self, val, index },
    );
    self.b = .{ .tmp = tmp };
}

pub fn format(
    self: Typed,
    writer: *std.Io.Writer,
) std.Io.Writer.Error!void {
    try writer.print("{f} {f}", .{ Typ.LLPrinter{ .typ = self.typ }, self.b });
}

pub fn int(n: u64) Val.Typed {
    return .{
        .typ = .{ .prime = .i32 },
        .b = .{ .int = n },
    };
}
