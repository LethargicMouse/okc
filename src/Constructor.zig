const std = @import("std");
const assert = std.debug.assert;
const StringHashMap = std.StringHashMapUnmanaged;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");
const Val = @import("val.zig").Val;

fields: []Field,
typ: Typ = .any,

const Constructor = @This();

pub const Field = struct {
    name: []const u8,
    expr: Expr,
    location: Location,

    pub fn parse(ctx: Parse) Parse.Error!Field {
        const location = Location.get(ctx);
        const name = try Parse.parseName(.loud, ctx);
        try Parse.expect(.equ, .loud, ctx);
        const expr: Expr = try .parse(.loud, ctx);
        return .{
            .name = name,
            .expr = expr,
            .location = location,
        };
    }

    pub fn check(
        self: *Field,
        constr_typ: Typ,
        decl: TypDecl,
        map: StringHashMap(Typ),
        ctx: Check,
    ) Error!void {
        const id = decl.fmap.get(self.name) orelse {
            ctx.s.failer.noField(self.location, self.name, constr_typ);
            return;
        };
        const decl_typ = try decl.fields[id].typ.resolve(map);
        const info = try self.expr.check(.{ .typ = decl_typ }, ctx);
        _ = info.typ.unify(decl_typ, self.expr.location, &ctx.s.failer);
    }
};

pub const Named = struct {
    bare: Constructor,
    name: []const u8,

    pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
        const location = Location.get(ctx);
        const name = try Parse.parseName(.quiet, ctx);
        const fields = try Constructor.parseBody(ctx);
        return .{
            .location = location,
            .kind = .{ .named_constr = .{
                .name = name,
                .bare = .{ .fields = fields },
            } },
        };
    }

    pub fn check(self: *Named, loc: Location, ctx: Check) Error!Expr.Info {
        return self.bare.typed(try TypDecl.checkTyped(.{
            .name = .{ .loc = loc, .b = self.name },
            .generics = &.{},
        }, .fake, ctx)).check(loc, ctx);
    }
};

const Typed = struct {
    bare: *Constructor,
    typ: Typ,

    pub fn check(self: Typed, loc: Location, ctx: Check) Error!Expr.Info {
        std.log.debug("check struct expr of `{f}`", .{self.typ});
        const err = Expr.Info{
            .typ = .err,
            .mutable = false,
        };
        const idtyp = if (self.typ == .id) self.typ.id else {
            ctx.s.failer.notCompound(loc, self.typ);
            return err;
        };
        idtyp.item.used = true;
        const decl = if (idtyp.item.kind == .typ_decl) idtyp.item.kind.typ_decl else {
            ctx.s.failer.notCompound(loc, self.typ);
            return err;
        };
        const generics = try ok.arena.allocator().alloc(Typ, decl.generics.len);
        if (idtyp.generics.len == 0) {
            @memset(generics, .any);
        } else @memcpy(generics, idtyp.generics);

        var resolve_map = StringHashMap(Typ).empty;
        defer resolve_map.deinit(ok.gpa);
        for (decl.generics, generics) |generic, *typ| {
            try resolve_map.put(ok.gpa, generic.b, .{ .lazy = .from(typ) });
        }
        for (self.bare.fields) |*field| {
            try field.check(self.typ, decl, resolve_map, ctx);
        }
        for (decl.fields) |fdecl| {
            if (fdecl.default != null) continue;
            var not_init = true;
            for (self.bare.fields) |field| {
                if (std.mem.eql(u8, fdecl.name.b, field.name)) {
                    not_init = false;
                    break;
                }
            }
            if (not_init) ctx.s.failer.notInit(loc, fdecl.name.b, idtyp.item.name.b);
        }
        self.bare.typ = .{ .id = .{
            .mod_id = idtyp.mod_id,
            .item = idtyp.item,
            .generics = try ctx.typ_memo.save(generics),
        } };
        return .{
            .typ = self.bare.typ,
            .mutable = false,
        };
    }
};

pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
    const location = Location.get(ctx);
    try Parse.expect(.dot, .quiet, ctx);
    const fields = try Constructor.parseBody(ctx);
    return .{
        .location = location,
        .kind = .{ .constr = .{ .fields = fields } },
    };
}

pub fn parseBody(ctx: Parse) Parse.Error![]Field {
    try Parse.expect(.curl, .quiet, ctx);
    const fields = try Parse.sepCollect(Field.parse, .{}, ctx);
    try Parse.expect(.curr, .loud, ctx);
    return fields;
}

