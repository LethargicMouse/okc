const std = @import("std");

const okc = @import("okc");

gpa: std.mem.Allocator,
arena: *std.heap.ArenaAllocator,
program: *okc.Program,
mod_id: usize,
context: []const okc.Item.Fun.Param,
failer: *okc.Failer,

pub fn typCheckCtx(self: @This()) okc.Typ.Check {
    return .{
        .arena = self.arena,
        .mod_id = self.mod_id,
        .program = self.program,
        .failer = self.failer,
        .gpa = self.gpa,
    };
}

pub fn inside(self: @This(), typ: okc.Typ) ?@This() {
    var res = self;
    res.mod_id = if (typ == .name)
        self.program.map.get(typ.name.name).?
    else
        return null;
    return res;
}
