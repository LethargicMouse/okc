const std = @import("std");

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Item = @import("Item.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");
const Val = @import("val.zig").Val;

typ_hint: ?Typ,
exprs: []Expr,
typ: Typ = .any,

const ArrayExpr = @This();

pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
    const start = Location.get(ctx);
    const mtyp = try Parse.maybe(parseTypHint, .{}, ctx);
    try Parse.expect(.bral, .quiet, ctx);
    const exprs = try Parse.sepCollect(Expr.parse, .{.loud}, ctx);
    if (try Parse.maybe(Parse.expect, .{ .equ, .quiet }, ctx) != null) {
        return Indexed.parseExpr(ctx, start, exprs);
    }
    const end = Location.get(ctx);
    try Parse.expect(.brar, .loud, ctx);
    return .{
        .location = start.combine(end),
        .kind = .{ .array = .{
            .exprs = exprs,
            .typ_hint = mtyp,
        } },
    };
}

fn parseTypHint(ctx: Parse) !Typ {
    try Parse.expect(.les, .quiet, ctx);
    const typ: Typ = try .parse(ctx);
    try Parse.expect(.mor, .loud, ctx);
    return typ;
}

pub fn gen(self: ArrayExpr, ctx: *Codegen) Codegen.Error!Val.Typed {
    var inner_typ = try self.typ.solve(ctx.typUpdate());
    inner_typ = try inner_typ.resolve(ctx.typResolve(ctx.resolve_map));
    var res = Val.Typed{
        .typ = .{ .array = .{
            .typ = try ctx.typ_memo.box(inner_typ, ctx.gpa, ctx.arena),
            .index = .{ .len = self.exprs.len },
        } },
        .b = .undef,
    };
    for (self.exprs, 0..) |expr, i| {
        const typ_val = try expr.gen(ctx);
        try res.genIV(typ_val, i, ctx);
    }
    return res;
}

pub fn genConst(self: ArrayExpr, ctx: *Codegen) Codegen.Error!Typ {
    const typ = Typ{ .array = .{
        .typ = try ctx.typ_memo.box(self.typ, ctx.gpa, ctx.arena),
        .index = .{ .len = self.exprs.len },
    } };
    try ctx.buffer.print(ctx.gpa, "{f} [", .{Typ.LLPrinter{ .typ = typ }});
    if (self.exprs.len != 0) {
        try ctx.buffer.print(ctx.gpa, "\n  ", .{});
        _ = try self.exprs[0].genConst(ctx);
        for (self.exprs[1..]) |expr| {
            try ctx.buffer.print(ctx.gpa, ",\n  ", .{});
            _ = try expr.genConst(ctx);
        }
    }
    try ctx.buffer.print(ctx.gpa, "\n]", .{});
    return typ;
}

pub fn check(self: *ArrayExpr, hint: Typ, ctx: Check) main.Error!Expr.Info {
    var inner_hint: Typ = .any;
    if (self.typ_hint) |typ| {
        const checked = try typ.check(ctx);
        self.typ = checked;
        inner_hint = checked;
    } else if (hint == .array) {
        inner_hint = hint.array.typ.*;
    }
    if (self.exprs.len == 0) {
        return .{
            .typ = .{ .array = .{
                .typ = try ctx.typ_memo.box(.{ .lazy = .from(&self.typ) }, ctx.gpa, ctx.arena),
                .index = .{ .len = 0 },
            } },
            .mutable = true,
        };
    }
    for (self.exprs) |*expr| {
        const info = try expr.check(.{ .typ = inner_hint }, ctx);
        self.typ = info.typ.unify(self.typ, expr.location, &ctx.s.failer);
    }
    return .{
        .typ = .{ .array = .{
            .typ = try ctx.typ_memo.box(self.typ, ctx.gpa, ctx.arena),
            .index = .{ .len = self.exprs.len },
        } },
        .mutable = false,
    };
}

