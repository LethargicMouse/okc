const std = @import("std");
const log = std.log;
const mem = std.mem;
const StringHashMap = std.StringHashMapUnmanaged;

const Assign = @import("Assign.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Failer = @import("Failer.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");
const Val = @import("val.zig").Val;

const Field = @This();
name: Name,
typ: Typ,
default: ?Expr,
used: bool = false,

pub const Mono = struct {
    id: u32,
    typ: Typ,

    pub fn get(typ: Typ, name: []const u8, ctx: *Codegen) Codegen.Error!Mono {
        log.debug("get field `{s}` of `{f}`", .{ name, typ });
        if (typ == .id) {
            try TypDecl.genById(typ.id, ctx);
            const decl = ctx.typ_decls.get(typ.id).?;
            const id = decl.field_ids[decl.b.fmap.get(name).?];
            return .{ .typ = decl.field_typs[id], .id = id };
        } else if (mem.eql(u8, name, "ptr")) {
            return .{ .typ = .{ .slice = .{
                .typ = typ.slice.typ,
                .mutable = typ.slice.mutable,
                .sized = false,
            } }, .id = 0 };
        } else return .{ .typ = .{ .prime = .u64 }, .id = 1 };
    }
};

pub const Ref = struct {
    expr: Expr,
    ref: ok.Ref,

    pub fn parsePostfix(ctx: Parse) Parse.Error!Expr.Postfix {
        try Parse.expect(.dot, .quiet, ctx);
        const location = Location.get(ctx);
        const ref = try ok.Ref.parse(ctx, .loud);
        return .{
            .location = location,
            .kind = .{ .field = ref },
        };
    }

    pub fn genRef(self: Ref, ctx: *Codegen) Codegen.Error!Val.Ref {
        var vari = try self.expr.genRef(ctx);
        if (vari.inner_typ == .typ) {
            return try self.ref.genRefIn(vari.inner_typ.typ.?.id, ctx);
        }
        if (vari.inner_typ == .ptr) {
            const tmp = try vari.load(ctx);
            vari = .{
                .inner_typ = vari.inner_typ.ptr.typ.*,
                .val = .{ .tmp = tmp },
            };
        }
        if (vari.inner_typ == .array) {
            std.debug.assert(std.mem.eql(u8, self.ref.name, "len"));
            return Val.Typed.toStack(.{
                .typ = .{ .prime = .u64 },
                .b = .{ .int = try vari.inner_typ.array.getLen(ctx) },
            }, ctx);
        }
        const info = try Mono.get(vari.inner_typ, self.ref.name, ctx);
        const tmp = try vari.genGEPIB(.int(info.id), ctx);
        return .{
            .inner_typ = info.typ,
            .val = .{ .tmp = tmp },
        };
    }

    pub fn gen(self: Ref, ctx: *Codegen) Codegen.Error!Val.Typed {
        const ref = try self.genRef(ctx);
        return ref.loadTypVal(ctx);
    }

    pub fn check(
        self: *Ref,
        location: Location,
        hint_mutable: bool,
        ctx: Check,
    ) Error!Expr.Info {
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
            return checkForSlice(norm.slice, info.mutable, self.ref.name, location, &ctx.s.failer);
        }
        if (norm == .err) {
            return err;
        }
        if (norm == .typ) {
            return self.ref.checkIn(
                try TypDecl.checkTyped(.{ .name = .{
                    .b = self.expr.kind.ref.name,
                    .loc = self.expr.location,
                }, .generics = &.{} }, .fake, ctx),
                location,
                if (hint_mutable) .mutable else .constant,
                ctx,
            );
        }
        std.log.debug("getting field of {f}", .{norm});
        const idtyp = if (norm == .id) norm.id else {
            ctx.s.failer.noField(location, self.ref.name, norm);
            return err;
        };
        const decl = if (idtyp.item.kind == .typ_decl) idtyp.item.kind.typ_decl else {
            ctx.s.failer.noField(location, self.ref.name, norm);
            return err;
        };
        const id = decl.fmap.get(self.ref.name) orelse {
            ctx.s.failer.noField(location, self.ref.name, norm);
            return err;
        };
        decl.fields[id].used = true;
        var map = StringHashMap(Typ).empty;
        defer map.deinit(ok.gpa);
        for (decl.generics, idtyp.generics) |generic, typ| {
            try map.put(ok.gpa, generic.b, typ);
        }
        return .{ .typ = try decl.fields[id].typ.resolve(map), .mutable = info.mutable };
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
};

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
