const std = @import("std");
const ArrayList = std.ArrayList;
const log = std.log;
const mem = std.mem;
const StringHashMap = std.StringHashMapUnmanaged;

const Assign = @import("Assign.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Item = @import("Item.zig");
const Layout = @import("Layout.zig");
const Module = @import("Module.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Scope = @import("Scope.zig");
const Typ = @import("typ.zig").Typ;
pub const GenInfo = @import("TypDecl/GenInfo.zig");

const TypDecl = @This();
generics: []const Name,
fields: []Field,
variants: []Variant,
fmap: StringHashMap(*Field) = .empty,
vmap: StringHashMap(*Variant) = .empty,

pub const Variant = struct {
    name: Name,
    used: bool = false,

    fn parse(ctx: Parse) Parse.Error!Variant {
        return .{ .name = try .parse(.quiet, ctx) };
    }
};

const GenericsMode = enum { fake, real };

pub fn checkTyped(typ: Typ.Name.Located, gmode: GenericsMode, ctx: Check) Error!Typ {
    log.debug("TypDecl.checkTyped {f}", .{typ.bare});
    const name = if (mem.eql(u8, typ.bare.name, "Self")) Module.getName(ctx) else typ.bare.name;
    const item = try Item.getNamed(name, ctx) orelse {
        ctx.s.failer.notDeclared(typ.location, typ.bare.name, Module.getName(ctx));
        return .err;
    };
    sw: switch (item.kind) {
        .use => {
            if (try Item.getNamed(name, ctx.inModNamed(name))) |inner| {
                item.used = true;
                log.debug("item {s} used", .{name});
                continue :sw inner.kind;
            } else {
                ctx.s.failer.notTyp(.{ .loc = typ.location, .b = typ.bare.name });
                return .err;
            }
        },
        .fun, .ext_fun => {
            ctx.s.failer.notTyp(.{ .loc = typ.location, .b = typ.bare.name });
            return .err;
        },
        .decl => |decl| return decl.vari.getTyp(.{ .loc = typ.location, .b = typ.bare.name }, item, ctx),
        .vari => |vari| return vari.getTyp(.{ .loc = typ.location, .b = typ.bare.name }, item, ctx),
        .typ_alias => |alias| {
            item.used = true;
            return alias.typ;
        },
        .typ_decl => |decl| {
            item.used = true;
            log.debug("item {s} used", .{name});
            if (gmode == .real or typ.bare.generics.len != 0) {
                if (decl.generics.len != typ.bare.generics.len) {
                    ctx.s.failer.wrongCount(
                        typ.location,
                        decl.generics.len,
                        typ.bare.generics.len,
                    );
                }
            }
            return .{ .name = .{ .name = name, .generics = typ.bare.generics } };
        },
    }
}

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    try Parse.expect(.typ, .quiet, ctx);
    const name = try Name.parse(.loud, ctx);
    const generics = try Parse.maybe(Item.parseGenerics, .{}, ctx) orelse &.{};
    try Parse.expect(.curl, .loud, ctx);
    const fields = try Parse.sepCollect(Field.parse, .{}, ctx);
    var variants: []Variant = &.{};
    const prev = ctx.tokens[ctx.s.cursor - 1].lexeme;
    if (prev == .comma or prev == .curl) {
        variants = try Parse.sepCollect(Variant.parse, .{}, ctx);
    }
    try Parse.expect(.curr, .loud, ctx);
    return .{
        .name = name,
        .public = public,
        .used = public,
        .kind = .{ .typ_decl = .{ .generics = generics, .fields = fields, .variants = variants } },
    };
}

pub fn genSlice(ctx: *Codegen) Codegen.Error!void {
    try ctx.writer.interface.writeAll("\n%\"[]\" = type { ptr, i64 }");
}

pub fn genNamed(name_typ: Typ.Name, ctx: *Codegen) Codegen.Error!void {
    log.debug("gen typ decl `{f}` in mod `{s}`", .{ name_typ, ok.mods.items[ctx.mod_id].name });
    switch (Item.getTopNamed(name_typ.name, ctx.mod_id).?.kind) {
        .typ_decl => |decl| try decl.gen(name_typ, ctx),
        .use => {
            const id = ok.mods_map.get(name_typ.name).?;
            try Item.getTopNamed(name_typ.name, id).?.kind.typ_decl.gen(name_typ, ctx);
        },
        else => unreachable,
    }
}

pub fn gen(self: TypDecl, name: Typ.Name, ctx: *Codegen) Codegen.Error!void {
    const was = try ctx.generated.getOrPut(ok.gpa, name);
    if (was.found_existing) {
        return;
    }

    var buffer: ArrayList(u8) = .empty;
    defer buffer.deinit(ok.gpa);

    var fields = StringHashMap(Field.GenInfo).empty;
    errdefer fields.deinit(ok.gpa);

    var variants = StringHashMap(usize).empty;
    errdefer variants.deinit(ok.gpa);

    var default_fields_vec = ArrayList(Field.DefaultedGenInfo).empty;
    errdefer default_fields_vec.deinit(ok.gpa);

    var map = StringHashMap(Typ).empty;
    defer map.deinit(ok.gpa);

    for (self.generics, name.generics) |generic, g_typ| {
        try map.put(ok.gpa, generic.b, g_typ);
    }

    var struct_layout = Layout{ .size = 0, .alig = 1 };

    const field_typs = try ok.gpa.alloc(Typ, self.fields.len + @intFromBool(self.variants.len != 0));
    defer ok.gpa.free(field_typs);

    var field_typs_to_init = field_typs;
    if (self.variants.len != 0) {
        field_typs[0] = .{ .prime = .u32 };
        field_typs_to_init = field_typs[1..];

        for (self.variants, 0..) |variant, i| {
            try variants.put(ok.gpa, variant.name.b, i);
        }
    }

    for (field_typs_to_init, self.fields, 0..) |*f_typ, field, i| {
        f_typ.* = try field.typ.resolve(map);
        const layout = try f_typ.getLayout(ctx);
        struct_layout.add(layout);
        try fields.put(ok.gpa, field.name.b, .{ .typ = f_typ.*, .index = i });
        if (field.default) |expr| {
            try default_fields_vec.append(ok.gpa, .{
                .expr = expr,
                .typ = f_typ.*,
                .index = i,
            });
        }
    }

    try buffer.print(ok.gpa, "\n%\"{f}\" = type {{", .{name});

    if (field_typs.len != 0) {
        try buffer.print(ok.gpa, "\n  {f}", .{Typ.LLPrinter{ .typ = field_typs[0] }});
        for (field_typs[1..]) |f_typ| {
            try buffer.print(ok.gpa, ",\n  {f}", .{Typ.LLPrinter{ .typ = f_typ }});
        }
    }

    try ctx.writer.interface.print("{s}\n}}", .{buffer.items});

    try ctx.typ_decls.put(ok.gpa, name, .{
        .fields = fields,
        .variants = variants,
        .default_fields = try default_fields_vec.toOwnedSlice(ok.gpa),
        .layout = struct_layout,
    });
}

pub fn check(self: *TypDecl, public: bool, ctx: Check) Error!void {
    var scope = Scope.init(ctx.scope);
    defer scope.deinit(ctx);
    try Item.regGenerics(self.generics, null, ctx.inScope(&scope));
    for (self.fields) |*field| {
        field.typ = try field.typ.check(ctx.inScope(&scope));
        field.used = public or field.name.b[0] == '_';
        if (field.default) |*expr| {
            const expr_typ = try expr.checkComptime(.{ .typ = field.typ }, ctx.inScope(&scope));
            _ = expr_typ.unify(field.typ, expr.location, &ctx.s.failer);
        }
        if (self.fmap.get(field.name.b)) |prev| {
            ctx.s.failer.alreadyDeclared(field.name, prev.name.loc);
            continue;
        }
        try self.fmap.put(ok.gpa, field.name.b, field);
    }
    for (self.variants) |*variant| {
        if (self.vmap.get(variant.name.b)) |prev| {
            ctx.s.failer.alreadyDeclared(variant.name, prev.name.loc);
            continue;
        }
        try self.vmap.put(ok.gpa, variant.name.b, variant);
    }
}

pub const Field = struct {
    name: Name,
    typ: Typ,
    default: ?Expr,
    used: bool = false,

    pub fn parse(ctx: Parse) Parse.Error!Field {
        const name = try Name.parse(.loud, ctx);
        try Parse.expect(.colon, .loud, ctx);
        const typ: Typ = try .parse(ctx);
        const default = try Parse.maybe(Assign.parsePostfix, .{}, ctx);
        return .{
            .name = name,
            .typ = typ,
            .default = default,
        };
    }

    pub const DefaultedGenInfo = struct {
        index: usize,
        typ: Typ,
        expr: Expr,
    };

    pub const GenInfo = struct {
        index: usize,
        typ: Typ,

        pub fn get(typ: Typ, name: []const u8, ctx: *Codegen) Codegen.Error!Field.GenInfo {
            log.debug("get field `{s}` of `{f}`", .{ name, typ });
            if (typ == .name) {
                try TypDecl.genNamed(typ.name, ctx);
                return ctx.typ_decls.get(typ.name).?.fields.get(name).?;
            } else if (mem.eql(u8, name, "ptr")) {
                return .{
                    .typ = .{ .slice = .{
                        .typ = typ.slice.typ,
                        .mutable = typ.slice.mutable,
                        .sized = false,
                    } },
                    .index = 0,
                };
            } else {
                return .{
                    .typ = .{ .prime = .u64 },
                    .index = 1,
                };
            }
        }
    };
};

pub fn deinit(self: *TypDecl) void {
    self.fmap.deinit(ok.gpa);
    self.vmap.deinit(ok.gpa);
}

pub fn checkUsage(self: TypDecl, ctx: Check) void {
    for (self.fields) |field| {
        if (!field.used) ctx.s.failer.unused(field.name);
    }
}
