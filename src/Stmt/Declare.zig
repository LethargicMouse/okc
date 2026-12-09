const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const fail = @import("../fail.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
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
        ctx: Check,
    ) main.Error!void {
        try Item.Info.reg(.{
            .name = name,
            .location = location,
            .kind = .{ .vari = self },
            .public = false,
            .used = false,
        }, ctx);
    }

    pub fn checkUsage(self: @This(), location: Location, ctx: Check) void {
        if (self.mutable and !self.mutated) {
            ctx.s.failer.fail(location, "variable is never mutated", .{});
            std.log.info("remove `mut` before name\n", .{});
        }
    }
};

const Declare = @This();

pub fn freeVars(rbp: usize, ctx: Check) void {
    const module = Module.Info.getCurrent(ctx);
    for (module.items.items[rbp..]) |item| {
        freeVar(item, ctx);
        std.debug.assert(module.map.remove(item.name));
    }
    module.items.shrinkRetainingCapacity(rbp);
}

pub fn freeVar(item: Item.Info, ctx: Check) void {
    item.checkUsage(&ctx.s.failer);
}

pub fn parseStmt(ctx: *Parser) Parser.Error!Stmt {
    const declare: Named = try .parse(ctx);
    return .{
        .location = ctx.tmp_location,
        .kind = .{ .declare = declare },
    };
}

pub const Named = struct {
    name: []const u8,
    bare: Declare,

    pub fn parse(ctx: *Parser) Parser.Error!@This() {
        try ctx.expect(.let, .quiet);
        var mutable = true;
        try ctx.maybe(Parser.expect, .{ .mut, .quiet }) orelse {
            mutable = false;
        };
        const location = Location.get(ctx);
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

    fn parseTypAnnot(ctx: *Parser) Parser.Error!Typ {
        try ctx.expect(.colon, .loud);
        const typ: Typ = try .parse(ctx);
        return typ;
    }

    pub fn gen(self: @This(), ctx: *Codegen) Codegen.Error!void {
        const typ_val = try self.bare.expr.gen(ctx);
        const vari = try typ_val.toStack(ctx);
        try ctx.vars.put(self.name, vari);
    }

    pub fn check(self: *@This(), location: Location, ctx: Check) main.Error!Stmt.ControlFlow {
        const typ_decl = if (self.bare.typ) |typ| try typ.check(ctx) else .any;
        const info = try self.bare.expr.check(.{ .typ = typ_decl }, ctx);
        const typ = info.typ.unify(typ_decl, self.bare.expr.location, &ctx.s.failer);
        try Info.reg(.{
            .typ = typ,
            .mutable = self.bare.mutable,
            .can_be_mutable = true,
        }, self.name, location, ctx);
        return .cont;
    }
};
