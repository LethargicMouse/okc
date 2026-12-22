const std = @import("std");
const bit_set = std.bit_set;
const log = std.log;

const Check = @import("Check.zig");
const Extern = @import("Extern.zig");
pub const Const = @import("Item/Const.zig");
pub const Fun = @import("Item/Fun.zig");
pub const Info = @import("Item/Info.zig");
pub const TypAlias = @import("Item/TypAlias.zig");
const Module = @import("Module.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;
const Scope = @import("Scope.zig");
const TypDecl = @import("TypDecl.zig");

const Item = @This();
name: Name,
public: bool,
kind: Kind,

pub fn getNamed(name: []const u8, mod_id: u32) ?*Item {
    const id = Module.get(mod_id).map.get(name) orelse return null;
    return &Module.get(mod_id).items[id];
}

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
        .kind = .{ .use = path },
    };
}

pub fn parse(ctx: Parse) Parse.Error!Item {
    return Parse.either(.{
        Fun.parseItem,
        TypDecl.parseItem,
        Extern.parseItem,
        Const.parseItem,
        TypAlias.parseItem,
        parseUse,
    }, ctx) catch |err| {
        try Parse.fail("<item>", ctx);
        return err;
    };
}

pub fn makeInfo(self: *Item, ctx: Check) Error!Info {
    log.debug(
        "Item.makeInfo `{s}` scope {x} mod {s}",
        .{ self.name.b, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    const is_self = std.mem.eql(u8, self.name.b, "Self");
    const kind: Item.Info.Kind = switch (self.kind) {
        .typ_alias => |alias| .{ .alias = alias },
        .ext_fun => |*ext_fun| .{ .fun = try ext_fun.header.makeInfo(ctx) },
        .typ_decl => |typ| .{ .typ_decl = try typ.makeInfo(self.public or is_self, ctx) },
        .fun => |*fun| .{ .fun = try fun.header.makeInfo(ctx) },
        .constant => |*constt| .{ .vari = try constt.reg(ctx) },
        .use => |path| .{ .module = try Module.load(path, self.name, ctx) },
    };
    return .{
        .name = if (is_self)
            .{ .b = Module.getName(ctx), .loc = self.name.loc }
        else
            self.name,
        .public = self.public,
        .used = self.public,
        .kind = kind,
    };
}

pub fn regGenerics(generics: []const Name, musage: ?bit_set.Dynamic, ctx: Check) Error!void {
    for (generics, 0..) |generic, i| {
        try Item.Info.reg(.{
            .name = generic,
            .public = false,
            .used = if (musage) |usage| usage.isSet(i) else false,
            .kind = .{ .vari = .{
                .typ = .typ,
                .can_be_mutable = false,
                .mutable = false,
            } },
        }, ctx);
    }
}

pub fn check(self: *Item, ctx: Check) Error!void {
    switch (self.kind) {
        .typ_alias, .constant, .typ_decl, .ext_fun, .use => {},
        .fun => |*fun| {
            const info = try Info.getNamed(self.name.b, ctx);
            try fun.check(self.name.loc, info.?.kind.fun.generics_usage, ctx);
        },
    }
}

pub const Kind = union(enum) {
    constant: Const,
    ext_fun: Extern,
    fun: Fun,
    typ_alias: TypAlias,
    typ_decl: TypDecl,
    use: []const []const u8,
};
