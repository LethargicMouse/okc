const std = @import("std");

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Failer = @import("Failer.zig");
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

expr: Expr,
index: Expr,

pub const Llvm = struct {
    ref: Val.Ref,
    index: Val.Typed,

    pub fn gen(self: Llvm, ctx: *Codegen) Codegen.Error!Val.Ref {
        std.log.debug("gen expr elem on ref typed `{f}`", .{self.ref.inner_typ});
        switch (self.ref.inner_typ) {
            .array => {
                const tmp = try self.ref.genGEPIB(self.index, ctx);
                return .{
                    .inner_typ = self.ref.inner_typ.array.typ.*,
                    .val = .{ .tmp = tmp },
                };
            },
            .slice => |slice| {
                var ptr: u32 = std.math.maxInt(u32);
                if (slice.sized) {
                    const ptrptr = try self.ref.genGEPIB(.int(0), ctx);
                    const ptrref: Val.Ref = .{
                        .inner_typ = .{ .ptr = .{
                            .typ = slice.typ,
                            .mutable = false,
                        } },
                        .val = .{ .tmp = ptrptr },
                    };
                    ptr = try ptrref.load(ctx);
                } else {
                    ptr = try self.ref.load(ctx);
                }
                const tmp = ctx.counter.next();
                try ctx.buffer.print(
                    ctx.gpa,
                    "\n  %t{} = getelementptr {f}, ptr %t{}, {f}",
                    .{ tmp, Typ.LLPrinter{ .typ = slice.typ.* }, ptr, self.index },
                );
                return .{
                    .inner_typ = slice.typ.*,
                    .val = .{ .tmp = tmp },
                };
            },
            else => unreachable,
        }
    }
};

const Subscript = @This();

pub fn parsePostfix(ctx: Parse) Parse.Error!Expr.Postfix {
    try Parse.expect(.bral, .quiet, ctx);
    const index: Expr = try .parse(.loud, ctx);
    const location = Location.get(ctx);
    try Parse.expect(.brar, .loud, ctx);
    return .{
        .location = location,
        .kind = .{ .elem = index },
    };
}

fn pregen(self: Subscript, ctx: *Codegen) Codegen.Error!Llvm {
    const ref = try self.expr.genRef(ctx);
    var index_ref = try self.index.genRef(ctx);
    var index: Val.Typed = undefined;
    if (index_ref.inner_typ == .name) {
        index = .{
            .typ = .{ .prime = .u32 },
            .b = .{ .tmp = try index_ref.loadTag(.i32, ctx) },
        };
    } else {
        index = try index_ref.loadTypVal(ctx);
    }
    return .{ .ref = ref, .index = index };
}

pub fn genRef(self: Subscript, ctx: *Codegen) Codegen.Error!Val.Ref {
    const llvm = try self.pregen(ctx);
    return llvm.gen(ctx);
}

pub fn gen(self: Subscript, ctx: *Codegen) Codegen.Error!Val.Typed {
    const ref = try self.genRef(ctx);
    return ref.loadTypVal(ctx);
}

pub fn check(self: *Subscript, location: Location, ctx: Check) Error!Expr.Info {
    const info = try self.expr.check(.{}, ctx);
    const index = try self.index.check(.{}, ctx);
    const expected: Typ = switch (info.typ.normalise()) {
        .array => |array| array.index.getTyp(),
        else => .{ .prime = .u64 },
    };
    _ = index.typ.unify(expected, self.index.location, &ctx.s.failer);
    return makeInfo(info, location, &ctx.s.failer);
}

pub fn makeInfo(info: Expr.Info, location: Location, failer: *Failer) Expr.Info {
    switch (info.typ.normalise()) {
        .array => |array| return .{
            .typ = array.typ.*,
            .mutable = info.mutable,
        },
        .slice => |slice| return .{
            .typ = slice.typ.*,
            .mutable = slice.mutable,
        },
        .err => return .{ .typ = .err, .mutable = true },
        .lazy => unreachable,
        else => {
            failer.fail(location, "type `{f}` does not support indexing", .{info.typ});
            return .{ .typ = .err, .mutable = true };
        },
    }
}
