const std = @import("std");
const mem = std.mem;
const StringHashMap = std.StringHashMapUnmanaged;

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Parse = @import("../Parse.zig");
const Typ = @import("../typ.zig").Typ;
const TypDecl = @import("../TypDecl.zig");
const Val = @import("../val.zig").Val;
const Var = @import("../Var.zig");

expr: Expr,
vari: Var,

const Field = @This();

pub fn parsePostfix(ctx: Parse) Parse.Error!Expr.Postfix {
    try Parse.expect(.dot, .quiet, ctx);
    const location = Location.get(ctx);
    const vari: Var = try .parse(ctx, .loud);
    return .{
        .location = location,
        .kind = .{ .field = vari },
    };
}

pub fn genRef(self: Field, ctx: *Codegen) Codegen.Error!Val.Ref {
    var vari = try self.expr.genRef(ctx);
    if (vari.inner_typ == .typ) {
        const name = self.expr.kind.vari.name;
        return try self.vari.genRefIn(.{ .name = name }, ctx);
    }
    if (vari.inner_typ == .ptr) {
        const tmp = try vari.load(ctx);
        vari = .{
            .inner_typ = vari.inner_typ.ptr.typ.*,
            .val = .{ .tmp = tmp },
        };
    }
    if (vari.inner_typ == .array) {
        std.debug.assert(std.mem.eql(u8, self.vari.name, "len"));
        return Val.Typed.toStack(.{
            .typ = .{ .prime = .u64 },
            .b = .{ .int = try vari.inner_typ.array.getLen(ctx) },
        }, ctx);
    }
    const info = try TypDecl.Field.GenInfo.get(vari.inner_typ, self.vari.name, ctx);
    const tmp = try vari.genGEPIB(.int(info.index), ctx);
    return .{
        .inner_typ = info.typ,
        .val = .{ .tmp = tmp },
    };
}

pub fn gen(self: Field, ctx: *Codegen) Codegen.Error!Val.Typed {
    const ref = try self.genRef(ctx);
    return ref.loadTypVal(ctx);
}

pub fn check(
    self: *Field,
    location: Location,
    hint_mutable: bool,
    ctx: Check,
) main.Error!Expr.Info {
    var info = try self.expr.check(.{ .mutable = hint_mutable }, ctx);
    const err = Expr.Info{
        .typ = .err,
        .mutable = true,
    };
    var norm = info.typ.normalise();
    if (norm == .ptr) {
        info.mutable = norm.ptr.mutable;
        norm = norm.ptr.typ.normalise();
    }
    if (norm == .slice and norm.slice.sized) {
        return checkForSlice(norm.slice, info.mutable, self.vari.name, location, &ctx.s.failer);
    }
    if (norm == .err) {
        return err;
    }
    if (norm == .typ) {
        const name = self.expr.kind.vari.name;
        return self.vari.checkIn(
            .{ .name = .{ .name = name } },
            location,
            if (hint_mutable) .mutable else .constant,
            ctx,
        );
    }
    std.log.debug("getting field of {f}", .{norm});
    const name = if (norm == .name) norm.name else {
        ctx.s.failer.noField(location, self.vari.name, norm);
        return err;
    };
    const item = try Item.Info.getNamed(name.name, ctx) orelse {
        ctx.s.failer.noField(location, self.vari.name, norm);
        return err;
    };
    const struc = try item.getTypDecl(name, ctx) orelse {
        ctx.s.failer.noField(location, self.vari.name, norm);
        return err;
    };
    const fiel = struc.fields.getPtr(self.vari.name) orelse {
        ctx.s.failer.noField(location, self.vari.name, norm);
        return err;
    };
    fiel.used = true;
    var resolve_map = StringHashMap(Typ).empty;
    defer resolve_map.deinit(ctx.gpa);
    for (struc.generics, name.generics) |generic, typ| {
        try resolve_map.put(ctx.gpa, generic.b, typ);
    }
    return .{
        .typ = try fiel.typ.resolve(ctx.typResolve(resolve_map)),
        .mutable = info.mutable,
    };
}

fn checkForSlice(
    slice: Typ.Slice,
    mutable: bool,
    name: []const u8,
    location: Location,
    failer: *Failer,
) !Expr.Info {
    if (mem.eql(u8, name, "ptr")) {
        return .{
            .typ = .{ .slice = .{
                .typ = slice.typ,
                .mutable = slice.mutable,
                .sized = false,
            } },
            .mutable = mutable,
        };
    }
    if (mem.eql(u8, name, "len")) {
        return .{
            .typ = .{ .prime = .u64 },
            .mutable = mutable,
        };
    }
    failer.noField(location, name, .{ .slice = slice });
    return .{
        .typ = .err,
        .mutable = true,
    };
}
