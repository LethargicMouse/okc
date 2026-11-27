const std = @import("std");

const okc = @import("okc");

items: std.StringHashMap(okc.Item.Info),

const Info = @This();

pub fn getCurrent(ctx: anytype) *Info {
    return &ctx.program.modules.items[ctx.mod_id];
}

pub fn getNamed(name: []const u8, ctx: anytype) ?Info {
    const index = ctx.program.map.get(name) orelse return null;
    return ctx.program.modules.items[index];
}

pub fn checkMain(self: Info, location: okc.Location, ctx: okc.Module.Check) void {
    const item = self.items.getPtr("main") orelse {
        ctx.failer.fail(location, "`main` function not found", .{});
        return;
    };
    if (item.kind != .fun) {
        ctx.failer.fail(item.location, "item `main` is not a function", .{});
    }
    item.used = true;
}

pub fn checkUsage(self: Info, failer: *okc.Failer) void {
    var iter = self.items.iterator();
    while (iter.next()) |entry| {
        entry.value_ptr.checkUsage(entry.key_ptr.*, failer);
    }
}

pub fn init(gpa: std.mem.Allocator) Info {
    return .{
        .items = .init(gpa),
    };
}

pub fn deinit(self: *Info, gpa: std.mem.Allocator) void {
    var iter = self.items.valueIterator();
    while (iter.next()) |item| {
        item.kind.deinit(gpa);
    }
    self.items.deinit();
    self.* = undefined;
}
