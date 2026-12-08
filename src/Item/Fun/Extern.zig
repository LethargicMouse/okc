const Codegen = @import("../../Codegen.zig");
const Parser = @import("../../Parser.zig");
const Typ = @import("../../typ.zig").Typ;
const Item = @import("../../Item.zig");

header: Item.Fun.Header,

pub fn parseItem(ctx: *Parser) Parser.Error!Item {
    var public = false;
    if (try ctx.maybe(Parser.expect, .{ .pubb, .quiet }) != null) public = true;
    try ctx.expect(.ext, .quiet);
    const header: Item.Fun.Header = try .parse(ctx, .loud);
    try ctx.expect(.semi, .loud);
    return .{
        .name = ctx.tmp_name,
        .public = public,
        .location = ctx.tmp_location,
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
