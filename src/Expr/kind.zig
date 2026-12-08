const std = @import("std");
const ArenaAllocator = std.heap.ArenaAllocator;
const Allocator = std.mem.Allocator;

const Binary = @import("../Binary.zig");
const Deref = @import("../Deref.zig");
const Expr = @import("../Expr.zig");
const Var = @import("../Var.zig");
const Call = @import("Call.zig");

pub const Kind = union(enum) {
    array: Expr.Array,
    binary: *Binary,
    bool: bool,
    call: *Call,
    char: u8,
    deref: *Deref,
    elem: *Expr.Elem,
    field: *Expr.Field,
    i_array: Expr.Array.Indexed,
    int: Expr.Int,
    member: Expr.Member,
    method: *Expr.Method,
    named_struc: Expr.Struct.Named,
    neg: *Expr.Neg,
    notb: *Expr.Notb,
    nulll: Expr.Null,
    ptr: *Expr.Ptr,
    sizeof: Expr.Sizeof,
    str: Expr.Str,
    struc: Expr.Struct,
    subslice: *Expr.Subslice,
    undef: Expr.Undef,
    vari: Var,

    pub fn makeUnary(
        unary: Expr.Unary,
        expr: Expr,
        arena: *ArenaAllocator,
    ) Allocator.Error!@This() {
        switch (unary) {
            .deref => {
                const deref = try arena.allocator().create(Deref);
                deref.* = .{ .expr = expr };
                return .{ .deref = deref };
            },
            .neg => {
                const neg = try arena.allocator().create(Expr.Neg);
                neg.* = .{ .expr = expr };
                return .{ .neg = neg };
            },
            .ptr => {
                const ptr = try arena.allocator().create(Expr.Ptr);
                ptr.* = .{ .expr = expr };
                return .{ .ptr = ptr };
            },
            .notb => {
                const notb = try arena.allocator().create(Expr.Notb);
                notb.* = .{ .expr = expr };
                return .{ .notb = notb };
            },
        }
    }
};
