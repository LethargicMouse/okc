const Check = @import("Check.zig");
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Stmt = @import("Stmt.zig");

const Defer = @This();
inner: *Stmt,

pub fn check(self: Defer, ctx: Check) Error!void {
    const cflow = try self.inner.check(ctx);
    switch (cflow) {
        .cont => {},
        .ret => ctx.s.failer.fail(self.inner.location, "no returns inside defer!", .{}),
        .brek => ctx.s.failer.fail(self.inner.location, "no breaks inside defer!", .{}),
        .never => ctx.s.failer.fail(
            self.inner.location,
            "please don't put diverging code inside defer",
            .{},
        ),
    }
}

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.deferr, .quiet, ctx);
    const inner = try Stmt.parse(ctx);
    const ptr = try ok.arena.allocator().create(Stmt);
    ptr.* = inner;
    return .{ .location = location, .kind = .{ .deferr = .{ .inner = ptr } } };
}
