const std = @import("std");

const Check = @import("Check.zig");
const Fun = @import("Fun.zig");
const Item = @import("Item.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Param = @import("Param.zig");
const Parse = @import("Parse.zig");
const Scope = @import("Scope.zig");
const Typ = @import("typ.zig").Typ;

const Header = @This();
generics: []const Name,
generics_usage: std.bit_set.Dynamic,
params: []Param,
context: []Param,
ret_typ: Typ,

const Named = struct {
    name: Name,
    b: Header,
};

pub const empty = Header{
    .generics_usage = .{},
    .generics = &.{},
    .params = &.{},
    .context = &.{},
    .ret_typ = .any,
};

pub fn getTyp(self: Header) Error!Typ.Fun {
    const params = try ok.gpa.alloc(Typ, self.params.len);
    defer ok.gpa.free(params);
    for (self.params, params) |param, *ttyp| ttyp.* = param.typ;
    return .{
        .params = try ok.typ_memo.save(params),
        .ret_typ = try self.ret_typ.box(),
        .context = self.context,
    };
}

pub fn parse(mode: Parse.Mode, ctx: Parse) Parse.Error!Named {
    try Parse.expect(.fun, mode, ctx);
    const name = try Name.parse(.loud, ctx);
    const generics = try Parse.maybe(Item.parseGenerics, .{}, ctx) orelse &.{};
    try Parse.expect(.parl, .loud, ctx);
    const params = try Parse.sepCollect(Param.parse, .{}, ctx);
    try Parse.expect(.parr, .loud, ctx);
    const context = try Parse.maybe(parseContext, .{}, ctx) orelse @constCast(&.{});
    const ret_typ = try Parse.maybe(Typ.parse, .{}, ctx) orelse Typ{ .prime = .void };
    return .{ .name = name, .b = .{
        .generics = generics,
        .generics_usage = try .initEmpty(ok.arena.allocator(), generics.len),
        .params = params,
        .context = context,
        .ret_typ = ret_typ,
    } };
}

pub fn parseContext(ctx: Parse) Parse.Error![]Param {
    try Parse.expect(.ctx, .quiet, ctx);
    try Parse.expect(.curl, .loud, ctx);
    const params = try Parse.sepCollect(Param.parse, .{}, ctx);
    const prev = ctx.tokens[ctx.s.cursor - 1].lexeme;
    const endmode: Parse.Mode = if (prev == .comma or prev == .curl) .quiet else .loud;
    try Parse.expect(.curr, endmode, ctx);
    return params;
}

pub fn check(self: *Header, ctx: Check) Error!void {
    var scope = Scope.init(ctx.scope);
    defer scope.deinit(ctx);

    try Item.regGenerics(self.generics, null, ctx.inScope(&scope));

    for (self.params) |*param| {
        param.typ = try param.typ.check(ctx.inScope(&scope));
    }
    for (self.context) |*param| {
        param.typ = try param.typ.check(ctx.inScope(&scope));
    }

    self.ret_typ = try self.ret_typ.check(ctx.inScope(&scope));

    for (self.generics, 0..) |generic, i| {
        const item = try Item.getNamed(generic.b, ctx.inScope(&scope));
        self.generics_usage.setValue(i, item.?.used);
    }
}
