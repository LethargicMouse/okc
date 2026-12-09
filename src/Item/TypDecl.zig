const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Item = @import("../Item.zig");
const Layout = @import("../Layout.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Scope = @import("../Scope.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
pub const GenInfo = @import("TypDecl/GenInfo.zig");
pub const Info = @import("TypDecl/Info.zig");
pub const Variant = @import("TypDecl/Variant.zig");

generics: []const Item.Generic,
fields: []Field,
variants: []const Variant,

const TypDecl = @This();

pub fn checkTyped(typ: Typ.Name.Located, ctx: Check) main.Error!?Typ {
    std.log.debug("TypDecl.checkTyped {f}", .{typ.bare});
    const name = if (std.mem.eql(u8, typ.bare.name, "Self"))
        Module.getName(ctx)
    else
        typ.bare.name;
    const item = try Item.Info.getNamed(name, ctx) orelse {
        ctx.s.failer.notDeclared(typ.location, typ.bare.name, Module.getName(ctx));
        return .err;
    };
    sw: switch (item.kind) {
        .module => {
            if (try Item.Info.getNamed(name, ctx.inModNamed(name))) |inner| {
                item.used = true;
                std.log.debug("item {s} used", .{name});
                continue :sw inner.kind;
            } else {
                ctx.s.failer.notTyp(typ.location, typ.bare.name);
                return .err;
            }
        },
        .fun => {
            ctx.s.failer.notTyp(typ.location, typ.bare.name);
            return .err;
        },
        .vari => |vari| {
            if (vari.typ == .typ) {
                item.used = true;
                std.log.debug("item {s} used", .{name});
                return .{ .name = .{ .name = name } };
            }
            ctx.s.failer.notTyp(typ.location, typ.bare.name);
            return .err;
        },
        .alias => |alias| {
            item.used = true;
            return alias.typ;
        },
        .typ_decl => |decl| {
            item.used = true;
            std.log.debug("item {s} used", .{name});
            if (decl.generics.len != typ.bare.generics.len) {
                ctx.s.failer.wrongCount(typ.location, decl.generics.len, typ.bare.generics.len);
            }
            if (std.mem.eql(u8, typ.bare.name, "Self")) {
                return .{ .name = .{ .name = Module.getName(ctx), .generics = typ.bare.generics } };
            } else {
                return null;
            }
        },
    }
}

pub fn parseItem(ctx: *Parser) Parser.Error!Item {
    var public = false;
    if (try ctx.maybe(Parser.expect, .{ .pubb, .quiet }) != null) public = true;
    try ctx.expect(.typ, .quiet);
    const location = Location.get(ctx);
    const name = try ctx.parseName(.loud);
    const generics = try ctx.maybe(Item.parseGenerics, .{}) orelse &.{};
    try ctx.expect(.curl, .loud);
    const fields = try ctx.sep(Field.parse, .{});
    var variants: []const Variant = &.{};
    const prev = ctx.tokens[ctx.cursor - 1].lexeme;
    if (prev == .comma or prev == .curl) {
        variants = try ctx.sep(Variant.parse, .{});
    }
    try ctx.expect(.curr, .loud);
    return .{
        .name = name,
        .public = public,
        .location = location,
        .kind = .{ .typ_decl = .{
            .generics = generics,
            .fields = fields,
            .variants = variants,
        } },
    };
}

pub fn genSlice(ctx: *Codegen) Codegen.Error!void {
    try ctx.writer.interface.writeAll("\n%\"[]\" = type { ptr, i64 }");
}

pub fn genNamed(name_typ: Typ.Name, ctx: *Codegen) Codegen.Error!void {
    std.log.debug("gen typ decl `{f}` in mod `{s}`", .{ name_typ, ctx.module.name });
    const item = ctx.module.items.get(name_typ.name).?;
    switch (item) {
        .typ_decl => |decl| try decl.gen(name_typ, ctx),
        .use => {
            const module: *Module.GenInfo = try .get(name_typ.name, ctx);
            try module.items.get(name_typ.name).?.typ_decl.gen(name_typ, ctx);
        },
        else => unreachable,
    }
}

pub fn gen(self: TypDecl, name: Typ.Name, ctx: *Codegen) Codegen.Error!void {
    const was = try ctx.generated.getOrPut(name);
    if (was.found_existing) {
        return;
    }
    var buffer: std.ArrayList(u8) = .empty;
    defer buffer.deinit(ctx.gpa);
    var fields: std.StringHashMap(Field.GenInfo) = .init(ctx.gpa);
    errdefer fields.deinit();
    var variants: std.StringHashMap(usize) = .init(ctx.gpa);
    errdefer variants.deinit();
    var default_fields_vec: std.ArrayList(Field.DefaultedGenInfo) = .empty;
    errdefer default_fields_vec.deinit(ctx.gpa);
    var resolve_map: std.StringHashMap(Typ) = .init(ctx.gpa);
    defer resolve_map.deinit();
    for (self.generics, name.generics) |generic, g_typ| {
        try resolve_map.put(generic.name, g_typ);
    }
    var struct_layout = Layout{ .size = 0, .alig = 1 };
    const field_typs = try ctx.gpa.alloc(Typ, self.fields.len + @intFromBool(self.variants.len != 0));
    defer ctx.gpa.free(field_typs);
    var field_typs_to_init = field_typs;
    if (self.variants.len != 0) {
        field_typs[0] = .{ .prime = .u32 };
        field_typs_to_init = field_typs[1..];
        for (self.variants, 0..) |variant, i| {
            try variants.put(variant.name, i);
        }
    }
    for (field_typs_to_init, self.fields, 0..) |*f_typ, field, i| {
        f_typ.* = try field.typ.resolve(ctx.typResolve(resolve_map));
        const layout = try f_typ.getLayout(ctx);
        struct_layout.add(layout);
        try fields.put(field.name, .{
            .typ = f_typ.*,
            .index = i,
        });
        if (field.default) |expr| {
            try default_fields_vec.append(ctx.gpa, .{
                .expr = expr,
                .typ = f_typ.*,
                .index = i,
            });
        }
    }
    try buffer.print(ctx.gpa, "\n%\"{f}\" = type {{", .{name});
    if (field_typs.len != 0) {
        try buffer.print(ctx.gpa, "\n  {f}", .{Typ.LLPrinter{ .typ = field_typs[0] }});
        for (field_typs[1..]) |f_typ| {
            try buffer.print(ctx.gpa, ",\n  {f}", .{Typ.LLPrinter{ .typ = f_typ }});
        }
    }
    try ctx.writer.interface.print("{s}\n}}", .{buffer.items});
    try ctx.typ_decls.put(name, .{
        .fields = fields,
        .variants = variants,
        .default_fields = try default_fields_vec.toOwnedSlice(ctx.gpa),
        .layout = struct_layout,
    });
}

pub fn makeInfo(self: TypDecl, public: bool, ctx: Check) main.Error!Info {
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);
    try Item.regGenerics(self.generics, null, ctx.inScope(&scope));
    var res = Info{
        .generics = self.generics,
        .fields = .init(ctx.gpa),
        .variants = .init(ctx.gpa),
    };
    for (self.fields) |*field| {
        field.typ = try field.typ.check(ctx.inScope(&scope));
        var defaulted = false;
        if (field.default) |*expr| {
            const expr_typ = try expr.checkConst(.{ .typ = field.typ }, ctx.inScope(&scope));
            _ = expr_typ.unify(field.typ, expr.location, &ctx.s.failer);
            defaulted = true;
        }
        if (res.fields.get(field.name)) |prev| {
            ctx.s.failer.alreadyDeclared(field.location, field.name, prev.location);
            continue;
        }
        try res.fields.put(field.name, .{
            .location = field.location,
            .typ = field.typ,
            .defaulted = defaulted,
            .used = public or field.name[0] == '_',
        });
    }
    for (self.variants) |variant| {
        if (res.variants.get(variant.name)) |prev| {
            ctx.s.failer.alreadyDeclared(variant.location, variant.name, prev.location);
            continue;
        }
        try res.variants.put(variant.name, .{ .location = variant.location });
    }
    return res;
}

