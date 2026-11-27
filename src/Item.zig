const std = @import("std");

const Location = @import("Location.zig");
const Module = @import("Module.zig");
const Parser = @import("Parser.zig");
const Stmt = @import("Stmt.zig");

name: []const u8,
public: bool,
kind: Kind,
location: Location,

pub const Check = @import("Item/Check.zig");
pub const Const = @import("Item/Const.zig");
pub const Fun = @import("Item/Fun.zig");
pub const Generic = @import("Item/Generic.zig");
pub const Info = @import("Item/Info.zig");
pub const TypAlias = @import("Item/TypAlias.zig");
pub const TypDecl = @import("Item/TypDecl.zig");

const Item = @This();

pub fn parseGenerics(ctx: *Parser) ![]const Item.Generic {
    try ctx.expect(.les, .quiet);
    const res = try ctx.sep(Item.Generic.parse, .{});
    try ctx.expect(.mor, .loud);
    return res;
}

fn parseUsePath(ctx: *Parser) ![]const u8 {
    const name = try ctx.parseName(.quiet);
    try ctx.expect(.dot, .quiet);
    return name;
}

fn parseUse(ctx: *Parser) !Item {
    var public = false;
    if (try ctx.maybe(Parser.expect, .{ .pubb, .quiet }) != null) public = true;
    try ctx.expect(.use, .quiet);
    const path = try ctx.many(parseUsePath, .{});
    const location = ctx.getLocation();
    const name = try ctx.parseName(.loud);
    try ctx.expect(.semi, .loud);
    return .{
        .location = location,
        .public = public,
        .name = name,
        .kind = .{ .use = path },
    };
}

pub fn parse(ctx: *Parser) error{ OutOfMemory, ParseFailed }!Item {
    return ctx.either(.{
        Fun.parseItem,
        TypDecl.parseItem,
        Fun.Extern.parseItem,
        Const.parseItem,
        TypAlias.parseItem,
        parseUse,
    }) catch |err| {
        try ctx.fail("<item>");
        return err;
    };
}

pub fn reg(self: *Item, ctx: Check) !void {
    const kind: Item.Info.Kind = switch (self.kind) {
        .typ_alias => |alias| .{ .alias = alias },
        .ext_fun => |*ext_fun| .{ .fun = try ext_fun.header.makeInfo(ctx) },
        .typ_decl => |typ| .{ .typ_decl = try typ.makeInfo(ctx) },
        .fun => |*fun| .{ .fun = try fun.header.makeInfo(ctx) },
        .constant => |*constt| .{ .vari = try constt.reg(ctx) },
        .use => |path| .{ .module = try Module.load(path, self.name, self.location, ctx.loadCtx()) },
    };
    const name = if (std.mem.eql(u8, self.name, "Self"))
        Module.getName(ctx)
    else
        self.name;
    if (Info.getNamed(name, ctx)) |prev| {
        ctx.failer.alreadyDeclared(self.location, self.name, prev.location);
        return;
    }
    try Module.Info.getCurrent(ctx).items.put(name, .{
        .public = self.public,
        .used = self.public,
        .location = self.location,
        .kind = kind,
    });
    if (std.mem.eql(u8, self.name, "Self")) {
        for (self.kind.typ_decl.generics) |generic| {
            if (Info.getNamed(generic.name, ctx)) |prev| {
                ctx.failer.alreadyDeclared(generic.location, generic.name, prev.location);
            }
            try Module.Info.getCurrent(ctx).items.put(generic.name, .{
                .public = false,
                .used = true,
                .location = self.location,
                .kind = .{ .vari = .{
                    .mutable = false,
                    .can_be_mutable = false,
                    .typ = .typ,
                } },
            });
        }
    }
}

pub fn regGenerics(generics: []const Item.Generic, musage: ?std.bit_set.Dynamic, ctx: *Stmt.Check) !void {
    for (generics, 0..) |generic, i| {
        try ctx.declare(generic.name, generic.location, .{
            .typ = .typ,
            .can_be_mutable = false,
            .mutable = false,
        });
        if (musage) |usage| {
            Info.getNamed(generic.name, ctx).?.used = usage.isSet(i);
        }
    }
}

pub fn check(self: Item, ctx: Check) error{OutOfMemory}!void {
    switch (self.kind) {
        .typ_alias, .constant, .typ_decl, .ext_fun, .use => {},
        .fun => |fun| try fun.check(
            self.location,
            Info.getNamed(self.name, ctx).?.kind.fun.generics_usage,
            ctx,
        ),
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
