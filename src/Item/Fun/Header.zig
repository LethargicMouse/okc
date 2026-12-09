const std = @import("std");

const parseName = Parse.parseName;
const Check = @import("../../Check.zig");
const Item = @import("../../Item.zig");
const Location = @import("../../Location.zig");
const main = @import("../../main.zig");
const Parse = @import("../../Parse.zig");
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

pub fn parse(mode: Parse.Mode, ctx: Parse) Parse.Error!Item.Fun.Header {
    try Parse.expect(.fun, mode, ctx);
    ctx.s.tmp_location = Location.get(ctx);
    ctx.s.tmp_name = try parseName(.loud, ctx);
    const generics = try Parse.maybe(Item.parseGenerics, .{}, ctx) orelse &.{};
    try Parse.expect(.parl, .loud, ctx);
    const params = try Parse.sep(Item.Fun.Param.parse, .{}, ctx);
    try Parse.expect(.parr, .loud, ctx);
    const context = try Parse.maybe(parseContext, .{}, ctx) orelse @constCast(&.{});
    const ret_typ: Typ = try .parse(ctx);
    return .{
        .generics = generics,
        .params = params,
        .context = context,
        .ret_typ = ret_typ,
    };
}

pub fn parseContext(ctx: Parse) Parse.Error![]Item.Fun.Param {
    try Parse.expect(.ctx, .quiet, ctx);
    try Parse.expect(.curl, .loud, ctx);
    const params = try Parse.sep(Item.Fun.Param.parse, .{}, ctx);
    const prev = ctx.tokens[ctx.s.cursor - 1].lexeme;
    const endmode: Parse.Mode = if (prev == .comma or prev == .curl) .quiet else .loud;
    try Parse.expect(.curr, endmode, ctx);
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
