const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Declare = @import("../Declare.zig");
const Item = @import("../Item.zig");
const main = @import("../main.zig");
const Parse = @import("../Parse.zig");
const Stmt = @import("../Stmt.zig");

declare: Declare,

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    const declare = try Declare.parse(ctx);
    return .{
        .name = declare.name,
        .public = public,
        .location = ctx.s.tmp_location,
        .kind = .{ .constant = .{ .declare = declare.bare } },
    };
}

pub fn genNamed(name: []const u8, ctx: *Codegen) Codegen.Error!void {
    const was = try ctx.generated.getOrPut(.{ .name = name });
    if (was.found_existing) {
        return;
    }
    std.log.debug("gen const `{s}`", .{name});
    const expr = ctx.module.items.get(name).?.constant.declare.expr;
    const buffer = ctx.buffer;
    ctx.buffer = .empty;
    defer {
        ctx.buffer.deinit(ctx.gpa);
        ctx.buffer = buffer;
    }
    try ctx.buffer.print(ctx.gpa, "\n@{s} = private unnamed_addr constant ", .{name});
    const typ = try expr.genConst(ctx);
    try ctx.consts.put(name, typ);
    try ctx.writer.interface.writeAll(ctx.buffer.items);
}

pub fn reg(self: *@This(), ctx: Check) main.Error!Declare.Info {
    const hint_typ = if (self.declare.typ) |typ| typ else .any;
    const typ = try self.declare.expr.checkConst(.{ .typ = hint_typ }, ctx);
    if (self.declare.typ) |typ_decl| {
        _ = typ.unify(typ_decl, self.declare.expr.location, &ctx.s.failer);
    }
    return .{
        .mutable = false,
        .typ = typ,
        .can_be_mutable = true,
    };
}
