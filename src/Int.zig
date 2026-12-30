const std = @import("std");
const assert = std.debug.assert;

const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;
const Expr = @import("Expr.zig");

const Int = @This();
val: u64,
typ: Typ = .int,

pub fn gen(self: Int) Val.Typed {
    return .{
        .typ = self.typ.normalise(),
        .b = .{ .int = self.val },
    };
}

pub fn check(self: *Int) Expr.Info {
    assert(self.typ == .int);
    return .{
        .typ = .{ .lazy = .from(&self.typ) },
        .mutable = false,
    };
}
