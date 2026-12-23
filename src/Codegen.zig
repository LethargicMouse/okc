const std = @import("std");
const File = std.Io.File;
const StringHashMap = std.StringHashMapUnmanaged;
const ArrayList = std.ArrayList;
const Writer = std.Io.Writer;

const HashMap = @import("hash_map.zig").HashMap;
const Header = @import("Header.zig");
const Item = @import("Item.zig");
const ok = @import("ok.zig");
const Stmt = @import("Stmt.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");
const util = @import("util.zig");
const Val = @import("val.zig").Val;

const Codegen = @This();
file: File,
writer: File.Writer,
buffer: ArrayList(u8) = .empty,
extra_buffer: ArrayList(u8) = .empty,
mod_id: u32 = 0,
consts: StringHashMap(Typ) = .empty,
typ_decls: HashMap(Typ.Id, TypDecl.Mono) = .empty,
vars: StringHashMap(Val.Ref) = .empty,
loop_ends: ArrayList(u32) = .empty,
fun_queue: ArrayList(Item.Fun.GenReq) = .empty,
generated: HashMap(Typ.Id, void) = .empty,
resolve_map: StringHashMap(Typ) = .empty,
counter: util.Counter = .{},
header: Header = .empty,
defers: ArrayList(*const Stmt) = .empty,

pub const Error = Writer.Error || ok.Error;

pub fn deinit(self: *Codegen) void {
    self.typ_decls.deinit(ok.gpa);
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
    ctx: *Codegen,
    condition: Val,
    then_label: u32,
    else_label: u32,
) Codegen.Error!void {
    try ctx.buffer.print(ok.gpa,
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

pub fn uncond(ctx: *Codegen, to: u32, next: u32) Codegen.Error!void {
    try ctx.buffer.print(ok.gpa,
        \\
        \\  br label %l{}
        \\l{}:
    , .{ to, next });
}

pub fn genDefers(ctx: *Codegen) Codegen.Error!void {
    var i = ctx.defers.items.len;
    while (i > 0) {
        i -= 1;
        try ctx.defers.items[i].gen(ctx);
    }
}
