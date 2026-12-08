const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");

name: []const u8,
location: Location,

pub fn parse(ctx: *Parser) Parser.Error!Item.Generic {
    const location = Location.get(ctx);
    const name = try ctx.parseName(.loud);
    return .{
        .name = name,
        .location = location,
    };
}
