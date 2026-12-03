const std = @import("std");

const Codegen = @import("../Codegen.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

val: Val,
inner_typ: Typ,

pub fn genGEPIB(self: @This(), index: Val.Typed, ctx: *Codegen) !u32 {
    const tmp = ctx.counter.next();
    try ctx.buffer.print(
        ctx.gpa,
        "\n  %t{} = getelementptr inbounds {f}, ptr {f}, i32 0, {f}",
        .{ tmp, Typ.LLPrinter{ .typ = self.inner_typ }, self.val, index },
    );
    return tmp;
}

pub fn loadTag(self: @This(), ctx: *Codegen) !u32 {
    const tag_ptr = try self.genGEPIB(.int(0), ctx);
    const tag_ref: Val.Ref = .{
        .inner_typ = .{ .prime = .i32 },
        .val = .{ .tmp = tag_ptr },
    };
    return tag_ref.load(ctx);
}

pub fn load(self: @This(), ctx: *Codegen) !u32 {
    const res = ctx.counter.next();
    try ctx.buffer.print(
        ctx.gpa,
        "\n  %t{} = load {f}, ptr {f}",
        .{ res, Typ.LLPrinter{ .typ = self.inner_typ }, self.val },
    );
    return res;
}

pub fn loadTypVal(self: @This(), ctx: *Codegen) !Val.Typed {
    const tmp = try self.load(ctx);
    return .{
        .typ = self.inner_typ,
        .bare = .{ .tmp = tmp },
    };
}

pub fn toPtrTypVal(self: @This(), arena: *std.heap.ArenaAllocator) !Val.Typed {
    return .{
        .typ = .{ .ptr = .{
            .typ = try Typ.memo.box(self.inner_typ, arena),
            .mutable = false,
        } },
        .bare = self.val,
    };
}
