const std = @import("std");

const Check = @import("Check.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Typ = @import("typ.zig").Typ;

errors_cnt: u16 = 0,

const Failer = @This();

pub fn notTyp(self: *Failer, name: Name) void {
    self.fail(name.loc, "item `{s}` is not a type", .{name.b});
}

pub fn notCompound(self: *Failer, location: Location, typ: Typ) void {
    self.fail(location, "`{f}` is not a compound type", .{typ});
}

pub fn noMember(self: *Failer, location: Location, name: []const u8, typ: Typ) void {
    self.fail(location, "no member `{s}` in type `{f}`", .{ name, typ });
}

pub fn ensureNoErrors(self: Failer) Error!void {
    if (self.errors_cnt != 0) {
        std.log.err("check failed with {} errors", .{self.errors_cnt});
        return error.Handled;
    }
}

pub fn fail(self: *Failer, location: Location, comptime msg: []const u8, args: anytype) void {
    std.log.err("in {f}\n     " ++ msg ++ "\n", .{location} ++ args);
    self.errors_cnt += 1;
}

pub fn unused(self: *Failer, name: Name) void {
    self.fail(name.loc, "item `{s}` is never used", .{name.b});
}

pub fn alreadyDeclared(
    self: *Failer,
    name: Name,
    prev: Location,
) void {
    self.fail(
        name.loc,
        "item `{s}` is already declared in {f}",
        .{ name.b, prev },
    );
}

pub fn notMut(self: *Failer, location: Location) void {
    self.fail(location, "it is immutable", .{});
}

pub fn wrongTyp(self: *Failer, location: Location, a: Typ, b: Typ) void {
    self.fail(location,
        \\wrong type:
        \\         expected  {f}
        \\            found  {f}
    , .{ a, b });
}

pub fn newFieldSecond(self: *Failer, location: Location, name: []const u8) void {
    self.fail(location, "field `{s}` is already initialized", .{name});
}

pub fn notInit(self: *Failer, loc: Location, name: []const u8, struc_name: []const u8) void {
    self.fail(loc, "field `{s}` of `{s}` is not initialized", .{ name, struc_name });
}

pub fn noField(
    self: *Failer,
    location: Location,
    field: []const u8,
    typ: Typ,
) void {
    self.fail(location, "type `{f}` has no field named `{s}`", .{ typ, field });
}

pub fn cannotInfer(self: *Failer, location: Location, typ: Typ) void {
    self.fail(location, "cannot infer type", .{});
    if (typ != .any) {
        std.log.info("best guess is `{f}`\n", .{typ});
    }
}

pub fn notDeclared(self: *Failer, location: Location, name: []const u8, ctx: Check) void {
    self.fail(
        location,
        "item `{s}` is not declared in {f}",
        .{ name, ok.mods.items[ctx.mod_id].displayPath() },
    );
}

pub fn wrongCount(self: *Failer, location: Location, a: usize, b: usize) void {
    self.fail(location, "expected {} arguments\n        found {}", .{ a, b });
}

pub fn private(self: *Failer, location: Location, name: []const u8) void {
    self.fail(location, "item `{s}` is private", .{name});
}
