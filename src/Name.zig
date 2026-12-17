const Location = @import("Location.zig");
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;

const Name = @This();
b: []const u8,
loc: Location,

pub fn parse(mod: Parse.Mode, ctx: Parse) Parse.Error!Name {
    return .{
        .loc = .get(ctx),
        .b = try parseName(mod, ctx),
    };
}
