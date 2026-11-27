const std = @import("std");

const okc = @import("okc");

io: std.Io,
gpa: std.mem.Allocator,
arena: *std.heap.ArenaAllocator,
program: *okc.Program,
failer: *okc.Failer,
mod_id: usize,
root: []const u8,
checked_mods: *std.StringHashMap(void),
check_queue: *std.Deque(usize),

pub fn loadCtx(self: @This()) okc.Module.Load {
    return .{
        .io = self.io,
        .gpa = self.gpa,
        .arena = self.arena,
        .program = self.program,
        .failer = self.failer,
        .root = self.root,
        .checked_mods = self.checked_mods,
        .check_queue = self.check_queue,
    };
}

pub fn typCheckCtx(self: @This()) okc.Typ.Check {
    return .{
        .gpa = self.gpa,
        .arena = self.arena,
        .program = self.program,
        .failer = self.failer,
        .mod_id = self.mod_id,
    };
}

pub fn stmtCheckCtx(
    self: @This(),
    header: okc.Item.Fun.Header,
) okc.Stmt.Check {
    return .{
        .gpa = self.gpa,
        .arena = self.arena,
        .program = self.program,
        .failer = self.failer,
        .mod_id = self.mod_id,
        .header = header,
    };
}

pub fn checkExprCtx(self: @This()) okc.Expr.Check {
    return .{
        .gpa = self.gpa,
        .arena = self.arena,
        .program = self.program,
        .failer = self.failer,
        .mod_id = self.mod_id,
        .context = &.{},
    };
}
