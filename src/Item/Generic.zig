const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Parse = @import("../Parse.zig");

name: []const u8,
location: Location,

pub fn parse(ctx: Parse) Parse.Error!Item.Generic {
    const location = Location.get(ctx);
    const name = try ctx.parseName(.loud);
    return .{
        .name = name,
        .location = location,
    };
}