pub fn gen(self: Constructor, ctx: *Codegen) Codegen.Error!Val.Typed {
    std.log.debug("gen expr struct of type `{f}`", .{self.typ});
    var typ = try self.typ.solve();
    typ = try typ.resolve(ctx.resolve_map);
    if (typ == .id) {
        try TypDecl.genById(typ.id, ctx);
    }
    var res = Val.Typed{
        .typ = typ,
        .b = .undef,
    };
    if (typ == .id) {
        const decl = ctx.typ_decls.get(typ.id).?;
        for (decl.b.fields, decl.field_ids) |field, id| {
            if (field.default) |expr| {
                var typ_val = try expr.gen(ctx);
                if (decl.field_typs[id] == .slice and typ_val.typ == .ptr) {
                    typ_val = try typ_val.b.castArrayToSlice(typ_val.typ.ptr.typ.array, ctx);
                }
                try res.genIV(typ_val, id, ctx);
            }
        }
    }
    for (self.fields) |field| {
        var typ_val = try field.expr.gen(ctx);
        const info = try TypDecl.Field.Mono.get(typ, field.name, ctx);
        if (info.typ == .slice and typ_val.typ == .ptr) {
            typ_val = try typ_val.b.castArrayToSlice(typ_val.typ.ptr.typ.array, ctx);
        }
        try res.genIV(typ_val, info.id, ctx);
    }
    return res;
}

pub fn genConst(self: Constructor, ctx: *Codegen) Codegen.Error!Typ {
    if (self.typ == .id) try TypDecl.genById(self.typ.id, ctx);
    try ctx.buffer.print(ok.gpa, "{f} {{", .{Typ.LLPrinter{ .typ = self.typ }});
    var fields: []Expr = &.{};
    defer ok.gpa.free(fields);
    if (self.typ == .id) {
        const decl = ctx.typ_decls.get(self.typ.id).?;
        assert(decl.b.variants.len == 0);
        fields = try ok.gpa.alloc(Expr, decl.field_typs.len);
        for (decl.b.fields, decl.field_ids) |field, id| {
            if (field.default) |expr| fields[id] = expr;
        }
    } else fields = try ok.gpa.alloc(Expr, self.fields.len);
    for (self.fields) |field| {
        const info = try TypDecl.Field.Mono.get(self.typ, field.name, ctx);
        fields[info.id] = field.expr;
    }
    if (fields.len != 0) {
        try ctx.buffer.print(ok.gpa, "\n  ", .{});
        _ = try fields[0].genConst(ctx);
        for (fields[1..]) |expr| {
            try ctx.buffer.print(ok.gpa, ",\n  ", .{});
            _ = try expr.genConst(ctx);
        }
    }

    try ctx.buffer.print(ok.gpa, "\n}}", .{});
    return self.typ;
}

pub fn check(
    self: *Constructor,
    location: Location,
    hint: Typ,
    ctx: Check,
) Error!Expr.Info {
    const err = Expr.Info{
        .typ = .err,
        .mutable = false,
    };
    switch (hint) {
        .named => unreachable,
        .id => |name| return self.typed(.{ .id = name }).check(location, ctx),
        .slice => |slice| return self.checkSlice(slice, location, ctx),
        .err => return err,
        .lazy => unreachable,
        else => {
            ctx.s.failer.cannotInfer(location, .any);
            for (self.fields) |*field| {
                _ = try field.expr.check(.{}, ctx);
            }
            return err;
        },
    }
}

pub fn typed(self: *Constructor, typ: Typ) Typed {
    return .{ .bare = self, .typ = typ };
}

fn checkSlice(self: *Constructor, slice: Typ.Slice, loc: Location, ctx: Check) !Expr.Info {
    var was_ptr: ?*const Typ = null;
    var was_len = false;
    for (self.fields) |*field| {
        if (std.mem.eql(u8, field.name, "ptr")) {
            if (was_ptr) |_| {
                ctx.s.failer.newFieldSecond(field.location, field.name);
            }
            const expected = Typ{ .slice = .{
                .typ = slice.typ,
                .mutable = slice.mutable,
                .sized = false,
            } };
            const info = try field.expr.check(.{ .typ = expected }, ctx);
            const typ = info.typ.unify(expected, field.expr.location, &ctx.s.failer);
            was_ptr = if (typ == .slice)
                typ.slice.typ
            else
                try ctx.typ_memo.box(.err);
        } else if (std.mem.eql(u8, field.name, "len")) {
            if (was_len) {
                ctx.s.failer.newFieldSecond(field.location, field.name);
            }
            const info = try field.expr.check(.{ .typ = .{ .prime = .u64 } }, ctx);
            _ = info.typ.unify(.{ .prime = .u64 }, field.expr.location, &ctx.s.failer);
            was_len = true;
        }
    }

    if (!was_len) ctx.s.failer.notInit(loc, "len", "[]");
    if (was_ptr == null) ctx.s.failer.notInit(loc, "ptr", "[]");

    self.typ = Typ{ .slice = .{
        .typ = was_ptr.?,
        .sized = true,
        .mutable = slice.mutable,
    } };
    return .{
        .typ = self.typ,
        .mutable = false,
    };
}
