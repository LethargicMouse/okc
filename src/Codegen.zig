const std = @import("std");
const log = std.log;
const StringHashMap = std.StringHashMapUnmanaged;
const ArrayList = std.ArrayList;
const ArenaAllocator = std.heap.ArenaAllocator;
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = std.Io.Writer;

const HashMap = @import("hash_map.zig").HashMap;
const Header = @import("Header.zig");
const Item = @import("Item.zig");
const Memo = @import("memo.zig").Memo;
const Module = @import("Module.zig");
const ok = @import("ok.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");
const util = @import("util.zig");
const Val = @import("val.zig").Val;

file: Io.File,
writer: Io.File.Writer,
buffer: ArrayList(u8) = .empty,
extra_buffer: ArrayList(u8) = .empty,
module: *Module.GenInfo = undefined,
consts: StringHashMap(Typ) = .empty,
typ_decls: HashMap(Typ.Name, TypDecl.GenInfo) = .empty,
vars: StringHashMap(Val.Ref) = .empty,
loop_ends: ArrayList(u32) = .empty,
fun_queue: ArrayList(Item.Fun.GenReq) = .empty,
generated: HashMap(Typ.Name, void) = .empty,
resolve_map: StringHashMap(Typ) = .empty,
counter: util.Counter = .{},
modules: StringHashMap(*Module.GenInfo) = .empty,
header: Header = .empty,
defers: ArrayList(*const Stmt) = .empty,

pub const Error = Writer.Error || ok.Error;

const Codegen = @This();

pub fn deinit(self: *Codegen) void {
    var iter = self.modules.valueIterator();
    while (iter.next()) |module| {
        module.*.deinit();
        ok.gpa.destroy(module.*);
    }
    var structs_iter = self.typ_decls.valueIterator();
    while (structs_iter.next()) |info| {
        info.deinit(ok.gpa);
    }
    self.typ_decls.deinit(ok.gpa);
    self.modules.deinit(ok.gpa);
    self.vars.deinit(ok.gpa);
    self.loop_ends.deinit(ok.gpa);
    self.fun_queue.deinit(ok.gpa);
    self.generated.deinit(ok.gpa);
    self.resolve_map.deinit(ok.gpa);
    self.consts.deinit(ok.gpa);
    self.extra_buffer.deinit(ok.gpa);
    self.buffer.deinit(ok.gpa);
    self.defers.deinit(ok.gpa);
    self.* = undefined;
}

pub fn cond(
    self: *Codegen,
    condition: Val,
    then_label: u32,
    else_label: u32,
) Codegen.Error!void {
    try self.buffer.print(ok.gpa,
        \\
        \\  br i1 {f}, label %l{}, label %l{}
        \\l{}:
    , .{
        condition,
        then_label,
        else_label,
        then_label,
    });
}

pub fn uncond(self: *Codegen, to: u32, next: u32) Codegen.Error!void {
    try self.buffer.print(ok.gpa,
        \\
        \\  br label %l{}
        \\l{}:
    , .{ to, next });
}
