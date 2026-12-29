const std = @import("std");
const log = std.log;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Declare = @import("Declare.zig");
const Expr = @import("Expr.zig");
const FunPtr = @import("FunPtr.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const Module = @import("Module.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;
const Scope = @import("Scope.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");
const Val = @import("val.zig").Val;
const Var = @import("Var.zig");

const Ref = @This();
name: []const u8,
kind: Kind = undefined,

pub const Kind = union(enum) {
    fun: FunPtr,
    simple,
    typ: Typ,
};

pub const Mutability = enum {
    constant,
    mutable,
};

pub const Access = enum {
    external,
    local,
};

pub fn markMutable(self: Ref, ctx: Check) Error!void {
    log.debug("mark `{s}` as mutable", .{self.name});
    const item = try Item.getNamed(self.name, ctx);
    switch (item.?.kind) {
        .vari => |*vari| vari.mutated = true,
        .decl => |*decl| decl.vari.mutated = true,
        else => {},
    }
}

pub fn parse(ctx: Parse, mode: Parse.Mode) Parse.Error!Ref {
    const name = try parseName(mode, ctx);
    return .{ .name = name };
}

pub fn genRefIn(self: Ref, idtyp: Typ.Id, ctx: *Codegen) Codegen.Error!Val.Ref {
    switch (idtyp.item.kind) {
        .typ_decl => |decl| {
            try decl.gen(idtyp, ctx);
            const index = ctx.typ_decls.get(idtyp).?
                .b.vmap.get(self.name).?;
            var res: Val.Typed = .{
                .typ = .{ .id = idtyp },
                .b = .undef,
            };
            try res.genIV(.{
                .typ = .{ .prime = .i32 },
                .b = .{ .int = index },
            }, 0, ctx);
            return res.toStack(ctx);
        },
        .use => {
            const old = ctx.mod_id;
            defer ctx.mod_id = old;
            ctx.mod_id = idtyp.mod_id;
            return self.genRef(ctx);
        },
        else => unreachable,
    }
}

pub fn genRef(self: Ref, ctx: *Codegen) Codegen.Error!Val.Ref {
    switch (self.kind) {
        .fun => |fun| {
            const val = try fun.gen(ctx);
            return val.toStack(ctx);
        },
        .typ => |typ| return .{ .inner_typ = .{ .typ = try typ.box() }, .val = .undef },
        .simple => {
            log.debug("var ref `{s}`", .{self.name});
            return ctx.vars.get(self.name) orelse {
                const item = try Declare.genTopNamed(self.name, ctx);
                return .{
                    .inner_typ = ctx.consts.get(self.name).?,
                    .val = .{ .global = .{
                        .mod_id = ctx.mod_id,
                        .item = item,
                        .generics = &.{},
                    } },
                };
            };
        },
    }
}

pub fn gen(self: Ref, ctx: *Codegen) Codegen.Error!Val.Typed {
    switch (self.kind) {
        .fun => |fun| return fun.gen(ctx),
        .typ => |typ| return .{
            .typ = .{ .typ = try typ.box() },
            .b = .undef,
        },
        .simple => {
            const ref = try self.genRef(ctx);
            return ref.loadTypVal(ctx);
        },
    }
}

pub fn checkIn(
    self: *Ref,
    typ: Typ,
    location: Location,
    mutability: Mutability,
    ctx: Check,
) Error!Expr.Info {
    log.debug("check var `{s}` in type `{f}`", .{ self.name, typ });
    if (typ == .err) return .{ .typ = .err, .mutable = true };
    const mod_id = typ.getMod() orelse {
        ctx.s.failer.noMember(location, self.name, typ);
        return .{ .typ = .err, .mutable = true };
    };
    if (typ == .id and typ.id.item.kind == .typ_decl) {
        const decl = typ.id.item.kind.typ_decl;
        if (decl.vmap.get(self.name)) |id| {
            decl.variants[id].used = true;
            return .{ .typ = typ, .mutable = false };
        }
    }
    if (mod_id == ctx.mod_id) return self.check(location, mutability, .local, ctx);
    return self.check(location, mutability, .external, ctx.inMod(mod_id));
}

pub fn check(
    self: *Ref,
    loc: Location,
    mutability: Mutability,
    access: Access,
    ctx: Check,
) Error!Expr.Info {
    log.debug(
        "check var `{s}` in scope {x} in mod `{s}`",
        .{ self.name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    const item = try Item.getNamed(self.name, ctx) orelse {
        ctx.s.failer.notDeclared(loc, self.name, Module.getName(ctx));
        return .{ .typ = .err, .mutable = true };
    };
    switch (access) {
        .external => if (!item.public) ctx.s.failer.private(loc, self.name),
        .local => item.used = true,
    }
    switch (item.kind) {
        .fun => |fun| {
            self.kind = .{ .fun = undefined };
            return self.kind.fun.check(fun.header, item, ctx);
        },
        .ext_fun => |fun| {
            self.kind = .{ .fun = undefined };
            return self.kind.fun.check(fun.header, item, ctx);
        },
        .typ_decl, .typ_alias, .use => {
            const typ = try TypDecl.checkTyped(.{
                .name = .{ .b = self.name, .loc = loc },
                .generics = &.{},
            }, .fake, ctx);
            self.kind = .{ .typ = typ };
            return .{ .typ = .{ .typ = try typ.box() }, .mutable = false };
        },
        .vari => |*vari| {
            self.kind = .simple;
            return checkSimple(vari, item.name.loc, mutability);
        },
        .decl => |*decl| {
            self.kind = .simple;
            return checkSimple(&decl.vari, item.name.loc, mutability);
        },
    }
}

fn checkSimple(vari: *Var, loc: Location, mut: Mutability) Expr.Info {
    if (mut == .mutable) {
        if (vari.mutable) {
            vari.mutated = true;
        } else if (vari.can_be_mutable) {
            log.info("add `mut` before name in {f}", .{loc});
        }
    }
    return .{ .typ = vari.typ, .mutable = vari.mutable };
}
