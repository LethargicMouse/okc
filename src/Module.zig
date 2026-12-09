const std = @import("std");
const ArenaAllocator = std.heap.ArenaAllocator;
const assert = std.debug.assert;
const Io = std.Io;
const mem = std.mem;
const log = std.log;
const Allocator = std.mem.Allocator;

const TypDecl = @import("TypDecl.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Item = @import("Item.zig");
const Lexeme = @import("lexeme.zig").Lexeme;
const Lexer = @import("Lexer.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Memo = @import("memo.zig").Memo;
const Module = @import("Module.zig");
pub const GenInfo = @import("Module/GenInfo.zig");
pub const Info = @import("Module/Info.zig");
const Parse = @import("Parse.zig");
const Source = @import("Source.zig");
const Typ = @import("typ.zig").Typ;

name: []const u8,
items: []Item,
location: Location,

pub fn makePath(dirs: []const []const u8, name: []const u8, ctx: Check) main.Error![]const u8 {
    var len = ctx.root.len + name.len + 4;
    for (dirs) |dir| {
        len += dir.len + 1;
    }
    const res = try ctx.arena.allocator().alloc(u8, len);
    @memcpy(res[0..ctx.root.len], ctx.root);
    len = ctx.root.len + 1;
    res[len - 1] = '/';
    for (dirs) |dir| {
        @memcpy(res[len..][0..dir.len], dir);
        len += dir.len + 1;
        res[len - 1] = '/';
    }
    @memcpy(res[len..][0..name.len], name);
    len += name.len;
    @memcpy(res[len..], ".ok");
    return res;
}

pub fn getName(ctx: Check) []const u8 {
    return ctx.program.ast_modules.items[ctx.mod_id].name;
}

pub fn load(
    dirs: []const []const u8,
    name: []const u8,
    location: Location,
    ctx: Check,
) main.Error!void {
    if (ctx.program.map.contains(name)) {
        return;
    }
    const new_id = ctx.program.modules.items.len;
    try ctx.program.map.put(name, new_id);
    const path = try makePath(dirs, name, ctx);
    log.debug("Module.load {s}", .{path});
    const module = try Module.read(path, name, location, .{
        .io = ctx.io,
        .gpa = ctx.gpa,
        .arena = ctx.arena,
        .typ_memo = ctx.typ_memo,
    });
    try ctx.program.ast_modules.append(ctx.gpa, module);
    if (!ctx.s.checked_mods.contains(name)) {
        try ctx.s.check_queue.pushBack(ctx.gpa, new_id);
        try ctx.s.checked_mods.put(name, {});
    }
    try module.makeInfo(ctx.inMod(new_id));
}

fn parseOrDie(name: []const u8, ctx: Parse) main.Error!Module {
    const module = try Parse.maybe(Module.parse, .{name}, ctx) orelse {
        log.err("failed to parse {f}\n{f}", .{
            ctx.tokens[ctx.s.err_cursor].location,
            Parse.ErrMsgsPrinter{
                .msgs = ctx.s.err_msgs.items,
                .found = Lexeme.describe(ctx.tokens[ctx.s.err_cursor].lexeme),
            },
        });
        if (ctx.s.err_cursor != 0) {
            const before = ctx.tokens[ctx.s.err_cursor - 1];
            if (before.lexeme == .name and mem.eql(u8, before.lexeme.name, "while")) {
                log.info("try `for` instead of `while`", .{});
            }
        }
        return error.Handled;
    };
    return module;
}

fn parse(name: []const u8, ctx: Parse) Parse.Error!Module {
    const items = try Parse.many(Item.parse, .{}, ctx);
    const location = Location.get(ctx);
    assert(location.start.line == location.end.line);
    try Parse.expect(.eof, .quiet, ctx);
    return .{
        .name = name,
        .items = items,
        .location = location,
    };
}

pub fn gen(self: Module, name: []const u8, ctx: *Codegen) Codegen.Error!void {
    const info = try self.makeGenInfo(ctx.gpa, name);
    try ctx.modules.put(name, info);
    ctx.module = info;
    try ctx.writer.interface.writeAll("target triple = \"x86_64-pc-linux-gnu\"");
    try TypDecl.genSlice(ctx);
    try Item.Fun.GenReq.handle(.{
        .module = ctx.module,
        .name = .{ .name = "main" },
        .fun = .{
            .params = &.{.{ .name = .{ .name = "Args" } }},
            .context = &.{},
            .ret_typ = try ctx.typ_memo.box(.{ .prime = .i32 }, ctx.gpa, ctx.arena),
        },
    }, ctx);
    while (ctx.fun_queue.items.len != 0) {
        const req = ctx.fun_queue.pop().?;
        try req.handle(ctx);
    }
    try ctx.writer.interface.print("\n", .{});
    try ctx.writer.interface.flush();
}

pub fn makeGenInfo(self: Module, gpa: Allocator, name: []const u8) Allocator.Error!*GenInfo {
    const res = try gpa.create(GenInfo);
    res.* = .init(gpa, name);
    for (self.items) |item| {
        const item_name = if (mem.eql(u8, item.name, "Self")) name else item.name;
        try res.items.put(item_name, item.kind);
    }
    return res;
}

pub fn makeInfo(self: Module, ctx: Check) main.Error!void {
    assert(ctx.mod_id == ctx.program.modules.items.len);
    var info = try Info.init(self.items, ctx.gpa);
    for (self.items, 0..) |item, i| {
        const name = if (mem.eql(u8, item.name, "Self"))
            self.name
        else
            item.name;
        assert(!mem.eql(u8, name, "Self"));
        log.debug("load {s}.{s}", .{ self.name, name });
        if (info.map.get(name)) |prev| {
            ctx.s.failer.alreadyDeclared(item.location, name, self.items[prev].location);
        } else {
            try info.map.put(name, i);
        }
    }
    try ctx.program.modules.append(ctx.gpa, info);
}

pub fn read(
    path: []const u8,
    name: []const u8,
    location: ?Location,
    ctx: struct {
        io: Io,
        gpa: Allocator,
        arena: *ArenaAllocator,
        typ_memo: *Memo(Typ),
    },
) main.Error!Module {
    const source: Source = try .read(ctx.io, ctx.gpa, ctx.arena, path, location);
    var lexer: Lexer = try .init(ctx.gpa, source);
    const tokens = try lexer.lex(ctx.gpa);
    defer ctx.gpa.free(tokens);
    var parse_state = Parse.State{};
    defer parse_state.deinit(ctx.gpa);
    const parse_ctx = Parse{
        .s = &parse_state,
        .arena = ctx.arena,
        .gpa = ctx.gpa,
        .tokens = tokens,
        .typ_memo = ctx.typ_memo,
    };
    return .parseOrDie(name, parse_ctx);
}

pub fn check(self: Module, kind: Kind, ctx: Check) main.Error!void {
    log.debug("Module.check {s}", .{getName(ctx)});
    for (self.items) |*item| {
        try item.check(ctx);
    }
    if (kind == .main) {
        Info.getCurrent(ctx).checkMain(self.location, ctx);
    }
    Info.getCurrent(ctx).checkUsage(ctx);
}

pub const Kind = enum {
    main,
    simple,
};
