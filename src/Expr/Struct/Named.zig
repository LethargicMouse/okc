const Check = @import("../../Check.zig");
const Expr = @import("../../Expr.zig");
const Location = @import("../../Location.zig");
const ok = @import("../../ok.zig");
const Error = ok.Error;
const Parse = @import("../../Parse.zig");
const parseName = Parse.parseName;
const TypDecl = @import("../../TypDecl.zig");

bare: Expr.Struct,
name: []const u8,

const Named = @This();

pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
    const location = Location.get(ctx);
    const name = try parseName(.quiet, ctx);
    const fields = try Expr.Struct.parseBody(ctx);
    return .{
        .location = location,
        .kind = .{ .named_struc = .{
            .name = name,
            .bare = .{ .fields = fields },
        } },
    };
}

pub fn check(self: *Named, location: Location, ctx: Check) Error!Expr.Info {
    return self.bare.typed(try TypDecl.checkTyped(.{
        .location = location,
        .bare = .{ .name = self.name, .generics = &.{} },
    }, false, ctx)).check(location, ctx);
}
