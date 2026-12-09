const Location = @import("../Location.zig");
const Parse = @import("../Parse.zig");

const parseName = Parse.parseName;
name: []const u8,
location: Location,

pub const Info = struct {
    used: bool = false,
    location: Location,
};

const Variant = @This();

pub fn parse(ctx: Parse) Parse.Error!Variant {
    const location = Location.get(ctx);
    const name = try parseName(.quiet, ctx);
    return .{
        .name = name,
        .location = location,
    };
}
