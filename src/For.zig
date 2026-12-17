const std = @import("std");
const ArrayList = std.ArrayList;

const Binary = @import("Binary.zig");
const Block = @import("Block.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const CondBlock = @import("CondBlock.zig");
const Declare = @import("Declare.zig");
const Expr = @import("Expr.zig");
const FieldExpr = @import("FieldExpr.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Name = @import("Name.zig");
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;
const Scope = @import("Scope.zig");
const Stmt = @import("Stmt.zig");
const Subscript = @import("Subscript.zig");
const util = @import("util.zig");
const Val = @import("val.zig").Val;

const For = @This();
pres: []Declare.LocNamed,
ranges: []Cond.Range,
iters: []const Cond.Iter,
slices: []Cond.Slice,
conds: []Expr,
posts: []const Stmt,
body: Block,

const Cond = union(enum) {
    range: Range,
    iter: Iter,
    slice: Slice,
    simple: Expr,

    const Range = struct { name: Name, start: Expr, end: Expr };

    const Iter = struct { name: Name, expr: Expr };

    const Slice = struct { name: Name, expr: Expr };

    fn parse(ctx: Parse) Parse.Error!Cond {
        return Parse.either(.{
            parseRange,
            parseIter,
            parseSlice,
            parseSimple,
        }, ctx);
    }

    fn parseSimple(ctx: Parse) Parse.Error!Cond {
        return .{ .simple = try .parse(.loud, ctx) };
    }

    fn parseRange(ctx: Parse) Parse.Error!Cond {
        const name = try Name.parse(.quiet, ctx);
        try Parse.expect(.colon, .quiet, ctx);
        const start = try Expr.parse(.quiet, ctx);
        try Parse.expect(.dot2, .quiet, ctx);
        return .{ .range = .{ .name = name, .start = start, .end = try Expr.parse(.loud, ctx) } };
    }

    fn parseIter(ctx: Parse) Parse.Error!Cond {
        const name = try Name.parse(.quiet, ctx);
        try Parse.expect(.equ, .quiet, ctx);
        return .{ .iter = .{ .name = name, .expr = try Expr.parse(.loud, ctx) } };
    }

    fn parseSlice(ctx: Parse) Parse.Error!Cond {
        const name = try Name.parse(.quiet, ctx);
        try Parse.expect(.colon, .quiet, ctx);
        return .{ .slice = .{ .name = name, .expr = try Expr.parse(.loud, ctx) } };
    }
};

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.forr, .quiet, ctx);
    const pres = try Parse.sepCollect(Declare.parse, .{}, ctx);
    if (pres.len != 0) {
        try Parse.expect(.semi, .loud, ctx);
    }

    var ranges = ArrayList(Cond.Range).empty;
    defer ranges.deinit(ctx.gpa);

    var iters = ArrayList(Cond.Iter).empty;
    defer iters.deinit(ctx.gpa);

    var slices = ArrayList(Cond.Slice).empty;
    defer slices.deinit(ctx.gpa);

    var conds = ArrayList(Expr).empty;
    defer conds.deinit(ctx.gpa);

    var conds_iter = Parse.sep(Cond.parse, .{}, ctx);
    while (try conds_iter.next()) |any_cond| {
        switch (any_cond) {
            .range => |range| try ranges.append(ctx.gpa, range),
            .iter => |iter| try iters.append(ctx.gpa, iter),
            .slice => |slice| try slices.append(ctx.gpa, slice),
            .simple => |cond| try conds.append(ctx.gpa, cond),
        }
    }

    var posts = ArrayList(Stmt).empty;
    defer posts.deinit(ctx.gpa);

    const body = try Block.parse(ctx);

    return .{
        .location = location,
        .kind = .{ .forr = .{
            .pres = pres,
            .ranges = try ctx.arena.allocator().dupe(Cond.Range, ranges.items),
            .iters = try ctx.arena.allocator().dupe(Cond.Iter, iters.items),
            .slices = try ctx.arena.allocator().dupe(Cond.Slice, slices.items),
            .conds = try ctx.arena.allocator().dupe(Expr, conds.items),
            .posts = try ctx.arena.allocator().dupe(Stmt, posts.items),
            .body = body,
        } },
    };
}

fn parseRangeEnd(ctx: Parse) !Expr {
    try Parse.expect(.dot2, .quiet, ctx);
    return .parse(.loud, ctx);
}

