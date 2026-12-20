const Codegen = @import("../Codegen.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

val: Val,
inner_typ: Typ,

const Ref = @This();

pub fn genGEPIB(self: Ref, index: Val.Typed, ctx: *Codegen) Codegen.Error!u32 {
    const tmp = ctx.counter.next();
    try ctx.buffer.print(
        ctx.gpa,
        "\n  %t{} = getelementptr inbounds {f}, ptr {f}, i32 0, {f}",
        .{ tmp, Typ.LLPrinter{ .typ = self.inner_typ }, self.val, index },
    );
    return tmp;
}

pub fn loadTag(self: Ref, ctx: *Codegen) Codegen.Error!u32 {
    const tag_ptr = try self.genGEPIB(.int(0), ctx);
    const tag_ref: Val.Ref = .{
        .inner_typ = .{ .prime = .i32 },
        .val = .{ .tmp = tag_ptr },
    };
    return tag_ref.load(ctx);
}

pub fn load(self: Ref, ctx: *Codegen) Codegen.Error!u32 {
    const res = ctx.counter.next();
    try ctx.buffer.print(
        ctx.gpa,
        "\n  %t{} = load {f}, ptr {f}",
        .{ res, Typ.LLPrinter{ .typ = self.inner_typ }, self.val },
    );
    return res;
}

pub fn loadTypVal(self: Ref, ctx: *Codegen) Codegen.Error!Val.Typed {
    const tmp = try self.load(ctx);
    return .{
        .typ = self.inner_typ,
        .b = .{ .tmp = tmp },
    };
}

pub fn toPtrTypVal(self: Ref) Error!Val.Typed {
    return .{ .typ = .{ .ptr = .{
        .typ = try self.inner_typ.box(),
        .mutable = false,
    } }, .b = self.val };
}
