const std = @import("std");
const log = std.log;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Declare = @import("Declare.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;

const Var = @This();
typ: Typ,
can_be_mutable: bool = true,
mutable: bool,
mutated: bool = false,

pub fn reg(
    self: Var,
    name: Name,
    ctx: Check,
) Error!void {
    try Item.reg(.{
        .name = name,
        .kind = .{ .vari = self },
        .public = false,
        .used = false,
    }, ctx);
}

pub fn getTyp(self: Var, name: Name, item: *Item, ctx: Check) Typ {
    if (self.typ == .typ) {
        item.used = true;
        log.debug("item {s} used", .{item.name.b});
        return .{ .generic = item.name.b };
    }
    ctx.s.failer.notTyp(name);
    return .err;
}

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    const declare = try Declare.parse(ctx);
    return .{
        .name = declare.name,
        .public = public,
        .used = public,
        .kind = .{ .decl = declare.b },
    };
}

pub fn genNamed(name: []const u8, ctx: *Codegen) Codegen.Error!void {
    const was = try ctx.generated.getOrPut(ok.gpa, .{ .name = name });
    if (was.found_existing) {
        return;
    }
    log.debug("gen const `{s}`", .{name});
    const expr = Item.getTopNamed(name, ctx.mod_id).?.kind.decl.expr;
    const buffer = ctx.buffer;
    ctx.buffer = .empty;
    defer {
        ctx.buffer.deinit(ok.gpa);
        ctx.buffer = buffer;
    }
    try ctx.buffer.print(ok.gpa, "\n@{s} = private unnamed_addr constant ", .{name});
    const typ = try expr.genConst(ctx);
    try ctx.consts.put(ok.gpa, name, typ);
    try ctx.writer.interface.writeAll(ctx.buffer.items);
}

pub fn checkUsage(self: Var, location: Location, ctx: Check) void {
    if (self.mutable and !self.mutated) {
        ctx.s.failer.fail(location, "variable is never mutated", .{});
        log.info("remove `mut` before name\n", .{});
    }
}
