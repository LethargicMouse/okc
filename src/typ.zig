const std = @import("std");
const assert = std.debug.assert;
const StringHashMap = std.StringHashMapUnmanaged;
const mem = std.mem;
const Wyhash = std.hash.Wyhash;
const meta = std.meta;
const Writer = std.Io.Writer;
const log = std.log;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const Array = @import("Array.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Failer = @import("Failer.zig");
const Layout = @import("Layout.zig");
const Location = @import("Location.zig");
const Memo = @import("memo.zig").Memo;
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const TypDecl = @import("TypDecl.zig");

pub const Typ = union(enum) {
    any,
    array: Array.Typ,
    err,
    fun: Fun,
    generic: []const u8,
    id: Id,
    int,
    lazy: Lazy,
    maybe: Maybe,
    mod: u32,
    named: Id.Named,
    never,
    prime: Prime,
    ptr: Ptr,
    slice: Slice,
    typ: ?*const Typ,

    pub const Fun = @import("typ/Fun.zig");
    pub const Lazy = @import("typ/Lazy.zig");
    pub const LLPrinter = @import("typ/LLPrinter.zig");
    pub const Maybe = @import("typ/Maybe.zig");
    pub const Id = @import("typ/Id.zig");
    pub const Prime = @import("typ/prime.zig").Prime;
    pub const Ptr = @import("typ/Ptr.zig");
    pub const Slice = @import("typ/Slice.zig");

    pub fn isBool(self: Typ) bool {
        return self == .prime and self.prime == .bool;
    }

    pub fn getMod(self: Typ) ?u32 {
        return switch (self) {
            .id => |id| id.mod_id,
            .mod => |mod_id| mod_id,
            else => null,
        };
    }

    pub fn box(self: Typ) Error!*const Typ {
        return ok.typ_memo.box(self);
    }

    pub fn parseVerbal(ctx: Parse) Parse.Error!Typ {
        return fromName(try .parse(.quiet, ctx));
    }

    pub fn getLayout(self: Typ, ctx: *Codegen) Codegen.Error!Layout {
        log.debug("get layout of `{f}`", .{self});
        switch (self) {
            .prime => |prime| return prime.getLayout(),
            .array => |array| {
                const inner = try array.typ.getLayout(ctx);
                const cnt = try array.getLen(ctx);
                return .{
                    .size = inner.size * cnt,
                    .alig = inner.alig,
                };
            },
            .fun, .ptr => return .new(8, 8),
            .slice => return .new(16, 8),
            .id => |name| {
                try TypDecl.genById(name, ctx);
                return ctx.typ_decls.get(name).?.layout;
            },
            .named => unreachable,
            else => unreachable,
        }
    }

    pub fn parse(ctx: Parse) Parse.Error!Typ {
        return Parse.either(.{
            parseNever,
            Maybe.parseTyp,
            Fun.parseTyp,
            Id.parseGenericTyp,
            Typ.parseVerbal,
            Ptr.parseTyp,
            Array.parseTyp,
            Slice.parseTyp,
        }, ctx) catch |err| {
            try Parse.fail("<type>", ctx);
            return err;
        };
    }

    fn parseNever(ctx: Parse) Parse.Error!Typ {
        try Parse.expect(.bang, .quiet, ctx);
        return .never;
    }

    pub fn solve(self: Typ) Error!Typ {
        if (self == .lazy) {
            return self.lazy.typ.solve();
        }
        return self.updateRec(solve, .{});
    }

    pub fn getFun(self: Typ, location: Location, failer: *Failer) ?Typ.Fun {
        switch (self.normalise()) {
            .fun => |fun| return fun,
            .err => return null,
            else => {
                failer.fail(location, "expected function, found {f}", .{self});
                return null;
            },
        }
    }

    pub fn check(self: Typ, ctx: Check) Error!Typ {
        log.debug("Typ.check {f}", .{self});
        assert(self != .id);
        if (self == .named) {
            const generics = try ok.gpa.alloc(Typ, self.named.generics.len);
            defer ok.gpa.free(generics);
            for (self.named.generics, generics) |typ, *ttyp| {
                ttyp.* = try typ.check(ctx);
            }
            return TypDecl.checkTyped(.{
                .name = self.named.name,
                .generics = try ok.typ_memo.save(generics),
            }, .real, ctx);
        }
        const res = try self.updateRec(check, .{ctx});
        assert(res != .named);
        return res;
    }

    pub fn resolve(self: Typ, map: StringHashMap(Typ)) Error!Typ {
        if (self == .generic) {
            if (map.get(self.generic)) |resolved| return resolved;
        }
        return self.updateRec(resolve, .{map});
    }

    pub fn fromName(name: Name) Typ {
        if (meta.stringToEnum(Prime, name.b)) |prime| return .{ .prime = prime };
        return .{ .named = .{ .name = name, .generics = &.{} } };
    }

    pub fn eql(a: Typ, b: Typ) bool {
        if (@backingInt(a) != @backingInt(b)) return false;
        return switch (a) {
            .generic => |ag| mem.eql(u8, ag, b.generic),
            .mod => |aid| aid == b.mod,
            .named => unreachable,
            .prime => |aprime| aprime == b.prime,
            .id => |aname| aname.eql(b.id),
            .fun => |afun| afun.eql(b.fun),
            .slice => |aslice| aslice.eql(b.slice),
            .ptr => |aptr| aptr.eql(b.ptr),
            .array => |arr| arr.eql(b.array),
            .lazy => |alazy| alazy.typ == b.lazy.typ,
            .maybe => |amaybe| amaybe.eql(b.maybe),
            .any, .err, .int, .typ, .never => true,
        };
    }

    pub fn hashIn(self: Typ, hasher: *Wyhash) void {
        hasher.update(&.{@backingInt(self)});
        switch (self) {
            .generic => |generic| hasher.update(generic),
            .mod => |id| hasher.update(mem.asBytes(&id)),
            .named => unreachable,
            .prime => |prime| prime.hashIn(hasher),
            .id => |name| name.hashIn(hasher),
            .fun => |fun| fun.hashIn(hasher),
            .ptr => |ptr| ptr.hashIn(hasher),
            .array => |array| array.hashIn(hasher),
            .lazy => |inner| hasher.update(mem.asBytes(&inner)),
            .slice => |slice| slice.hashIn(hasher),
            .maybe => |maybe| maybe.hashIn(hasher),
            .any, .err, .int, .typ, .never => {},
        }
    }

    pub fn format(self: Typ, writer: *Writer) Writer.Error!void {
        switch (self) {
            .generic => |generic| try writer.writeAll(generic),
            .mod => |id| try ok.mods.items[id].displayPath().format(writer),
            .maybe => |maybe| try maybe.format(writer),
            .prime => |prime| try prime.format(writer),
            .named => |named| try writer.print("unchecked {f}", .{named}),
            .id => |name| try name.format(writer),
            .fun => |fun| try fun.format(writer),
            .ptr => |ptr| try ptr.format(writer),
            .array => |array| try array.format(writer),
            .slice => |slice| try slice.format(writer),
            .lazy => |lazy| try lazy.format(writer),
            .err => try writer.writeAll("<err>"),
            .any => try writer.writeAll("_"),
            .int => try writer.writeAll("<int>"),
            .typ => try writer.writeAll("type"),
            .never => try writer.writeAll("!"),
        }
    }

    pub fn isNumber(self: Typ) bool {
        switch (self) {
            .prime => |prime| return prime.isNumber(),
            .err, .int => return true,
            .lazy => |lazy| return lazy.typ.isNumber(),
            else => return false,
        }
    }

    pub fn normalise(self: Typ) Typ {
        var res = self;
        if (res == .lazy) {
            res.lazy = res.lazy.shorten();
        }
        // may be 2 or 1 lazies on the way
        while (res == .lazy) {
            res = res.lazy.typ.*;
        }
        return res;
    }

    pub fn unify(b: Typ, a: Typ, location: Location, failer: *Failer) Typ {
        if (a.unifyOrNull(b, .active)) |typ| {
            log.debug("==> {f}", .{typ});
            return typ;
        }
        failer.wrongTyp(location, a, b);
        if (a == .slice and
            a.slice.typ.* == .prime and
            a.slice.typ.prime == .u8 and
            !a.slice.sized and
            b == .slice and
            b.slice.typ.* == .prime and
            b.slice.typ.prime == .u8 and
            b.slice.sized)
        {
            log.info("append `.ptr` to get C-style string\n", .{});
        } else if (a.isVoid()) {
            log.info("prepend `_ =` to ignore value\n", .{});
        }
        return .err;
    }

    pub fn unifyOrNull(a: Typ, b: Typ, mode: UnifyMode) ?Typ {
        log.debug("unify {f} vs {f}", .{ a, b });
        assert(a != .named);
        assert(b != .named);
        if (a.eql(b)) {
            return a;
        }
        if (a == .err or b == .err) {
            return .err;
        }
        if (a == .any) {
            return b;
        }
        if (b == .any) {
            return a;
        }
        if (b == .never) {
            return .never;
        }
        if (a == .lazy and b == .lazy) {
            const aroot = a.lazy.shorten();
            const broot = b.lazy.shorten();
            if (aroot.typ != broot.typ) {
                const typ = aroot.typ.unifyOrNull(broot.typ.*, mode) orelse return null;
                aroot.set(typ);
                broot.set(.{ .lazy = aroot });
            }
            return .{ .lazy = aroot };
        }
        if (a == .lazy) {
            const res = a.lazy.typ.unifyOrNull(b, mode) orelse return null;
            if (mode == .active) {
                a.lazy.set(res);
            }
            return a;
        }
        if (b == .lazy) {
            const res = a.unifyOrNull(b.lazy.typ.*, mode) orelse return null;
            if (mode == .active) {
                b.lazy.set(res);
            }
            return b;
        }
        if (a == .slice and b == .ptr) {
            const bnorm = b.ptr.typ.normalise();
            if (bnorm == .array and a.slice.mutable == b.ptr.mutable) {
                if (a.slice.typ != bnorm.array.typ and
                    a.slice.typ.unifyOrNull(bnorm.array.typ.*, mode) == null)
                {
                    return null;
                }
                return a;
            }
        }
        if (a == .int and b.isNumber()) {
            return b;
        }
        if (b == .int and a.isNumber()) {
            return a;
        }
        if (a == .maybe and b != .maybe) {
            if (a.maybe.typ.unifyOrNull(b, mode) != null) {
                return a;
            }
        }
        if (@backingInt(a) != @backingInt(b)) {
            return null;
        }
        switch (a) {
            .generic => |ag| return if (mem.eql(u8, ag, b.generic)) a else null,
            .id => |aid| {
                if (aid.item != b.id.item) return null;
                for (aid.generics, b.id.generics) |ag, bg| {
                    _ = ag.unifyOrNull(bg, mode) orelse return null;
                }
                return b;
            },
            .mod => |aid| return if (aid == b.mod) a else null,
            .prime => |aprime| if (aprime == b.prime) {
                return b;
            } else {
                return null;
            },
            .fun => |fun| {
                if (fun.ret_typ != b.fun.ret_typ) {
                    _ = fun.ret_typ.unifyOrNull(b.fun.ret_typ.*, mode) orelse return null;
                }
                for (fun.params, b.fun.params) |ap, bp| {
                    _ = ap.unifyOrNull(bp, mode) orelse return null;
                }
                return a;
            },
            .slice => |aslice| {
                if (aslice.mutable and !b.slice.mutable or
                    aslice.sized != b.slice.sized)
                {
                    return null;
                }
                if (aslice.typ != b.slice.typ) {
                    _ = aslice.typ.unifyOrNull(b.slice.typ.*, mode) orelse return null;
                }
                return a;
            },
            .ptr => |aptr| {
                if (aptr.mutable and !b.ptr.mutable) {
                    return null;
                }
                if (aptr.typ != b.ptr.typ and aptr.typ.unifyOrNull(b.ptr.typ.*, mode) == null) {
                    return null;
                }
                return a;
            },
            .array => |arr| {
                if (!arr.index.eql(b.array.index) or
                    (arr.typ != b.array.typ and arr.typ.unifyOrNull(b.array.typ.*, mode) == null))
                {
                    return null;
                }
                return a;
            },
            .maybe => |amaybe| {
                if (amaybe.typ != b.maybe.typ and amaybe.typ.unifyOrNull(b.maybe.typ.*, mode) == null) {
                    return null;
                }
                return a;
            },
            .lazy, .any, .err, .int, .named, .typ, .never => unreachable,
        }
    }

    pub const UnifyMode = enum {
        active,
        passive,
    };

    pub fn UpdateError(fun: anytype) type {
        return @typeInfo(@typeInfo(@TypeOf(fun)).@"fn".return_type.?)
            .error_union.error_set || Error;
    }

    fn updateRec(self: Typ, fun: anytype, args: anytype) !Typ {
        switch (self) {
            .array => |array| {
                const new = try @call(.auto, fun, .{array.typ.*} ++ args);
                const index: Array.Index = switch (array.index) {
                    .len => |len| .{ .len = len },
                    .enumm => |typ| .{
                        .enumm = try Typ.box(try @call(.auto, fun, .{typ.*} ++ args)),
                    },
                };
                return .{ .array = .{
                    .typ = try new.box(),
                    .index = index,
                } };
            },
            .fun => |fun_typ| {
                const params = try ok.gpa.alloc(Typ, fun_typ.params.len);
                defer ok.gpa.free(params);
                for (params, fun_typ.params) |*target, param| {
                    target.* = try @call(.auto, fun, .{param} ++ args);
                }
                const new = try @call(.auto, fun, .{fun_typ.ret_typ.*} ++ args);
                return .{ .fun = .{
                    .params = try ok.typ_memo.save(params),
                    .ret_typ = try new.box(),
                    .context = fun_typ.context,
                } };
            },
            .id => |id| {
                const generics = try ok.gpa.alloc(Typ, id.generics.len);
                defer ok.gpa.free(generics);
                for (generics, id.generics) |*target, generic| {
                    target.* = try @call(.auto, fun, .{generic} ++ args);
                }
                return .{ .id = .{
                    .mod_id = id.mod_id,
                    .item = id.item,
                    .generics = try ok.typ_memo.save(generics),
                } };
            },
            .ptr => |ptr| {
                const new = try @call(.auto, fun, .{ptr.typ.*} ++ args);
                return .{ .ptr = .{ .typ = try new.box(), .mutable = ptr.mutable } };
            },
            .slice => |slice| {
                const new = try @call(.auto, fun, .{slice.typ.*} ++ args);
                return .{ .slice = .{
                    .typ = try new.box(),
                    .sized = slice.sized,
                    .mutable = slice.mutable,
                } };
            },
            .maybe => |maybe| {
                const new = try @call(.auto, fun, .{maybe.typ.*} ++ args);
                return .{ .maybe = .{ .typ = try new.box() } };
            },
            .named => unreachable,
            .any, .err, .prime, .int, .lazy, .typ, .never, .mod, .generic => return self,
        }
    }

    pub fn isVoid(self: Typ) bool {
        return self == .prime and self.prime == .void;
    }

    pub const Resolve = struct {
        gpa: Allocator,
        arena: *ArenaAllocator,
        typ_memo: *Memo(Typ),
        map: StringHashMap(Typ),
    };
};
