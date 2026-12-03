const Failer = @import("../Failer.zig");
const Location = @import("../Location.zig");
const Typ = @import("../typ.zig").Typ;

typ: Typ,
mutable: bool,

pub fn getElem(self: @This(), location: Location, failer: *Failer) ?@This() {
    switch (self.typ.normalise()) {
        .array => |array| return .{
            .typ = array.typ.*,
            .mutable = self.mutable,
        },
        .slice => |slice| return .{
            .typ = slice.typ.*,
            .mutable = slice.mutable,
        },
        .err => return null,
        .lazy => unreachable,
        else => {
            failer.fail(location, "type `{f}` does not support indexing", .{self.typ});
            return null;
        },
    }
}
