const std = @import("std");
const assert = std.debug.assert;

const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;
const Expr = @import("../Expr.zig");

val: u64,
typ: Typ = .int,

const Int = @This();

pub fn gen(self: Int) Val.Typed {
    return .{
        .typ = self.typ.normalise(),
        .bare = .{ .int = self.val },
    };
}

pub fn check(self: *Int) Expr.Info {
    assert(self.typ == .int);
    return .{
        .typ = .{ .lazy = .from(&self.typ) },
        .mutable = false,
    };
}
