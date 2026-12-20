const std = @import("std");
const Deque = std.Deque;
const ArrayList = std.ArrayList;
const StringHashMap = std.StringHashMapUnmanaged;
const Allocator = std.mem.Allocator;

const Failer = @import("Failer.zig");
const Header = @import("Header.zig");
const Memo = @import("memo.zig").Memo;
const Program = @import("Program.zig");
const Scope = @import("Scope.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;

const Check = @This();
program: *Program,
root: []const u8,
mod_id: usize,
loops_nested: u16 = 0,
scope: ?*Scope = null,
s: *State, // zlinter-disable-current-line field_naming
typ_memo: *Memo(Typ),
header: *const Header = undefined,

pub const State = struct {
    failer: Failer = .{},
    checked_mods: StringHashMap(void) = .empty,
    check_queue: Deque(usize) = .empty,
    defers: ArrayList(Stmt) = .empty,

    pub fn deinit(self: *State, gpa: Allocator) void {
        self.defers.deinit(gpa);
        self.check_queue.deinit(gpa);
        self.checked_mods.deinit(gpa);
        self.* = undefined;
    }
};

pub fn inFun(self: Check, header: *const Header) Check {
    var res = self;
    res.header = header;
    return res;
}

pub fn inLoop(self: Check) Check {
    var res = self;
    res.loops_nested += 1;
    return res;
}

pub fn inModNamed(self: Check, name: []const u8) Check {
    return self.inMod(self.program.map.get(name).?);
}

pub fn inMod(self: Check, mod_id: usize) Check {
    var res = self;
    res.mod_id = mod_id;
    res.scope = null;
    return res;
}

pub fn inScope(self: Check, scope: ?*Scope) Check {
    var res = self;
    res.scope = scope;
    return res;
}
