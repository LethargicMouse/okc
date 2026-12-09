const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;

const parseName = Parse.parseName;
typ: Typ,

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    try Parse.expect(.typ, .quiet, ctx);
    const location = Location.get(ctx);
    const name = try parseName(.loud, ctx);
    try Parse.expect(.equ, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .name = name,
        .public = public,
        .location = location,
        .kind = .{ .typ_alias = .{
            .typ = typ,
        } },
    };
}
