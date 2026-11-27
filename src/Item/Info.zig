const std = @import("std");

const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;

kind: Kind,
location: Location,
public: bool,
used: bool,

pub const Kind = union(enum) {
    alias: Item.TypAlias,
    fun: Item.Fun.Header.Info,
    module: void,
    typ_decl: Item.TypDecl.Info,
    vari: Stmt.Declare.Info,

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

pub fn getNamed(name: []const u8, ctx: anytype) ?*Info {
    return Module.Info.getCurrent(ctx).items.getPtr(name);
}

pub fn getTypDecl(
    self: Info,
    typ: Typ.Name,
    ctx: Expr.Check,
) ?Item.TypDecl.Info {
    if (self.kind == .typ_decl) {
        return self.kind.typ_decl;
    } else if (self.kind == .module) {
        if (Module.Info.getNamed(typ.name, ctx).?.items.get(typ.name)) |item| {
            return item.getTypDecl(typ, ctx);
        } else {
            return null;
        }
    } else {
        return null;
    }
}

pub fn checkUsage(self: Info, name: []const u8, failer: *Failer) void {
    if (self.used) {
        switch (self.kind) {
            .fun, .alias, .module => {},
            .vari => |vari| vari.checkUsage(self.location, failer),
            .typ_decl => |typ| typ.checkUsage(failer),
        }
    } else {
        failer.unused(self.location, name);
    }
}
