const std = @import("std");
const log = std.log;

const Check = @import("../Check.zig");
const Declare = @import("../Declare.zig");
const fail = @import("../fail.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Module = @import("../Module.zig");
const Scope = @import("../Scope.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const TypDecl = @import("../TypDecl.zig");

name: []const u8,
kind: Kind,
location: Location,
public: bool,
used: bool,

pub const Kind = union(enum) {
    alias: Item.TypAlias,
    fun: Item.Fun.Header.Info,
    module: void,
    typ_decl: TypDecl.Info,
    vari: Declare.Info,

    pub fn deinit(self: *Kind, gpa: std.mem.Allocator) void {
        switch (self.*) {
            .typ_decl => |*struc| struc.deinit(),
            .fun => |*info| info.deinit(gpa),
            else => {},
        }
        self.* = undefined;
    }
};

const Info = @This();

pub fn reg(self: Info, ctx: Check) main.Error!void {
    if (try Item.Info.getNamed(self.name, ctx)) |prev| {
        ctx.s.failer.alreadyDeclared(self.location, self.name, prev.location);
    } else if (ctx.scope) |scope| {
        log.debug("reg `{s}` in scope {x}", .{ self.name, @intFromPtr(scope) & 0xffff });
        try scope.map.put(self.name, self);
    } else fail.bug("Declare.Info.reg out of scope", .{});
}

pub fn getNamed(name: []const u8, ctx: Check) main.Error!?*Info {
    log.debug(
        "Item.getNamed `{s}` scope {x} mod {s}",
        .{ name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    if (ctx.scope) |scope| if (scope.getItem(name)) |item| return item;
    return Module.Info.getItem(name, ctx);
}

pub fn getTypDecl(
    self: Info,
    typ: Typ.Name,
    ctx: Check,
) main.Error!?TypDecl.Info {
    log.debug(
        "getTypDecl {f} scope {x} mod {s}",
        .{ typ, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    if (self.kind == .typ_decl) {
        return self.kind.typ_decl;
    } else if (self.kind == .module) {
        const item = try getNamed(typ.name, ctx.inModNamed(typ.name)) orelse
            return null;
        return item.getTypDecl(typ, ctx);
    } else {
        return null;
    }
}

pub fn checkUsage(self: Info, ctx: Check) void {
    if (self.used) {
        switch (self.kind) {
            .fun, .alias, .module => {},
            .vari => |vari| vari.checkUsage(self.location, ctx),
            .typ_decl => |typ| typ.checkUsage(ctx),
        }
    } else {
        ctx.s.failer.unused(self.location, self.name);
    }
}
