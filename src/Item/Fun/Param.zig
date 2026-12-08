const Codegen = @import("../../Codegen.zig");
const Location = @import("../../Location.zig");
const Parser = @import("../../Parser.zig");
const Typ = @import("../../typ.zig").Typ;
const Val = @import("../../val.zig").Val;

name: []const u8,
typ: Typ,
location: Location,

pub fn parse(ctx: *Parser) Parser.Error!@This() {
    const location = Location.get(ctx);
    const name = try ctx.parseName(.loud);
    try ctx.expect(.colon, .loud);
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
