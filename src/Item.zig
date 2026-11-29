const std = @import("std");

const Check = @import("Check.zig");
const Location = @import("Location.zig");
const Module = @import("Module.zig");
const Parser = @import("Parser.zig");
const Stmt = @import("Stmt.zig");

name: []const u8,
public: bool,
kind: Kind,
location: Location,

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

pub fn makeInfo(self: *Item, ctx: *Check) !Info {
    const kind: Item.Info.Kind = switch (self.kind) {
        .typ_alias => |alias| .{ .alias = alias },
        .ext_fun => |*ext_fun| .{ .fun = try ext_fun.header.makeInfo(ctx) },
        .typ_decl => |typ| .{ .typ_decl = try typ.makeInfo(ctx) },
        .fun => |*fun| .{ .fun = try fun.header.makeInfo(ctx) },
        .constant => |*constt| .{ .vari = try constt.reg(ctx) },
        .use => |path| .{ .module = try Module.load(path, self.name, self.location, ctx) },
    };
    const name = if (std.mem.eql(u8, self.name, "Self"))
        Module.getName(ctx)
    else
        self.name;
    if (std.mem.eql(u8, self.name, "Self")) {
        for (self.kind.typ_decl.generics) |generic| {
            if (try Info.getNamed(generic.name, ctx)) |prev| {
                ctx.failer.alreadyDeclared(generic.location, generic.name, prev.location);
                continue;
            }
            const module = Module.Info.getCurrent(ctx);
            try module.map.put(generic.name, module.items.items.len);
            try module.items.append(ctx.gpa, .{
                .name = generic.name,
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
    ctx: *Check,
) !void {
    for (generics, 0..) |generic, i| {
        try Stmt.Declare.Info.reg(.{
            .typ = .typ,
            .can_be_mutable = false,
            .mutable = false,
        }, generic.name, generic.location, ctx);
        if (musage) |usage| {
            const item = try Info.getNamed(generic.name, ctx);
            item.?.used = usage.isSet(i);
        }
    }
}

pub fn check(self: Item, ctx: *Check) Check.Error!void {
    switch (self.kind) {
        .typ_alias, .constant, .typ_decl, .ext_fun, .use => {},
        .fun => |fun| {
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
