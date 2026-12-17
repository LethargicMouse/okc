const std = @import("std");

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const fail = @import("fail.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Error = main.Error;
const Module = @import("Module.zig");
const Name = @import("Name.zig");
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;

const Declare = @This();
typ: ?Typ,
expr: Expr,
mutable: bool,

pub const LocNamed = struct {
    name: Name,
    b: Declare,

    pub fn toNamed(self: LocNamed) Named {
        return .{ .name = self.name.b, .b = self.b };
    }

    pub fn check(self: *LocNamed, ctx: Check) Error!void {
        try self.b.check(self.name, ctx);
    }
};

pub const Named = struct {
    name: []const u8,
    b: Declare,

    pub fn withLoc(self: Named, loc: Location) LocNamed {
        return .{ .loc = loc, .b = self };
    }

    pub fn gen(self: Named, ctx: *Codegen) Codegen.Error!void {
        const typ_val = try self.b.expr.gen(ctx);
        const vari = try typ_val.toStack(ctx);
        try ctx.vars.put(ctx.gpa, self.name, vari);
    }
};

pub const Info = struct {
    typ: Typ,
    can_be_mutable: bool,
    mutable: bool,
    mutated: bool = false,

    pub fn reg(
        self: Info,
        name: Name,
        ctx: Check,
    ) Error!void {
        try Item.Info.reg(.{
            .name = name,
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

pub fn check(self: *Declare, name: Name, ctx: Check) Error!void {
    const typ_decl = if (self.typ) |typ| try typ.check(ctx) else .any;
    const info = try self.expr.check(.{ .typ = typ_decl }, ctx);
    const typ = info.typ.unify(typ_decl, self.expr.location, &ctx.s.failer);
    try Info.reg(.{
        .typ = typ,
        .mutable = self.mutable,
        .can_be_mutable = true,
    }, name, ctx);
}

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const declare = try parse(ctx);
    return .{ .location = declare.name.loc, .kind = .{ .declare = declare.toNamed() } };
}

pub fn parse(ctx: Parse) Parse.Error!LocNamed {
    const mutable = switch (ctx.tokens[ctx.s.cursor].lexeme) {
        .varr => true,
        .val => false,
        else => return error.ParseFailed,
    };
    ctx.s.cursor += 1;
    const name = try Name.parse(.loud, ctx);
    const typ = try Parse.maybe(parseTypAnnot, .{}, ctx);
    try Parse.expect(.equ, .loud, ctx);
    const expr = try Expr.parse(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{ .name = name, .b = .{
        .typ = typ,
        .expr = expr,
        .mutable = mutable,
    } };
}

fn parseTypAnnot(ctx: Parse) Parse.Error!Typ {
    try Parse.expect(.colon, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    return typ;
}
