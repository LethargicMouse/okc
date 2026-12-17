const Codegen = @import("../../Codegen.zig");
const Location = @import("../../Location.zig");
const Name = @import("../../Name.zig");
const Parse = @import("../../Parse.zig");
const parseName = Parse.parseName;
const Typ = @import("../../typ.zig").Typ;
const Val = @import("../../val.zig").Val;

const Param = @This();
name: Name,
typ: Typ,

pub fn parse(ctx: Parse) Parse.Error!Param {
    const name = try Name.parse(.quiet, ctx);
    try Parse.expect(.colon, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    return .{
        .name = name,
        .typ = typ,
    };
}

pub fn gen(typ: Typ, ctx: *Codegen) Codegen.Error!Val.Typed {
    const tmp = ctx.counter.next();
    try ctx.extra_buffer.print(
        ctx.gpa,
        "{f} %t{}",
        .{ Typ.LLPrinter{ .typ = typ }, tmp },
    );
    return .{ .typ = typ, .b = .{ .tmp = tmp } };
}
