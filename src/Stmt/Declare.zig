const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;

typ: ?Typ,
expr: Expr,
mutable: bool,

pub const Info = struct {
    typ: Typ,
    can_be_mutable: bool,
    mutable: bool,
    mutated: bool = false,

    pub fn reg(
        self: Info,
        name: []const u8,
        location: Location,
        ctx: *Check,
    ) !void {
        if (try Item.Info.getNamed(name, ctx)) |prev| {
            ctx.failer.alreadyDeclared(location, name, prev.location);
            return;
        }
        const module = Module.Info.getCurrent(ctx);
        try module.map.put(name, module.items.items.len);
        try module.items.append(ctx.gpa, .{
            .name = name,
            .public = false,
            .used = false,
            .location = location,
            .kind = .{ .vari = self },
        });
    }

    pub fn checkUsage(self: @This(), location: Location, failer: *Failer) void {
        if (self.mutable and !self.mutated) {
            failer.fail(location, "variable is never mutated", .{});
            std.log.info("remove `mut` before name\n", .{});
        }
    }
};

const Declare = @This();

pub fn freeVars(rbp: usize, ctx: *Check) void {
    const module = Module.Info.getCurrent(ctx);
    for (module.items.items[rbp..]) |item| {
        freeVar(item, ctx);
        std.debug.assert(module.map.remove(item.name));
    }
    module.items.shrinkRetainingCapacity(rbp);
}

pub fn freeVar(item: Item.Info, ctx: *Check) void {
    item.checkUsage(&ctx.failer);
}

pub fn parseStmt(ctx: *Parser) !Stmt {
    const declare: Named = try .parse(ctx);
    return .{
        .location = ctx.tmp_location,
        .kind = .{ .declare = declare },
    };
}

pub const Named = struct {
    name: []const u8,
    bare: Declare,

    pub fn parse(ctx: *Parser) !@This() {
        try ctx.expect(.let, .quiet);
        var mutable = true;
        try ctx.maybe(Parser.expect, .{ .mut, .quiet }) orelse {
            mutable = false;
        };
        const location = ctx.getLocation();
        const name = try ctx.parseName(.loud);
        const typ = try ctx.maybe(parseTypAnnot, .{});
        try ctx.expect(.equ, .loud);
        const expr: Expr = try .parse(ctx, .loud);
        try ctx.expect(.semi, .loud);
        ctx.tmp_location = location;
        return .{
            .name = name,
            .bare = .{
                .typ = typ,
                .expr = expr,
                .mutable = mutable,
            },
        };
    }

    fn parseTypAnnot(ctx: *Parser) !Typ {
        try ctx.expect(.colon, .loud);
        const typ: Typ = try .parse(ctx);
        return typ;
    }

    pub fn gen(self: @This(), ctx: *Codegen) !void {
        const typ_val = try self.bare.expr.gen(ctx);
        const vari = try typ_val.toStack(ctx);
        try ctx.vars.put(self.name, vari);
    }

    pub fn check(self: *@This(), location: Location, ctx: Check.Fun) !Stmt.ControlFlow {
        const typ_decl = if (self.bare.typ) |typ| try typ.check(ctx.s) else .any;
        const info = try self.bare.expr.check(.{ .typ = typ_decl }, ctx);
        const typ = info.typ.unify(typ_decl, self.bare.expr.location, &ctx.s.failer);
        try Info.reg(.{
            .typ = typ,
            .mutable = self.bare.mutable,
            .can_be_mutable = true,
        }, self.name, location, ctx.s);
        return .cont;
    }
};
