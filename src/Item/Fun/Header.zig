const std = @import("std");

const Check = @import("../../Check.zig");
const Item = @import("../../Item.zig");
const Typ = @import("../../typ.zig").Typ;
const Parser = @import("../../Parser.zig");

generics: []const Item.Generic,
params: []Item.Fun.Param,
context: []Item.Fun.Param,
ret_typ: Typ,

const Header = @This();

pub const fake = Header{
    .generics = &.{},
    .params = &.{},
    .context = &.{},
    .ret_typ = .err,
};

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

pub fn makeInfo(self: *@This(), ctx: *Check) !Info {
    // for typ `vars` functionality
    try Item.regGenerics(self.generics, null, ctx);
    for (self.params) |*param| {
        param.typ = try param.typ.check(ctx);
    }
    for (self.context) |*param| {
        param.typ = try param.typ.check(ctx);
    }
    self.ret_typ = try self.ret_typ.check(ctx);
    var generics_usage: std.bit_set.Dynamic = try .initEmpty(ctx.gpa, self.generics.len);
    for (self.generics, 0..) |generic, i| {
        const item = try Item.Info.getNamed(generic.name, ctx);
        generics_usage.setValue(i, item.?.used);
    }
    return .{
        .generics_usage = generics_usage,
        .header = self.*,
    };
}

pub const Info = struct {
    header: Header,
    generics_usage: std.bit_set.Dynamic,

    pub fn deinit(self: *@This(), gpa: std.mem.Allocator) void {
        self.generics_usage.deinit(gpa);
        self.* = undefined;
    }
};