pub fn gen(self: For, ctx: *Codegen) Codegen.Error!void {
    for (self.pres) |decl| {
        try decl.toNamed().gen(ctx);
    }

    for (self.ranges) |range| {
        try Declare.Named.gen(.{
            .name = range.name.b,
            .b = .{ .expr = range.start, .typ = null, .mutable = false },
        }, ctx);
    }

    const ends = try ctx.gpa.alloc(Val.Typed, self.ranges.len);
    defer ctx.gpa.free(ends);

    for (ends, self.ranges) |*end, range| {
        end.* = try range.end.gen(ctx);
    }

    const slices = try ctx.gpa.alloc(Val.Ref, self.slices.len);
    defer ctx.gpa.free(slices);

    for (self.slices, slices) |slice, *target| {
        target.* = try slice.expr.genRef(ctx);
    }

    const irefs = try ctx.gpa.alloc(Val.Ref, self.slices.len);
    defer ctx.gpa.free(irefs);

    for (irefs) |*iref| {
        iref.* = try Val.Typed.toStack(.{
            .typ = .{ .prime = .u64 },
            .b = .{ .int = 0 },
        }, ctx);
    }
    const start_label = ctx.counter.next();
    const cond_label = ctx.counter.next();
    try ctx.uncond(cond_label, start_label);
    for (irefs) |iref| {
        const ival = try iref.loadTypVal(ctx);
        const inew = try Binary.genOnVals(.add, ival.typ, ival.b, .{ .int = 1 }, ctx);
        try Val.Typed.store(.{ .typ = ival.typ, .b = .{ .tmp = inew } }, iref.val, ctx);
    }
    for (self.ranges) |range| {
        const ival = try ctx.vars.get(range.name.b).?.loadTypVal(ctx);
        const inew = try Binary.genOnVals(.add, ival.typ, ival.b, .{ .int = 1 }, ctx);
        try Val.Typed.store(.{
            .typ = ival.typ,
            .b = .{ .tmp = inew },
        }, ctx.vars.get(range.name.b).?.val, ctx);
    }
    try ctx.uncond(cond_label, cond_label);
    const end_label = ctx.counter.next();
    try ctx.loop_ends.append(ctx.gpa, end_label);
    defer _ = ctx.loop_ends.pop();
    for (irefs, slices, self.slices) |iref, slice_ref, slice| {
        const ival = try iref.loadTypVal(ctx);
        const len_field = FieldExpr{
            .expr = slice.expr,
            .vari = .{ .name = "len" },
        };
        const len = try len_field.gen(ctx);
        const next_label = ctx.counter.next();
        const less = try Binary.genOnVals(.les, ival.typ, ival.b, len.b, ctx);
        try ctx.cond(.{ .tmp = less }, next_label, end_label);
        const elem = try Subscript.Llvm.gen(.{ .ref = slice_ref, .index = ival }, ctx);
        try ctx.vars.put(ctx.gpa, slice.name.b, elem);
    }
    for (ends, self.ranges) |end, range| {
        const ival = try ctx.vars.get(range.name.b).?.loadTypVal(ctx);
        const at_end = try Binary.genOnVals(.neq, ival.typ, ival.b, end.b, ctx);
        const next_label = ctx.counter.next();
        try ctx.cond(.{ .tmp = at_end }, next_label, end_label);
    }
    for (self.conds) |cond| {
        const val = try cond.gen(ctx);
        const next_label = ctx.counter.next();
        try ctx.cond(val.b, next_label, end_label);
    }
    try self.body.gen(ctx);
    try ctx.uncond(start_label, end_label);
}

pub fn check(self: *For, ctx: Check) main.Error!Stmt.ControlFlow {
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);

    for (self.pres) |*decl| {
        try decl.check(ctx.inScope(&scope));
    }
    for (self.ranges) |*range| {
        const start = try range.start.check(.{}, ctx);
        const end = try range.end.check(.{}, ctx);
        const typ = start.typ.unify(end.typ, range.end.location, &ctx.s.failer);
        try Declare.Info.reg(.{
            .typ = typ,
            .mutable = false,
            .can_be_mutable = false,
        }, range.name, ctx.inScope(&scope));
    }
    for (self.slices) |*slice| {
        const info = try slice.expr.check(.{}, ctx);
        try Declare.Info.reg(.{
            .typ = Subscript.makeInfo(info, slice.expr.location, &ctx.s.failer).typ,
            .mutable = false,
            .can_be_mutable = false,
        }, slice.name, ctx.inScope(&scope));
    }
    for (self.conds) |*cond| {
        const info = try cond.check(.{}, ctx.inScope(&scope));
        _ = info.typ.unify(.{ .prime = .bool }, cond.location, &ctx.s.failer);
    }
    return self.body.checkLoop(ctx.inScope(&scope));
}
