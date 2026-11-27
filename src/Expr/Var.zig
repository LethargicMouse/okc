const std = @import("std");

const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

name: []const u8,
kind: Kind = .simple,

pub fn markMutable(self: @This(), ctx: Expr.Check) void {
    std.log.debug("mark `{s}` as mutable", .{self.name});
    Item.Info.getNamed(self.name, ctx).?.kind.vari.mutated = true;
}

pub fn parse(ctx: *Parser, mode: Parser.Mode) !@This() {
    const name = try ctx.parseName(mode);
    return .{ .name = name };
}

pub fn genRefIn(self: @This(), typ: Typ.Name, ctx: *Codegen) !Val.Ref {
    const item = ctx.module.items.get(typ.name).?;
    switch (item) {
        .typ_decl => |decl| {
            try decl.gen(typ, ctx);
            const index = ctx.typ_decls.get(typ).?
                .variants.get(self.name).?;
            var res: Val.Typed = .{
                .typ = .{ .name = typ },
                .bare = .undef,
            };
            try res.genIV(.{
                .typ = .{ .prime = .i32 },
                .bare = .{ .int = index },
            }, 0, ctx);
            return res.toStack(ctx);
        },
        .use => {
            const old = ctx.module;
            defer ctx.module = old;
            ctx.module = try .get(typ.name, ctx);
            return self.genRef(ctx);
        },
        else => unreachable,
    }
}

pub fn genRef(self: @This(), ctx: *Codegen) !Val.Ref {
    switch (self.kind) {
        .fun => |fun| {
            const val = try fun.gen(self.name, ctx);
            return val.toStack(ctx);
        },
        .typ => return .{
            .inner_typ = .typ,
            .val = .undef,
        },
        .simple => {
            std.log.debug("var ref `{s}`", .{self.name});
            return ctx.vars.get(self.name) orelse {
                try Item.Const.genNamed(self.name, ctx);
                return .{
                    .inner_typ = ctx.consts.get(self.name).?,
                    .val = .{ .global = .{ .name = self.name } },
                };
            };
        },
    }
}

pub fn gen(self: @This(), ctx: *Codegen) !Val.Typed {
    switch (self.kind) {
        .fun => |fun| return fun.gen(self.name, ctx),
        .typ => return .{
            .typ = .typ,
            .bare = .undef,
        },
        .simple => {
            const ref = try self.genRef(ctx);
            return ref.loadTypVal(ctx);
        },
    }
}

pub fn checkIn(
    self: *@This(),
    typ: Typ,
    location: Location,
    mutability: Mutability,
    ctx: Expr.Check,
) !Expr.Info {
    const name_typ = if (typ == .name) typ.name else {
        ctx.failer.noMember(location, self.name, typ);
        return .{ .typ = .err, .mutable = true };
    };
    const item = Item.Info.getNamed(name_typ.name, ctx).?;
    std.log.debug("item `{s}` used", .{name_typ.name});
    item.used = true;
    if (item.getTypDecl(name_typ, ctx)) |decl| {
        if (decl.variants.getPtr(self.name)) |variant| {
            variant.used = true;
            return .{ .typ = typ, .mutable = false };
        }
    }
    if (std.mem.eql(u8, name_typ.name, Module.getName(ctx))) {
        return self.check(location, mutability, .local, ctx);
    }
    const inner_ctx = ctx.inside(typ) orelse {
        ctx.failer.noMember(location, self.name, typ);
        return .{ .typ = .err, .mutable = true };
    };
    return self.check(location, mutability, .external, inner_ctx);
}

pub fn check(
    self: *@This(),
    location: Location,
    mutability: Mutability,
    access: Access,
    ctx: Expr.Check,
) !Expr.Info {
    std.log.debug("check var `{s}`", .{self.name});
    const item = Item.Info.getNamed(self.name, ctx) orelse {
        ctx.failer.notDeclared(location, self.name, Module.getName(ctx));
        return .{ .typ = .err, .mutable = true };
    };
    switch (access) {
        .external => if (!item.public) ctx.failer.private(location, self.name),
        .local => item.used = true,
    }
    switch (item.kind) {
        .fun => |info| {
            self.kind = .{ .fun = undefined };
            return self.kind.fun.fillFromHeader(info.header, ctx);
        },
        .typ_decl, .alias, .module => {
            self.kind = .typ;
            return .{ .typ = .typ, .mutable = false };
        },
        .vari => |*vari_decl| {
            if (mutability == .mutable) {
                if (vari_decl.mutable) {
                    vari_decl.mutated = true;
                } else {
                    if (vari_decl.can_be_mutable) {
                        std.log.info("add `mut` before name in {f}", .{item.location});
                    }
                }
            }
            return .{ .typ = vari_decl.typ, .mutable = vari_decl.mutable };
        },
    }
}

pub const Kind = union(enum) {
    fun: Expr.FunMeta,
    simple,
    typ,
};

pub const Mutability = enum {
    constant,
    mutable,
};

pub const Access = enum {
    external,
    local,
};
