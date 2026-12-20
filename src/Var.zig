const std = @import("std");
const log = std.log;
const mem = std.mem;

const parseName = Parse.parseName;
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const FunPtr = @import("FunPtr.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Module = @import("Module.zig");
const Parse = @import("Parse.zig");
const Scope = @import("Scope.zig");
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

name: []const u8,
kind: Kind = .simple,

pub const Kind = union(enum) {
    fun: FunPtr,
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

const Var = @This();

pub fn markMutable(self: Var, ctx: Check) Error!void {
    log.debug("mark `{s}` as mutable", .{self.name});
    const item = try Item.Info.getNamed(self.name, ctx);
    item.?.kind.vari.mutated = true;
}

pub fn parse(ctx: Parse, mode: Parse.Mode) Parse.Error!Var {
    const name = try parseName(mode, ctx);
    return .{ .name = name };
}

pub fn genRefIn(self: Var, typ: Typ.Name, ctx: *Codegen) Codegen.Error!Val.Ref {
    const item = ctx.module.items.get(typ.name).?;
    switch (item) {
        .typ_decl => |decl| {
            try decl.gen(typ, ctx);
            const index = ctx.typ_decls.get(typ).?
                .variants.get(self.name).?;
            var res: Val.Typed = .{
                .typ = .{ .name = typ },
                .b = .undef,
            };
            try res.genIV(.{
                .typ = .{ .prime = .i32 },
                .b = .{ .int = index },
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

pub fn genRef(self: Var, ctx: *Codegen) Codegen.Error!Val.Ref {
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
            log.debug("var ref `{s}`", .{self.name});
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

pub fn gen(self: Var, ctx: *Codegen) Codegen.Error!Val.Typed {
    switch (self.kind) {
        .fun => |fun| return fun.gen(self.name, ctx),
        .typ => return .{
            .typ = .typ,
            .b = .undef,
        },
        .simple => {
            const ref = try self.genRef(ctx);
            return ref.loadTypVal(ctx);
        },
    }
}

pub fn checkIn(
    self: *Var,
    typ: Typ,
    location: Location,
    mutability: Mutability,
    ctx: Check,
) Error!Expr.Info {
    log.debug("check var `{s}` in type `{f}`", .{ self.name, typ });
    const name_typ = if (typ == .name) typ.name else {
        ctx.s.failer.noMember(location, self.name, typ);
        return .{ .typ = .err, .mutable = true };
    };
    const mitem = try Item.Info.getNamed(name_typ.name, ctx);
    const item = mitem.?;
    log.debug("item `{s}` used", .{name_typ.name});
    item.used = true;
    if (try item.getTypDecl(name_typ, ctx)) |decl| {
        if (decl.variants.getPtr(self.name)) |variant| {
            variant.used = true;
            return .{ .typ = typ, .mutable = false };
        }
    }
    if (mem.eql(u8, name_typ.name, Module.getName(ctx))) {
        return self.check(location, mutability, .local, ctx);
    }
    const inner = ctx.inModNamed(name_typ.name);
    return self.check(location, mutability, .external, inner);
}

pub fn check(
    self: *Var,
    location: Location,
    mutability: Mutability,
    access: Access,
    ctx: Check,
) Error!Expr.Info {
    log.debug(
        "check var `{s}` in scope {x} in mod `{s}`",
        .{ self.name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    const item = try Item.Info.getNamed(self.name, ctx) orelse {
        ctx.s.failer.notDeclared(location, self.name, Module.getName(ctx));
        return .{ .typ = .err, .mutable = true };
    };
    switch (access) {
        .external => if (!item.public) ctx.s.failer.private(location, self.name),
        .local => item.used = true,
    }
    switch (item.kind) {
        .fun => |info| {
            self.kind = .{ .fun = undefined };
            return self.kind.fun.check(info.header, ctx);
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
                        log.info("add `mut` before name in {f}", .{item.name.loc});
                    }
                }
            }
            return .{ .typ = vari_decl.typ, .mutable = vari_decl.mutable };
        },
    }
}
