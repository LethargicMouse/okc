const std = @import("std");
const assert = std.debug.assert;
const bit_set = std.bit_set;
const log = std.log;

const Check = @import("Check.zig");
const Declare = @import("Declare.zig");
const Extern = @import("Extern.zig");
const fail = @import("fail.zig");
pub const Fun = @import("Item/Fun.zig");
pub const TypAlias = @import("Item/TypAlias.zig");
const Module = @import("Module.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;
const Scope = @import("Scope.zig");
const TypDecl = @import("TypDecl.zig");
const Var = @import("Var.zig");

const Item = @This();
name: Name,
public: bool,
prechecked: bool = false,
used: bool,
kind: Kind,

pub const Kind = union(enum) {
    decl: Declare,
    vari: Var,
    ext_fun: Extern,
    fun: Fun,
    typ_alias: TypAlias,
    typ_decl: TypDecl,
    use: []const []const u8,
};

pub fn parseGenerics(ctx: Parse) Parse.Error![]const Name {
    try Parse.expect(.les, .quiet, ctx);
    const res = try Parse.sepCollect(Name.parse, .{.loud}, ctx);
    try Parse.expect(.mor, .loud, ctx);
    return res;
}

fn parseUsePath(ctx: Parse) ![]const u8 {
    const name = try parseName(.quiet, ctx);
    try Parse.expect(.dot, .quiet, ctx);
    return name;
}

fn parseUse(ctx: Parse) !Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    try Parse.expect(.use, .quiet, ctx);
    const path = try Parse.many(parseUsePath, .{}, ctx);
    const name = try Name.parse(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .name = name,
        .public = public,
        .used = public,
        .kind = .{ .use = path },
    };
}

pub fn parse(ctx: Parse) Parse.Error!Item {
    return Parse.either(.{
        Fun.parseItem,
        TypDecl.parseItem,
        Extern.parseItem,
        Var.parseItem,
        TypAlias.parseItem,
        parseUse,
    }, ctx) catch |err| {
        try Parse.fail("<item>", ctx);
        return err;
    };
}

pub fn precheck(self: *Item, ctx: Check) Error!void {
    assert(!self.prechecked);
    log.debug(
        "Item.precheck `{s}` scope {x} mod {s}",
        .{ self.name.b, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    const is_self = std.mem.eql(u8, self.name.b, "Self");
    if (is_self) self.name.b = Module.getName(ctx);
    switch (self.kind) {
        .typ_alias => |*alias| alias.typ = try alias.typ.check(ctx),
        .ext_fun => |*ext_fun| try ext_fun.header.check(ctx),
        .typ_decl => |*decl| try decl.check(self.public or is_self, ctx),
        .fun => |*fun| try fun.header.check(ctx),
        .decl => |*decl| try decl.checkComptime(self.name, ctx),
        .vari => unreachable,
        .use => |path| try Module.load(path, self.name, ctx),
    }
    self.prechecked = true;
}

pub fn regGenerics(generics: []const Name, musage: ?bit_set.Dynamic, ctx: Check) Error!void {
    for (generics, 0..) |generic, i| {
        try Item.reg(.{
            .name = generic,
            .public = false,
            .used = if (musage) |usage| usage.isSet(i) else false,
            .kind = .{ .vari = .{ .typ = .typ, .can_be_mutable = false, .mutable = false } },
        }, ctx);
    }
}

pub fn check(self: *Item, ctx: Check) Error!void {
    if (!self.prechecked) try self.precheck(ctx);
    if (self.kind == .fun) try self.kind.fun.check(self.name.loc, ctx);
}

pub fn getTopNamed(name: []const u8, mod_id: u32) ?*Item {
    return ok.mods.items[mod_id].map.get(name);
}

pub fn getNamed(name: []const u8, ctx: Check) Error!?*Item {
    log.debug(
        "Item.getNamed `{s}` scope {x} mod {s}",
        .{ name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    if (ctx.scope) |scope| if (scope.getItem(name)) |item| return item;
    return Module.getItem(name, ctx);
}

pub fn checkUsage(self: Item, ctx: Check) void {
    if (self.used) {
        switch (self.kind) {
            .fun, .ext_fun, .typ_alias, .use => {},
            .decl => |decl| decl.vari.checkUsage(self.name.loc, ctx),
            .vari => |vari| vari.checkUsage(self.name.loc, ctx),
            .typ_decl => |typ| typ.checkUsage(ctx),
        }
    } else ctx.s.failer.unused(self.name);
}

pub fn deinit(self: *Item) void {
    switch (self.kind) {
        .typ_decl => |*struc| struc.deinit(),
        .ext_fun => |*fun| fun.header.deinit(),
        .fun => |*fun| fun.header.deinit(),
        else => {},
    }
}

pub fn reg(self: Item, ctx: Check) Error!void {
    if (try Item.getNamed(self.name.b, ctx)) |prev| {
        ctx.s.failer.alreadyDeclared(self.name, prev.name.loc);
    } else if (ctx.scope) |scope| {
        log.debug("reg `{s}` in scope {x}", .{ self.name.b, @intFromPtr(scope) & 0xffff });
        try scope.map.put(ok.gpa, self.name.b, self);
    } else fail.bug("Declare.Info.reg out of scope", .{});
}

pub fn getTypDecl(self: Item, ctx: Check) Error!?TypDecl {
    log.debug(
        "getTypDecl {s} scope {x} mod {s}",
        .{ self.name.b, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    if (self.kind == .typ_decl) {
        return self.kind.typ_decl;
    } else if (self.kind == .use) {
        const item = try getNamed(self.name.b, ctx.inModNamed(self.name.b)) orelse
            return null;
        return item.getTypDecl(ctx);
    } else {
        return null;
    }
}
