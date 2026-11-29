const std = @import("std");

const Check = @import("Check.zig");

const okc = @import("okc");

pub const GenInfo = @import("Module/GenInfo.zig");
pub const Info = @import("Module/Info.zig");

name: []const u8,
items: []okc.Item,
location: okc.Location,

pub fn makePath(dirs: []const []const u8, name: []const u8, ctx: *Check) ![]const u8 {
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

pub fn getName(ctx: *Check) []const u8 {
    return ctx.program.ast_modules.items[ctx.mod_id].name;
}

pub fn load(dirs: []const []const u8, name: []const u8, location: okc.Location, ctx: *Check) !void {
    if (ctx.program.map.contains(name)) {
        return;
    }
    const new_id = ctx.program.modules.items.len;
    try ctx.program.map.put(name, new_id);
    const path = try makePath(dirs, name, ctx);
    const module: okc.Module = try .read(path, name, ctx.io, ctx.gpa, ctx.arena, location);
    try ctx.program.ast_modules.append(ctx.gpa, module);
    if (!ctx.checked_mods.contains(name)) {
        try ctx.check_queue.pushBack(ctx.gpa, new_id);
        try ctx.checked_mods.put(name, {});
    }
    const old_id = ctx.mod_id;
    ctx.mod_id = new_id;
    defer ctx.mod_id = old_id;
    try module.makeInfo(ctx);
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

pub fn makeInfo(self: @This(), ctx: *Check) error{ OutOfMemory, Handled }!void {
    var info = try Info.init(self.items, ctx.gpa);
    for (self.items, 0..) |item, i| {
        const name = if (std.mem.eql(u8, self.name, "Self"))
            getName(ctx)
        else
            item.name;
        if (info.map.get(name)) |prev| {
            ctx.failer.alreadyDeclared(item.location, name, self.items[prev].location);
        } else {
            try info.map.put(name, i);
        }
    }
    _ = try info.getItem(self.name, ctx);
    try ctx.program.modules.append(ctx.gpa, info);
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

pub fn check(self: @This(), kind: Kind, ctx: *Check) !void {
    std.log.debug("Module.check {s}", .{getName(ctx)});
    for (self.items) |item| {
        try item.check(ctx);
    }
    if (kind == .main) {
        Info.getCurrent(ctx).checkMain(self.location, ctx);
    }
    Info.getCurrent(ctx).checkUsage(&ctx.failer);
}

pub const Kind = enum {
    main,
    simple,
};
