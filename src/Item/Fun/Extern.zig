const Codegen = @import("../../Codegen.zig");
const Parse = @import("../../Parse.zig");
const Typ = @import("../../typ.zig").Typ;
const Item = @import("../../Item.zig");

header: Item.Fun.Header,

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    try Parse.expect(.ext, .quiet, ctx);
    const header = try Item.Fun.Header.parse(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .name = ctx.s.tmp_name,
        .public = public,
        .location = ctx.s.tmp_location,
        .kind = .{ .ext_fun = .{ .header = header } },
    };
}

pub fn gen(self: @This(), name: []const u8, ctx: *Codegen) Codegen.Error!void {
    try ctx.writer.interface.print("\ndeclare {f} @{s}(", .{
        Typ.LLPrinter{ .typ = self.header.ret_typ },
        name,
    });
    if (self.header.params.len != 0) {
        try ctx.writer.interface.print("{f}", .{Typ.LLPrinter{ .typ = self.header.params[0].typ }});
        for (self.header.params[1..]) |param| {
            try ctx.writer.interface.print(", {f}", .{Typ.LLPrinter{ .typ = param.typ }});
        }
    }
    try ctx.writer.interface.print(")", .{});
}
