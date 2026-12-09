const std = @import("std");

const Check = @import("../../Check.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const main = @import("../../main.zig");
const Parser = @import("../../Parser.zig");
const Scope = @import("../../Scope.zig");
const Typ = @import("../../typ.zig").Typ;

generics: []const Item.Generic,
params: []Item.Fun.Param,
context: []Item.Fun.Param,
ret_typ: Typ,

const Header = @This();

pub const empty = Header{
    .generics = &.{},
    .params = &.{},
    .context = &.{},
    .ret_typ = .any,
};

pub fn parse(ctx: *Parser, mode: Parser.Mode) Parser.Error!Item.Fun.Header {
    try ctx.expect(.fun, mode);
    ctx.tmp_location = Location.get(ctx);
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

pub fn parseContext(ctx: *Parser) Parser.Error![]Item.Fun.Param {
    try ctx.expect(.ctx, .quiet);
    try ctx.expect(.curl, .loud);
    const params = try ctx.sep(Item.Fun.Param.parse, .{});
    const prev = ctx.tokens[ctx.cursor - 1].lexeme;
    const endmode: Parser.Mode = if (prev == .comma or prev == .curl) .quiet else .loud;
    try ctx.expect(.curr, endmode);
    return params;
}

pub fn makeInfo(self: *Header, ctx: Check) main.Error!Info {
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);
    // for typ `vars` functionality
    try Item.regGenerics(self.generics, null, ctx.inScope(&scope));
    for (self.params) |*param| {
        param.typ = try param.typ.check(ctx.inScope(&scope));
    }
    for (self.context) |*param| {
        param.typ = try param.typ.check(ctx.inScope(&scope));
    }
    self.ret_typ = try self.ret_typ.check(ctx.inScope(&scope));
    var generics_usage: std.bit_set.Dynamic = try .initEmpty(ctx.gpa, self.generics.len);
    for (self.generics, 0..) |generic, i| {
        const item = try Item.Info.getNamed(generic.name, ctx.inScope(&scope));
        generics_usage.setValue(i, item.?.used);
    }
    return .{
        .generics_usage = generics_usage,
        .header = self,
    };
}

pub const Info = struct {
    header: *Header,
    generics_usage: std.bit_set.Dynamic,

    pub fn deinit(self: *Info, gpa: std.mem.Allocator) void {
        self.generics_usage.deinit(gpa);
        self.* = undefined;
    }
};
