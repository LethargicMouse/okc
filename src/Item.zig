const std = @import("std");
const log = std.log;

const parseName = Parse.parseName;
const Check = @import("Check.zig");
pub const Const = @import("Item/Const.zig");
pub const Fun = @import("Item/Fun.zig");
pub const Generic = @import("Item/Generic.zig");
pub const Info = @import("Item/Info.zig");
pub const TypAlias = @import("Item/TypAlias.zig");
const TypDecl = @import("TypDecl.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Module = @import("Module.zig");
const Parse = @import("Parse.zig");
const Scope = @import("Scope.zig");

name: []const u8,
public: bool,
kind: Kind,
location: Location,

const Item = @This();

pub fn parseGenerics(ctx: Parse) Parse.Error![]const Item.Generic {
    try Parse.expect(.les, .quiet, ctx);
    const res = try Parse.sep(Item.Generic.parse, .{}, ctx);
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
    const location = Location.get(ctx);
    const name = try parseName(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{
        .location = location,
        .public = public,
        .name = name,
        .kind = .{ .use = path },
    };
}

pub fn parse(ctx: Parse) Parse.Error!Item {
    return Parse.either(.{
        Fun.parseItem,
        TypDecl.parseItem,
        Fun.Extern.parseItem,
        Const.parseItem,
        TypAlias.parseItem,
        parseUse,
    }, ctx) catch |err| {
        try Parse.fail("<item>", ctx);
        return err;
    };
}

pub fn makeInfo(self: *Item, ctx: Check) main.Error!Info {
    log.debug(
        "Item.makeInfo `{s}` scope {x} mod {s}",
        .{ self.name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    const is_self = std.mem.eql(u8, self.name, "Self");
    const kind: Item.Info.Kind = switch (self.kind) {
        .typ_alias => |alias| .{ .alias = alias },
        .ext_fun => |*ext_fun| .{ .fun = try ext_fun.header.makeInfo(ctx) },
        .typ_decl => |typ| .{ .typ_decl = try typ.makeInfo(self.public or is_self, ctx) },
        .fun => |*fun| .{ .fun = try fun.header.makeInfo(ctx) },
        .constant => |*constt| .{ .vari = try constt.reg(ctx) },
        .use => |path| .{ .module = try Module.load(path, self.name, self.location, ctx) },
    };
    const name = if (is_self)
        Module.getName(ctx)
    else
        self.name;
    return .{
        .name = name,
        .public = self.public,
        .used = self.public,
        .location = self.location,
        .kind = kind,
    };
}

pub fn regGenerics(
    generics: []const Item.Generic,
    musage: ?std.bit_set.Dynamic,
    ctx: Check,
) main.Error!void {
    for (generics, 0..) |generic, i| {
        try Item.Info.reg(.{
            .name = generic.name,
            .location = generic.location,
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

pub fn check(self: *Item, ctx: Check) main.Error!void {
    switch (self.kind) {
        .typ_alias, .constant, .typ_decl, .ext_fun, .use => {},
        .fun => |*fun| {
            const info = try Info.getNamed(self.name, ctx);
            try fun.check(self.location, info.?.kind.fun.generics_usage, ctx);
        },
    }
}

pub const Kind = union(enum) {
    constant: Const,
    ext_fun: Item.Fun.Extern,
    fun: Fun,
    typ_alias: TypAlias,
    typ_decl: TypDecl,
    use: []const []const u8,
};
