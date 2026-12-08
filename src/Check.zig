const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const Failer = @import("Failer.zig");
const Item = @import("Item.zig");
const Memo = @import("memo.zig").Memo;
const Program = @import("Program.zig");
const Scope = @import("Scope.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;

io: Io,
gpa: Allocator,
arena: *ArenaAllocator,
program: *Program,
root: []const u8,
mod_id: usize,
loops_nested: u16 = 0,
scope: ?*Scope = null,
s: *State, // zlinter-disable-current-line field_naming
typ_memo: *Memo(Typ),

pub const State = struct {
    failer: Failer = .{},
    checked_mods: std.StringHashMap(void),
    check_queue: std.Deque(usize) = .empty,
    defers: std.ArrayList(Stmt) = .empty,

    pub fn init(gpa: std.mem.Allocator) State {
        return .{ .checked_mods = .init(gpa) };
    }

    pub fn deinit(self: *State, gpa: std.mem.Allocator) void {
        self.defers.deinit(gpa);
        self.check_queue.deinit(gpa);
        self.checked_mods.deinit();
        self.* = undefined;
    }
};

pub const Fun = struct {
    io: Io,
    gpa: Allocator,
    arena: *ArenaAllocator,
    program: *Program,
    root: []const u8,
    mod_id: usize,
    loops_nested: u16,
    scope: ?*Scope,
    s: *State, // zlinter-disable-current-line field_naming
    header: *const Item.Fun.Header,
    typ_memo: *Memo(Typ),

    pub fn inScope(self: Fun, scope: *Scope) Fun {
        var res = self;
        res.scope = scope;
        return res;
    }

    pub fn withLayer(self: Fun, layer: ?u15) Fun {
        var res = self;
        res.layer = layer;
        return res;
    }

    pub fn global(self: Fun) Check {
        return .{
            .typ_memo = self.typ_memo,
            .io = self.io,
            .gpa = self.gpa,
            .arena = self.arena,
            .program = self.program,
            .scope = self.scope,
            .root = self.root,
            .mod_id = self.mod_id,
            .loops_nested = self.loops_nested,
            .s = self.s,
        };
    }

    pub fn inLoop(self: Fun) Fun {
        var res = self;
        res.loops_nested += 1;
        return res;
    }
};

pub const Error = error{ OutOfMemory, Handled };

const Check = @This();

pub fn typResolve(self: Check, map: std.StringHashMap(Typ)) Typ.Resolve {
    return .{ .gpa = self.gpa, .arena = self.arena, .typ_memo = self.typ_memo, .map = map };
}

pub fn typUpdate(self: Check) Typ.Update {
    return .{
        .gpa = self.gpa,
        .arena = self.arena,
        .typ_memo = self.typ_memo,
    };
}

pub fn fun(self: Check, header: *const Item.Fun.Header) Fun {
    return .{
        .arena = self.arena,
        .gpa = self.gpa,
        .io = self.io,
        .scope = self.scope,
        .mod_id = self.mod_id,
        .program = self.program,
        .root = self.root,
        .s = self.s,
        .loops_nested = self.loops_nested,
        .header = header,
        .typ_memo = self.typ_memo,
    };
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
