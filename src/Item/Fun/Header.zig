const std = @import("std");

const Item = @import("../../Item.zig");
const Typ = @import("../../typ.zig").Typ;
const Parser = @import("../../Parser.zig");

generics: []const Item.Generic,
params: []Item.Fun.Param,
context: []Item.Fun.Param,
ret_typ: Typ,

pub fn parse(ctx: *Parser, mode: Parser.Mode) !Item.Fun.Header {
    try ctx.expect(.fun, mode);
    ctx.tmp_location = ctx.getLocation();
    ctx.tmp_name = try ctx.parseName(.loud);
    const generics = try ctx.maybe(Item.parseGenerics, .{}) orelse &.{};
    try ctx.expect(.parl, .loud);
    const params = try ctx.sep(Item.Fun.Param.parse, .{});
    try ctx.expect(.parr, .loud);
    const context = try ctx.maybe(parseContext, .{}) orelse @constCast(&.{});
    const ret_typ: Typ = try .parse(ctx);
    return .{
        .generics = generics,
        .params = params,
        .context = context,
        .ret_typ = ret_typ,
    };
}

pub fn parseContext(ctx: *Parser) ![]Item.Fun.Param {
    try ctx.expect(.ctx, .quiet);
    try ctx.expect(.curl, .loud);
    const params = try ctx.sep(Item.Fun.Param.parse, .{});
    const prev = ctx.tokens[ctx.cursor - 1].lexeme;
    const endmode: Parser.Mode = if (prev == .comma or prev == .curl) .quiet else .loud;
    try ctx.expect(.curr, endmode);
    return params;
}

pub fn makeInfo(self: *@This(), ctx: Item.Check) !Info {
    // for typ `vars` functionality
    var stmt_ctx = ctx.stmtCheckCtx(self.*);
    defer stmt_ctx.deinit();
    try Item.regGenerics(self.generics, null, &stmt_ctx);
    for (self.params) |*param| {
        param.typ = try param.typ.check(ctx.typCheckCtx());
    }
    for (self.context) |*param| {
        param.typ = try param.typ.check(ctx.typCheckCtx());
    }
    self.ret_typ = try self.ret_typ.check(ctx.typCheckCtx());
    var generics_usage: std.bit_set.Dynamic = try .initEmpty(ctx.gpa, self.generics.len);
    for (self.generics, 0..) |generic, i| {
        generics_usage.setValue(i, Item.Info.getNamed(generic.name, ctx).?.used);
    }
    return .{
        .generics_usage = generics_usage,
        .header = self.*,
    };
}

const Header = @This();

pub const Info = struct {
    header: Header,
    generics_usage: std.bit_set.Dynamic,

    pub fn deinit(self: *@This(), gpa: std.mem.Allocator) void {
        self.generics_usage.deinit(gpa);
        self.* = undefined;
    }
};
