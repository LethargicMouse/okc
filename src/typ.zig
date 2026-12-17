const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;
const mem = std.mem;
const Wyhash = std.hash.Wyhash;
const meta = std.meta;
const Writer = std.Io.Writer;
const log = std.log;
const debug = std.debug;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const parseName = Parse.parseName;
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Failer = @import("Failer.zig");
const Item = @import("Item.zig");
const Layout = @import("Layout.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Memo = @import("memo.zig").Memo;
const Parse = @import("Parse.zig");
const TypDecl = @import("TypDecl.zig");

pub const Typ = union(enum) {
    any,
    array: Array,
    err,
    fun: Fun,
    int,
    lazy: Lazy,
    loc_name: Name.Located,
    maybe: Maybe,
    name: Name,
    never,
    prime: Prime,
    ptr: Ptr,
    slice: Slice,
    typ,

    pub const Array = @import("typ/Array.zig");
    pub const Fun = @import("typ/Fun.zig");
    pub const Lazy = @import("typ/Lazy.zig");
    pub const LLPrinter = @import("typ/LLPrinter.zig");
    pub const Maybe = @import("typ/Maybe.zig");
    pub const Name = @import("typ/Name.zig");
    pub const Prime = @import("typ/prime.zig").Prime;
    pub const Ptr = @import("typ/Ptr.zig");
    pub const Slice = @import("typ/Slice.zig");

    pub const Update = struct {
        gpa: Allocator,
        arena: *ArenaAllocator,
        typ_memo: *Memo(Typ),
    };

    pub fn parseVerbal(ctx: Parse) Parse.Error!Typ {
        const location = Location.get(ctx);
        const name = try parseName(.quiet, ctx);
        return Typ.fromName(name, location);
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
            .name => |name| {
                try TypDecl.genNamed(name, ctx);
                return ctx.typ_decls.get(name).?.layout;
            },
            .loc_name => |name| {
                try TypDecl.genNamed(name.bare, ctx);
                return ctx.typ_decls.get(name.bare).?.layout;
            },
            else => unreachable,
        }
    }

    pub fn parse(ctx: Parse) Parse.Error!Typ {
        return Parse.either(.{
            parseNever,
            Maybe.parseTyp,
            Fun.parseTyp,
            Name.parseGenericTyp,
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

    pub fn solve(self: Typ, ctx: Update) main.Error!Typ {
        if (self == .lazy) {
            return self.lazy.typ.solve(ctx);
        }
        return self.updateRec(solve, ctx);
    }

    pub fn getFun(self: Typ, location: Location, failer: *Failer) ?Typ.Fun {
        switch (self.normalise()) {
            .fun => |fun| return fun,
            .err => return null,
            else => {
                failer.fail(location, "value of type `{f}` is not a function", .{self});
                return null;
            },
        }
    }

    pub fn check(self: Typ, ctx: Check) main.Error!Typ {
        log.debug("Typ.check {f}", .{self});
        if (self == .name) {
            unreachable;
        }
        if (self == .loc_name) {
            const res = try updateRec(.{ .name = self.loc_name.bare }, check, ctx);
            if (try TypDecl.checkTyped(.{
                .bare = res.name,
                .location = self.loc_name.location,
            }, ctx)) |resolved| {
                return resolved;
            }
            debug.assert(res != .loc_name);
            return res;
        }
        const res = try self.updateRec(check, ctx);
        debug.assert(res != .loc_name);
        return res;
    }

    pub fn resolve(self: Typ, ctx: Resolve) main.Error!Typ {
        if (self == .name) {
            if (ctx.map.get(self.name.name)) |resolved| {
                return resolved;
            }
        }
        return self.updateRec(resolve, ctx);
    }

    pub fn fromName(name: []const u8, location: Location) Typ {
        if (meta.stringToEnum(Prime, name)) |prime| {
            return .{ .prime = prime };
        }
        return .{ .loc_name = .{
            .bare = .{ .name = name },
            .location = location,
        } };
    }

    pub fn eql(a: Typ, b: Typ) bool {
        if (@backingInt(a) != @backingInt(b)) {
            return false;
        }
        return switch (a) {
            .loc_name => |located| located.location.eql(b.loc_name.location),
            .prime => |aprime| aprime == b.prime,
            .name => |aname| aname.eql(b.name),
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
            .loc_name => |located| located.location.hashIn(hasher),
            .prime => |prime| prime.hashIn(hasher),
            .name => |name| name.hashIn(hasher),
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
            .maybe => |maybe| try maybe.format(writer),
            .prime => |prime| try prime.format(writer),
            .loc_name => |located| try located.bare.format(writer),
            .name => |name| try name.format(writer),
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
        debug.assert(a != .loc_name);
        debug.assert(b != .loc_name);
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
        if (a == .name) {
            const bname = if (b == .name) b.name else return null;
            if (!mem.eql(u8, a.name.name, bname.name)) {
                return null;
            }
            for (a.name.generics, bname.generics) |ag, bg| {
                _ = ag.unifyOrNull(bg, mode) orelse return null;
            }
            return b;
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
            .lazy, .any, .err, .int, .loc_name, .name, .typ, .never => unreachable,
        }
    }

    pub const UnifyMode = enum {
        active,
        passive,
    };

    pub fn UpdateError(fun: anytype) type {
        return @typeInfo(@typeInfo(@TypeOf(fun)).@"fn".return_type.?).error_union.error_set ||
            main.Error;
    }

    fn updateRec(self: Typ, fun: anytype, ctx: anytype) !Typ {
        switch (self) {
            .array => |array| {
                const new = try fun(array.typ.*, ctx);
                return .{ .array = .{
                    .typ = try ctx.typ_memo.box(new, ctx.gpa, ctx.arena),
                    .index = array.index,
                } };
            },
            .fun => |fun_typ| {
                const params = try ctx.gpa.alloc(Typ, fun_typ.params.len);
                defer ctx.gpa.free(params);
                for (params, fun_typ.params) |*target, param| {
                    target.* = try fun(param, ctx);
                }
                const new = try fun(fun_typ.ret_typ.*, ctx);
                return .{ .fun = .{
                    .params = try ctx.typ_memo.save(params, ctx.gpa, ctx.arena),
                    .ret_typ = try ctx.typ_memo.box(new, ctx.gpa, ctx.arena),
                    .context = fun_typ.context,
                } };
            },
            .name => |name| return .{ .name = try name.updateGenerics(fun, ctx) },
            .ptr => |ptr| {
                const new = try fun(ptr.typ.*, ctx);
                return .{ .ptr = .{
                    .typ = try ctx.typ_memo.box(new, ctx.gpa, ctx.arena),
                    .mutable = ptr.mutable,
                } };
            },
            .slice => |slice| {
                const new = try fun(slice.typ.*, ctx);
                return .{ .slice = .{
                    .typ = try ctx.typ_memo.box(new, ctx.gpa, ctx.arena),
                    .sized = slice.sized,
                    .mutable = slice.mutable,
                } };
            },
            .maybe => |maybe| {
                const new = try fun(maybe.typ.*, ctx);
                return .{ .maybe = .{ .typ = try ctx.typ_memo.box(new, ctx.gpa, ctx.arena) } };
            },
            .loc_name => unreachable,
            .any, .err, .prime, .int, .lazy, .typ, .never => return self,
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
