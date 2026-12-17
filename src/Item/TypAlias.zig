const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Name = @import("../Name.zig");
const Parse = @import("../Parse.zig");
const parseName = Parse.parseName;
const Typ = @import("../typ.zig").Typ;

typ: Typ,

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    try Parse.expect(.typ, .quiet, ctx);
    const name = try Name.parse(.loud, ctx);
    try Parse.expect(.equ, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{ .name = name, .public = public, .kind = .{ .typ_alias = .{ .typ = typ } } };
}
