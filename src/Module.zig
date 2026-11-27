const std = @import("std");

const okc = @import("okc");

pub const Check = @import("Module/Check.zig");
pub const GenInfo = @import("Module/GenInfo.zig");
pub const Info = @import("Module/Info.zig");
pub const Load = @import("Module/Load.zig");

name: []const u8,
items: []okc.Item,
location: okc.Location,

pub fn getName(ctx: anytype) []const u8 {
    return ctx.program.ast_modules.items[ctx.mod_id].name;
}

pub fn load(dirs: []const []const u8, name: []const u8, location: okc.Location, ctx: Load) !void {
    if (ctx.program.map.contains(name)) {
        return;
    }
    const new_id = ctx.program.modules.items.len;
    try ctx.program.map.put(name, new_id);
    const path = try ctx.makePath(dirs, name, ctx.arena);
    const module: okc.Module = try .read(path, name, ctx.io, ctx.gpa, ctx.arena, location);
    try ctx.program.ast_modules.append(ctx.gpa, module);
    try module.makeInfo(ctx.moduleCheckCtx(new_id));
    if (!ctx.checked_mods.contains(name)) {
        try ctx.check_queue.pushBack(ctx.gpa, new_id);
        try ctx.checked_mods.put(name, {});
    }
}

fn parseOrDie(name: []const u8, ctx: *okc.Parser) error{ OutOfMemory, Handled }!okc.Module {
    const module = try ctx.maybe(okc.Module.parse, .{name}) orelse {
        std.log.err("failed to parse {f}\n{f}", .{
            ctx.tokens[ctx.err_cursor].location,
            okc.Parser.ErrMsgsPrinter{
                .msgs = ctx.err_msgs.items,
                .found = okc.Lexeme.describe(ctx.tokens[ctx.err_cursor].lexeme),
            },
        });
        if (ctx.err_cursor != 0) {
            const before = ctx.tokens[ctx.err_cursor - 1];
            if (before.lexeme == .name and std.mem.eql(u8, before.lexeme.name, "else")) {
                std.log.info("use `or` instead of `else`", .{});
            }
        }
        return error.Handled;
    };
    return module;
}

fn parse(ctx: *okc.Parser, name: []const u8) !@This() {
    const items = try ctx.many(okc.Item.parse, .{});
    const location = ctx.getLocation();
    std.debug.assert(location.start.line == location.end.line);
    try ctx.expect(.eof, .quiet);
    return .{
        .name = name,
        .items = items,
        .location = location,
    };
}

pub fn gen(self: @This(), name: []const u8, ctx: *okc.Codegen) error{ WriteFailed, OutOfMemory }!void {
    const info = try self.makeGenInfo(ctx.gpa, name);
    try ctx.modules.put(name, info);
    ctx.module = info;
    try ctx.writer.interface.writeAll("target triple = \"x86_64-pc-linux-gnu\"");
    try okc.Item.TypDecl.genSlice(ctx);
    try okc.Item.Fun.GenReq.handle(.{
        .module = ctx.module,
        .name = .{ .name = "main" },
        .fun = .{
            .params = &.{.{ .name = .{ .name = "Args" } }},
            .context = &.{},
            .ret_typ = try okc.Typ.memo.box(.{ .prime = .i32 }, ctx.arena),
        },
    }, ctx);
    while (ctx.fun_queue.items.len != 0) {
        const req = ctx.fun_queue.pop().?;
        try req.handle(ctx);
    }
    try ctx.writer.interface.print("\n", .{});
    try ctx.writer.interface.flush();
}

pub fn makeGenInfo(self: @This(), gpa: std.mem.Allocator, name: []const u8) !*GenInfo {
    const res = try gpa.create(GenInfo);
    res.* = .init(gpa, name);
    for (self.items) |item| {
        const item_name = if (std.mem.eql(u8, item.name, "Self")) name else item.name;
        try res.items.put(item_name, item.kind);
    }
    return res;
}

pub fn makeInfo(self: @This(), ctx: Check) error{ OutOfMemory, Handled }!void {
    try ctx.program.modules.append(ctx.gpa, .init(ctx.gpa));
    for (self.items) |*item| {
        try item.reg(ctx.itemCheckCtx());
    }
}

pub fn read(
    path: []const u8,
    name: []const u8,
    io: std.Io,
    gpa: std.mem.Allocator,
    arena: *std.heap.ArenaAllocator,
    location: ?okc.Location,
) !@This() {
    const source: okc.Source = try .read(io, gpa, arena, path, location);
    var lexer: okc.Lexer = try .init(gpa, source);
    const tokens = try lexer.lex(gpa);
    var parser: okc.Parser = .init(gpa, arena, tokens);
    defer parser.deinit();
    return .parseOrDie(name, &parser);
}

pub fn check(self: @This(), kind: Kind, ctx: Check) !void {
    std.log.debug("Module.check {s}", .{getName(ctx)});
    for (self.items) |item| {
        try item.check(ctx.itemCheckCtx());
    }
    if (kind == .main) {
        Info.getCurrent(ctx).checkMain(self.location, ctx);
    }
    Info.getCurrent(ctx).checkUsage(ctx.failer);
}

pub const Kind = enum {
    main,
    simple,
};
