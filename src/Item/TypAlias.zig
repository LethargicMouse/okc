const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;

typ: Typ,

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try ctx.maybe(Parse.expect, .{ .pubb, .quiet }) != null) public = true;
    try ctx.expect(.typ, .quiet);
    const location = Location.get(ctx);
    const name = try ctx.parseName(.loud);
    try ctx.expect(.equ, .loud);
    const typ: Typ = try .parse(ctx);
    try ctx.expect(.semi, .loud);
    return .{
        .name = name,
        .public = public,
        .location = location,
        .kind = .{ .typ_alias = .{
            .typ = typ,
        } },
    };
}
