const std = @import("std");
const log = std.log;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;
const Var = @import("Var.zig");

const Declare = @This();
vari: Var,
expr: Expr,

pub const LocNamed = struct {
    name: Name,
    b: Declare,

    pub fn toNamed(self: LocNamed) Named {
        return .{ .name = self.name.b, .b = self.b };
    }

    pub fn check(self: *LocNamed, ctx: Check) Error!void {
        try self.b.checkAndReg(self.name, ctx);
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
        const ref = try typ_val.toStack(ctx);
        try ctx.vars.put(ok.gpa, self.name, ref);
    }
};

fn check(self: *Declare, ctx: Check) Error!void {
    self.vari.typ = try self.vari.typ.check(ctx);
    const info = try self.expr.check(.{ .typ = self.vari.typ }, ctx);
    self.vari.typ = info.typ.unify(self.vari.typ, self.expr.location, &ctx.s.failer);
}

pub fn checkAndReg(self: *Declare, name: Name, ctx: Check) Error!void {
    log.debug("Declare.checkAndReg {s}: {f}", .{ name.b, self.vari.typ });
    try self.check(ctx);
    try self.vari.reg(name, ctx);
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
    const typ = try Parse.maybe(parseTypAnnot, .{}, ctx) orelse Typ.any;
    try Parse.expect(.equ, .loud, ctx);
    const expr = try Expr.parse(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    return .{ .name = name, .b = .{ .vari = .{ .typ = typ, .mutable = mutable }, .expr = expr } };
}

fn parseTypAnnot(ctx: Parse) Parse.Error!Typ {
    try Parse.expect(.colon, .loud, ctx);
    const typ: Typ = try .parse(ctx);
    return typ;
}

pub fn checkTop(self: *Declare, ctx: Check) Error!void {
    try self.check(ctx);
    self.expr.ensureComptime(&ctx.s.failer);
}

pub fn genTopNamed(name: []const u8, ctx: *Codegen) Codegen.Error!*Item {
    const item = Item.getTopNamed(name, ctx.mod_id).?;
    const was = try ctx.generated.getOrPut(ok.gpa, .{
        .item = item,
        .mod_id = ctx.mod_id,
        .generics = &.{},
    });
    if (was.found_existing) return item;
    log.debug("gen const `{s}`", .{name});
    const expr = item.kind.decl.expr;
    const buffer = ctx.buffer;
    ctx.buffer = .empty;
    defer {
        ctx.buffer.deinit(ok.gpa);
        ctx.buffer = buffer;
    }
    try ctx.buffer.print(
        ok.gpa,
        "\n@\"{f}.{s}\" = private unnamed_addr constant ",
        .{ ok.mods.items[ctx.mod_id].displayPath(), name },
    );
    const typ = try expr.genConst(ctx);
    try ctx.consts.put(ok.gpa, name, typ);
    try ctx.writer.interface.writeAll(ctx.buffer.items);
    return item;
}
