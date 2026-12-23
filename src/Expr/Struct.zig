const std = @import("std");
const assert = std.debug.assert;

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const ok = @import("../ok.zig");
const Error = ok.Error;
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const TypDecl = @import("../TypDecl.zig");
const Val = @import("../val.zig").Val;
pub const Field = @import("Struct/Field.zig");
pub const Named = @import("Struct/Named.zig");
const Typed = @import("Struct/Typed.zig");

fields: []Field,
typ: Typ = .any,

const Struct = @This();

pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
    const location = Location.get(ctx);
    try Parse.expect(.dot, .quiet, ctx);
    const fields = try Expr.Struct.parseBody(ctx);
    return .{
        .location = location,
        .kind = .{ .struc = .{ .fields = fields } },
    };
}

pub fn parseBody(ctx: Parse) Parse.Error![]Field {
    try Parse.expect(.curl, .quiet, ctx);
    const fields = try Parse.sepCollect(Expr.Struct.Field.parse, .{}, ctx);
    try Parse.expect(.curr, .loud, ctx);
    return fields;
}

pub fn gen(self: Struct, ctx: *Codegen) Codegen.Error!Val.Typed {
    std.log.debug("gen expr struct of type `{f}`", .{self.typ});
    var typ = try self.typ.solve();
    typ = try typ.resolve(ctx.resolve_map);
    if (typ == .name) {
        try TypDecl.genNamed(typ.name, ctx);
    }
    var res = Val.Typed{
        .typ = typ,
        .b = .undef,
    };
    if (typ == .name) {
        const decl = ctx.typ_decls.get(typ.name).?;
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

pub fn genConst(self: Struct, ctx: *Codegen) Codegen.Error!Typ {
    if (self.typ == .name) try TypDecl.genNamed(self.typ.name, ctx);
    try ctx.buffer.print(ok.gpa, "{f} {{", .{Typ.LLPrinter{ .typ = self.typ }});
    var fields: []Expr = &.{};
    defer ok.gpa.free(fields);
    if (self.typ == .name) {
        const decl = ctx.typ_decls.get(self.typ.name).?;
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
    self: *Struct,
    location: Location,
    hint: Typ,
    ctx: Check,
) Error!Expr.Info {
    const err = Expr.Info{
        .typ = .err,
        .mutable = false,
    };
    switch (hint) {
        .loc_name => unreachable,
        .name => |name| return self.typed(.{ .name = name }).check(location, ctx),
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

pub fn typed(self: *Struct, typ: Typ) Typed {
    return .{ .bare = self, .typ = typ };
}

fn checkSlice(self: *Struct, slice: Typ.Slice, loc: Location, ctx: Check) !Expr.Info {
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
