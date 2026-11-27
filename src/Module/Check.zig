const std = @import("std");

const okc = @import("okc");

io: std.Io,
gpa: std.mem.Allocator,
arena: *std.heap.ArenaAllocator,
failer: *okc.Failer,
program: *okc.Program,
root: []const u8,
mod_id: usize,
checked_mods: *std.StringHashMap(void),
check_queue: *std.Deque(usize),

pub fn itemCheckCtx(self: @This()) okc.Item.Check {
    return .{
        .io = self.io,
        .gpa = self.gpa,
        .arena = self.arena,
        .failer = self.failer,
        .program = self.program,
        .root = self.root,
        .mod_id = self.mod_id,
        .check_queue = self.check_queue,
        .checked_mods = self.checked_mods,
    };
}
