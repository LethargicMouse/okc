const std = @import("std");
const log = std.log;
const StringHashMap = std.StringHashMap;
const ArrayList = std.ArrayList;
const ArenaAllocator = std.heap.ArenaAllocator;
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Writer = std.Io.Writer;

const HashMap = @import("hash_map.zig").HashMap;
const Item = @import("Item.zig");
const main = @import("main.zig");
const Memo = @import("memo.zig").Memo;
const Module = @import("Module.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;
const util = @import("util.zig");
const Val = @import("val.zig").Val;
const TypDecl = @import("TypDecl.zig");

io: Io,
gpa: Allocator,
arena: *ArenaAllocator,
file: Io.File,
writer: Io.File.Writer,
buffer: ArrayList(u8) = .empty,
extra_buffer: ArrayList(u8) = .empty,
module: *Module.GenInfo = undefined,
consts: StringHashMap(Typ),
typ_decls: HashMap(Typ.Name, TypDecl.GenInfo),
vars: StringHashMap(Val.Ref),
loop_ends: ArrayList(u32) = .empty,
fun_queue: ArrayList(Item.Fun.GenReq) = .empty,
generated: HashMap(Typ.Name, void),
resolve_map: StringHashMap(Typ),
counter: util.Counter = .{},
modules: StringHashMap(*Module.GenInfo),
ast_modules: []const Module,
mods_map: StringHashMap(usize),
header: Item.Fun.Header = .empty,
defers: ArrayList(*const Stmt) = .empty,
typ_memo: *Memo(Typ),

pub const Error = Writer.Error || main.Error;

const Codegen = @This();

pub fn typUpdate(self: Codegen) Typ.Update {
    return .{ .gpa = self.gpa, .arena = self.arena, .typ_memo = self.typ_memo };
}

pub fn init(
    ctx: struct {
        io: Io,
        gpa: Allocator,
        arena: *ArenaAllocator,
        ast_modules: []const Module,
        mods_map: StringHashMap(usize),
        write_buf: []u8,
        path: []const u8,
        typ_memo: *Memo(Typ),
    },
) main.Error!Codegen {
    const file = Io.Dir.cwd().createFile(ctx.io, ctx.path, .{}) catch {
        log.err("failed to create `{s}`", .{ctx.path});
        return error.Handled;
    };
    return .{
        .typ_decls = .init(ctx.gpa),
        .io = ctx.io,
        .gpa = ctx.gpa,
        .arena = ctx.arena,
        .file = file,
        .ast_modules = ctx.ast_modules,
        .mods_map = ctx.mods_map,
        .modules = .init(ctx.gpa),
        .resolve_map = .init(ctx.gpa),
        .writer = file.writer(ctx.io, ctx.write_buf),
        .vars = .init(ctx.gpa),
        .consts = .init(ctx.gpa),
        .generated = .init(ctx.gpa),
        .typ_memo = ctx.typ_memo,
    };
}

pub fn deinit(self: *Codegen) void {
    var iter = self.modules.valueIterator();
    while (iter.next()) |module| {
        module.*.deinit();
        self.gpa.destroy(module.*);
    }
    var structs_iter = self.typ_decls.valueIterator();
    while (structs_iter.next()) |info| {
        info.deinit(self.gpa);
    }
    self.gpa.free(self.ast_modules);
    self.typ_decls.deinit();
    self.modules.deinit();
    self.vars.deinit();
    self.file.close(self.io);
    self.loop_ends.deinit(self.gpa);
    self.fun_queue.deinit(self.gpa);
    self.generated.deinit();
    self.resolve_map.deinit();
    self.consts.deinit();
    self.extra_buffer.deinit(self.gpa);
    self.buffer.deinit(self.gpa);
    self.defers.deinit(self.gpa);
    self.* = undefined;
}

pub fn typResolve(self: *Codegen, map: StringHashMap(Typ)) Typ.Resolve {
    return .{ .gpa = self.gpa, .arena = self.arena, .typ_memo = self.typ_memo, .map = map };
}

pub fn cond(
    self: *Codegen,
    condition: Val,
    then_label: u32,
    else_label: u32,
) Codegen.Error!void {
    try self.buffer.print(self.gpa,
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
    try self.buffer.print(self.gpa,
        \\
        \\  br label %l{}
        \\l{}:
    , .{ to, next });
}
