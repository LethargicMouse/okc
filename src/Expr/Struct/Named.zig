const Check = @import("../../Check.zig");
const Codegen = @import("../../Codegen.zig");
const Expr = @import("../../Expr.zig");
const Failer = @import("../../Failer.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const Module = @import("../../Module.zig");
const Parser = @import("../../Parser.zig");
const Stmt = @import("../../Stmt.zig");
const Typ = @import("../../typ.zig").Typ;
const Val = @import("../../val.zig").Val;

bare: Expr.Struct,
name: []const u8,

pub fn parseExpr(ctx: *Parser) !Expr {
    const location = ctx.getLocation();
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

pub fn check(self: *@This(), location: Location, ctx: Check.Fun) !Expr.Info {
    return self.bare.typed(.{ .name = self.name }).check(location, ctx);
}
