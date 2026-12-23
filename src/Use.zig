const Item = @import("Item.zig");
const Name = @import("Name.zig");
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;

path: []const []const u8,
mod_id: u32 = undefined,

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    try Parse.expect(.use, .quiet, ctx);
    const path = try Parse.many(parsePath, .{}, ctx);
    const name = try Name.parse(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .name = name,
        .public = public,
        .used = public,
        .kind = .{ .use = .{ .path = path } },
    };
}

fn parsePath(ctx: Parse) ![]const u8 {
    const name = try parseName(.quiet, ctx);
    try Parse.expect(.dot, .quiet, ctx);
    return name;
}
