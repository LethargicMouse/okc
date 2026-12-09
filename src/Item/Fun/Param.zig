const Codegen = @import("../../Codegen.zig");
const Location = @import("../../Location.zig");
const Parse = @import("../../Parse.zig");
const Typ = @import("../../typ.zig").Typ;
const Val = @import("../../val.zig").Val;

const parseName = Parse.parseName;
name: []const u8,
typ: Typ,
location: Location,

pub fn parse(ctx: Parse) Parse.Error!@This() {
    const location = Location.get(ctx);
    const name = try parseName(.loud, ctx);
    try Parse.expect(.colon, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    return .{
        .name = name,
        .typ = typ,
        .location = location,
    };
}

pub fn gen(typ: Typ, ctx: *Codegen) Codegen.Error!Val.Typed {
    const tmp = ctx.counter.next();
    try ctx.extra_buffer.print(
        ctx.gpa,
        "{f} %t{}",
        .{ Typ.LLPrinter{ .typ = typ }, tmp },
    );
    return .{ .typ = typ, .bare = .{ .tmp = tmp } };
}