pub const Field = struct {
    name: []const u8,
    typ: Typ,
    default: ?Expr,
    location: Location,

    pub fn parse(ctx: *Parser) Parser.Error!Field {
        const location = Location.get(ctx);
        const name = try ctx.parseName(.loud);
        try ctx.expect(.colon, .loud);
        const typ: Typ = try .parse(ctx);
        const default = try ctx.maybe(Stmt.Assign.parsePostfix, .{});
        return .{
            .name = name,
            .typ = typ,
            .location = location,
            .default = default,
        };
    }

    pub const Info = struct {
        location: Location,
        typ: Typ,
        defaulted: bool,
        used: bool = false,
    };

    pub const DefaultedGenInfo = struct {
        index: usize,
        typ: Typ,
        expr: Expr,
    };

    pub const GenInfo = struct {
        index: usize,
        typ: Typ,

        pub fn get(typ: Typ, name: []const u8, ctx: *Codegen) Codegen.Error!Field.GenInfo {
            std.log.debug("get field `{s}` of `{f}`", .{ name, typ });
            if (typ == .name) {
                try Item.TypDecl.genNamed(typ.name, ctx);
                return ctx.typ_decls.get(typ.name).?.fields.get(name).?;
            } else if (std.mem.eql(u8, name, "ptr")) {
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