pub const Indexed = struct {
    mtyp: ?Typ,
    assocs: []Assoc,
    typ: Typ = .any,

    pub fn gen(self: Indexed, ctx: *Codegen) Codegen.Error!Val.Typed {
        var res = Val.Typed{
            .typ = try self.typ.solve(ctx.typUpdate()),
            .b = .undef,
        };
        switch (res.typ.array.index) {
            .len => {},
            .enumm => |name| {
                try TypDecl.genNamed(.{ .name = name }, ctx);
                res.typ.array.index =
                    .{ .len = ctx.typ_decls.get(.{ .name = name }).?.variants.count() };
            },
        }
        for (self.assocs) |assoc| {
            const val = try assoc.expr.gen(ctx);
            for (assoc.indices) |index_expr| {
                const index = try index_expr.genInt(ctx);
                try res.genIV(val, index, ctx);
            }
        }
        return res;
    }

    pub fn check(self: *Indexed, hint: Typ, location: Location, ctx: Check) main.Error!Expr.Info {
        var inner_typ: Typ = .any;
        var inner_hint: Typ = .any;
        var index_typ: Typ = .any;
        if (hint == .array) {
            inner_hint = hint.array.typ.*;
            index_typ = hint.array.index.getTyp();
        }
        if (self.mtyp) |typ| {
            inner_typ = typ;
            inner_hint = typ;
        }
        std.debug.assert(self.assocs.len != 0);
        for (self.assocs) |*assoc| {
            for (assoc.indices) |*index| {
                const info = try index.check(.{ .typ = index_typ }, ctx);
                index_typ = info.typ.unify(index_typ, index.location, &ctx.s.failer);
            }
            const info = try assoc.expr.check(.{ .typ = inner_hint }, ctx);
            inner_typ = info.typ.unify(inner_typ, assoc.expr.location, &ctx.s.failer);
        }
        const norm = index_typ.normalise();
        if (norm == .err) {
            return .{ .typ = .err, .mutable = false };
        }
        if (norm == .any) {
            ctx.s.failer.cannotInfer(location, norm);
            return .{ .typ = .err, .mutable = false };
        }
        const name_typ = if (norm == .name) norm.name else {
            ctx.s.failer.fail(location, "array cannot be indexed by `{f}`", .{norm});
            return .{ .typ = .err, .mutable = false };
        };
        self.typ = .{ .array = .{
            .typ = try ctx.typ_memo.box(inner_typ, ctx.gpa, ctx.arena),
            .index = .{ .enumm = name_typ.name },
        } };
        return .{
            .typ = self.typ,
            .mutable = false,
        };
    }

    pub fn parseExpr(ctx: Parse, start: Location, first_indices: []Expr) Parse.Error!Expr {
        const first_expr: Expr = try .parse(.loud, ctx);
        var vec: std.ArrayList(Assoc) = .empty;
        defer vec.deinit(ctx.gpa);
        try vec.append(ctx.gpa, .{
            .indices = first_indices,
            .expr = first_expr,
        });
        const assocs = try Parse.manyTo(&vec, Assoc.parse, .{}, ctx);
        _ = try Parse.maybe(Parse.expect, .{ .comma, .quiet }, ctx);
        const end = Location.get(ctx);
        try Parse.expect(.brar, .loud, ctx);
        return .{
            .location = start.combine(end),
            .kind = .{ .i_array = .{
                .assocs = assocs,
                .mtyp = null,
            } },
        };
    }

    pub const Assoc = struct {
        indices: []Expr,
        expr: Expr,

        pub fn parse(ctx: Parse) Parse.Error!Assoc {
            try Parse.expect(.comma, .quiet, ctx);
            const indices = try Parse.sepCollect(Expr.parse, .{.loud}, ctx);
            if (indices.len == 0) {
                return error.ParseFailed;
            }
            try Parse.expect(.equ, .loud, ctx);
            const expr: Expr = try .parse(.loud, ctx);
            return .{
                .indices = indices,
                .expr = expr,
            };
        }
    };
};
