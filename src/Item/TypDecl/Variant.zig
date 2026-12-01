const Location = @import("../../Location.zig");
const Parser = @import("../../Parser.zig");

name: []const u8,
location: Location,

pub fn parse(ctx: *Parser) !@This() {
    const location = Location.get(ctx);
    const name = try ctx.parseName(.quiet);
    return .{
        .name = name,
        .location = location,
    };
}

pub const Info = struct {
    used: bool = false,
    location: Location,
};
