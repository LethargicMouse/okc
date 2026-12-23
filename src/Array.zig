const std = @import("std");
const Writer = std.Io.Writer;
const Wyhash = std.hash.Wyhash;
const mem = std.mem;
const assert = std.debug.assert;
const ArrayList = std.ArrayList;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const TypDecl = @import("TypDecl.zig");
const util = @import("util.zig");
const Val = @import("val.zig").Val;

const Array = @This();
typ_hint: ?ok.Typ,
exprs: []Expr,
typ: ok.Typ = .any,

pub const Typ = struct {
    index: Index,
    typ: *const ok.Typ,

    pub fn getLen(self: Typ, ctx: *Codegen) Codegen.Error!u64 {
        switch (self.index) {
            .len => |len| return len,
            .enumm => |typ| {
                try TypDecl.genById(typ.id, ctx);
                return ctx.typ_decls.get(typ.id).?.b.variants.len;
            },
        }
    }

    pub fn eql(a: Typ, b: Typ) bool {
        return a.index.eql(b.index) and a.typ == b.typ;
    }

    pub fn hashIn(self: Typ, hasher: *Wyhash) void {
        hasher.update(mem.asBytes(&self));
    }

    pub fn format(self: Typ, writer: *Writer) Writer.Error!void {
        try writer.print("[{f}]{f}", .{ self.index, self.typ });
    }
};

pub const Index = union(enum) {
    enumm: *const ok.Typ,
    len: u64,

    pub fn getTyp(self: Index) ok.Typ {
        return switch (self) {
            .len => .{ .prime = .u64 },
            .enumm => |typ| typ.*,
        };
    }

    pub fn eql(self: Index, other: Index) bool {
        return switch (self) {
            .len => |len| other == .len and other.len == len,
            .enumm => |enumm| other == .enumm and enumm == other.enumm,
        };
    }

    pub fn parse(ctx: Parse) Parse.Error!Index {
        return Parse.either(.{ parseLen, parseEnumm }, ctx);
    }

    fn parseLen(ctx: Parse) Parse.Error!Index {
        const len = try ctx.parseInt();
        return .{ .len = len };
    }

    fn parseEnumm(ctx: Parse) Parse.Error!Index {
        const name = try Name.parse(.quiet, ctx);
        return .{ .enumm = try util.box(ok.Typ{ .named = .{
            .name = name,
            .generics = &.{},
        } }, ok.arena.allocator()) };
    }

    pub fn format(self: Index, writer: *Writer) Writer.Error!void {
        switch (self) {
            .len => |len| try writer.print("{}", .{len}),
            .enumm => |enumm| try writer.print("{f}", .{enumm}),
        }
    }
};

pub fn parseTyp(ctx: Parse) Parse.Error!ok.Typ {
    try Parse.expect(.bral, .quiet, ctx);
    const index: Index = try .parse(ctx);
    try Parse.expect(.brar, .loud, ctx);
    const typ = try Parse.maybe(ok.Typ.parse, .{}, ctx) orelse .any;
    const ptr = try util.box(typ, ok.arena.allocator());
    return .{ .array = .{
        .index = index,
        .typ = ptr,
    } };
}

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

fn parseTypHint(ctx: Parse) !ok.Typ {
    try Parse.expect(.les, .quiet, ctx);
    const typ: ok.Typ = try .parse(ctx);
    try Parse.expect(.mor, .loud, ctx);
    return typ;
}

pub fn gen(self: Array, ctx: *Codegen) Codegen.Error!Val.Typed {
    var inner_typ = try self.typ.solve();
    inner_typ = try inner_typ.resolve(ctx.resolve_map);
    var res = Val.Typed{
        .typ = .{ .array = .{
            .typ = try inner_typ.box(),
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

pub fn genConst(self: Array, ctx: *Codegen) Codegen.Error!ok.Typ {
    const typ = ok.Typ{ .array = .{
        .typ = try self.typ.box(),
        .index = .{ .len = self.exprs.len },
    } };
    try ctx.buffer.print(ok.gpa, "{f} [", .{ok.Typ.LLPrinter{ .typ = typ }});
    if (self.exprs.len != 0) {
        try ctx.buffer.print(ok.gpa, "\n  ", .{});
        _ = try self.exprs[0].genConst(ctx);
        for (self.exprs[1..]) |expr| {
            try ctx.buffer.print(ok.gpa, ",\n  ", .{});
            _ = try expr.genConst(ctx);
        }
    }
    try ctx.buffer.print(ok.gpa, "\n]", .{});
    return typ;
}

pub fn check(self: *Array, hint: ok.Typ, ctx: Check) Error!Expr.Info {
    var inner_hint: ok.Typ = .any;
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
                .typ = try ok.Typ.box(.{ .lazy = .from(&self.typ) }),
                .index = .{ .len = 0 },
            } },
            .mutable = true,
        };
    }
    for (self.exprs) |*expr| {
        const info = try expr.check(.{ .typ = inner_hint }, ctx);
        self.typ = info.typ.unify(self.typ, expr.location, &ctx.s.failer);
    }
    return .{ .typ = .{ .array = .{
        .typ = try self.typ.box(),
        .index = .{ .len = self.exprs.len },
    } }, .mutable = false };
}

pub const Indexed = struct {
    mtyp: ?ok.Typ,
    assocs: []Assoc,
    typ: ok.Typ = .any,

    pub fn gen(self: Indexed, ctx: *Codegen) Codegen.Error!Val.Typed {
        var res = Val.Typed{
            .typ = try self.typ.solve(),
            .b = .undef,
        };
        switch (res.typ.array.index) {
            .len => {},
            .enumm => |typ| {
                try TypDecl.genById(typ.id, ctx);
                res.typ.array.index =
                    .{ .len = ctx.typ_decls.get(typ.id).?.b.variants.len };
            },
        }
        for (self.assocs) |assoc| {
            const val = try assoc.expr.gen(ctx);
            for (assoc.indices) |index_expr| {
                const index = try index_expr.getTag(ctx);
                try res.genIV(val, index, ctx);
            }
        }
        return res;
    }

    pub fn check(self: *Indexed, hint: ok.Typ, location: Location, ctx: Check) Error!Expr.Info {
        var inner_typ: ok.Typ = .any;
        var inner_hint: ok.Typ = .any;
        var index_typ: ok.Typ = .any;
        if (hint == .array) {
            inner_hint = hint.array.typ.*;
            index_typ = hint.array.index.getTyp();
        }
        if (self.mtyp) |typ| {
            inner_typ = typ;
            inner_hint = typ;
        }
        assert(self.assocs.len != 0);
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
        if (norm != .id) {
            ctx.s.failer.fail(location, "array cannot be indexed by `{f}`", .{norm});
            return .{ .typ = .err, .mutable = false };
        }
        self.typ = .{ .array = .{
            .typ = try inner_typ.box(),
            .index = .{ .enumm = try index_typ.box() },
        } };
        return .{
            .typ = self.typ,
            .mutable = false,
        };
    }

    pub fn parseExpr(ctx: Parse, start: Location, first_indices: []Expr) Parse.Error!Expr {
        const first_expr: Expr = try .parse(.loud, ctx);
        var vec: ArrayList(Assoc) = .empty;
        defer vec.deinit(ok.gpa);
        try vec.append(ok.gpa, .{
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
