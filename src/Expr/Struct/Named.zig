const Check = @import("../../Check.zig");
const Expr = @import("../../Expr.zig");
const Location = @import("../../Location.zig");
const main = @import("../../main.zig");
const Parser = @import("../../Parser.zig");

bare: Expr.Struct,
name: []const u8,

const Named = @This();

pub fn parseExpr(ctx: *Parser) Parser.Error!Expr {
    const location = Location.get(ctx);
    const name = try ctx.parseName(.quiet);
    const fields = try Expr.Struct.parseBody(ctx);
    return .{
        .location = location,
        .kind = .{ .named_struc = .{
            .name = name,
            .bare = .{ .fields = fields },
        } },
    };
}

pub fn check(self: *Named, location: Location, ctx: Check) main.Error!Expr.Info {
    return self.bare.typed(.{ .name = self.name }).check(location, ctx);
}
