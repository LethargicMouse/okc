const std = @import("std");
const Writer = std.Io.Writer;
const StringHashMap = std.StringHashMapUnmanaged;
const assert = std.debug.assert;
const mem = std.mem;
const log = std.log;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Failer = @import("Failer.zig");
const Fun = @import("Fun.zig");
const Item = @import("Item.zig");
const Lexeme = @import("lexeme.zig").Lexeme;
const Lexer = @import("Lexer.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;
const Source = @import("Source.zig");
const TypDecl = @import("TypDecl.zig");

const Module = @This();
path: []const []const u8,
name: []const u8,
items: []Item,
map: StringHashMap(*Item) = .empty,
location: Location,

const DisplayPath = struct {
    path: []const []const u8,
    name: []const u8,

    pub fn format(self: DisplayPath, writer: *Writer) Writer.Error!void {
        for (self.path) |mod| try writer.print("{s}.", .{mod});
        try writer.writeAll(self.name);
    }
};

pub fn checkUsage(self: Module, ctx: Check) void {
    for (self.items, 0..) |item, i| {
        if (item.prechecked) {
            item.checkUsage(ctx);
        } else ctx.s.failer.unused(self.items[i].name);
    }
}

pub fn getItem(name: []const u8, ctx: Check) Error!?*Item {
    log.debug("Module.getItem `{s}` {f}", .{ name, ctx });
    const item = ok.mods.items[ctx.mod_id].map.get(name) orelse return null;
    if (!item.prechecked) try item.precheck(ctx.inScope(null));
    return item;
}

pub fn deinit(self: *Module) void {
    self.map.deinit(ok.gpa);
    for (self.items) |*item| item.deinit();
}

pub fn makePath(dirs: []const []const u8, name: []const u8, ctx: Check) Error![]const u8 {
    var len = ctx.root.len + name.len + 4;
    for (dirs) |dir| {
        len += dir.len + 1;
    }
    const res = try ok.arena.allocator().alloc(u8, len);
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

pub fn load(
    dirs: []const []const u8,
    name: Name,
    ctx: Check,
) Error!u32 {
    if (ok.mods_map.get(name.b)) |id| return id;
    const new_id: u32 = @intCast(ok.mods.items.len);
    try ok.mods_map.put(ok.gpa, name.b, new_id);
    const path = try makePath(dirs, name.b, ctx);
    log.debug("Module.load {s}", .{path});
    try ok.mods.append(ok.gpa, try .read(path, name.loc));
    if (!ctx.s.checked_mods.contains(name.b)) {
        try ctx.s.check_queue.pushBack(ok.gpa, new_id);
        try ctx.s.checked_mods.put(ok.gpa, name.b, {});
    }
    try Module.fillMap(new_id, &ctx.s.failer);
    return new_id;
}

fn parseOrDie(ctx: Parse) Error!Module {
    const module = try Parse.maybe(Module.parse, .{}, ctx) orelse {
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

fn parse(ctx: Parse) Parse.Error!Module {
    try Parse.expect(.mod, .loud, ctx);
    const path = try Parse.many(parsePath, .{}, ctx);
    const name = try Name.parse(.loud, ctx);
    try Parse.expect(.semi, .loud, ctx);
    const items = try Parse.many(Item.parse, .{}, ctx);
    const location = Location.get(ctx);
    assert(location.start.line == location.end.line);
    try Parse.expect(.eof, .quiet, ctx);
    return .{ .path = path, .name = name.b, .items = items, .location = location };
}

pub fn parsePath(ctx: Parse) Parse.Error![]const u8 {
    const name = try parseName(.quiet, ctx);
    try Parse.expect(.dot, .quiet, ctx);
    return name;
}

pub fn gen(id: u32, ctx: *Codegen) Codegen.Error!void {
    ctx.mod_id = id;
    const main = ok.mods.items[id].map.get("main").?;
    const need_args = main.kind.fun.header.params.len == 1;
    const args_str = if (need_args) "%\"Std.Args\" %args" else "";
    try ctx.writer.interface.writeAll("target triple = \"x86_64-pc-linux-gnu\"");
    if (need_args) try TypDecl.genById(main.kind.fun.header.params[0].typ.id, ctx);
    try ctx.writer.interface.print(
        \\
        \\define i32 @main({s}) {{
        \\entry:
        \\  %ecode = call i32 @"{f}.main"({s})
        \\  ret i32 %ecode
        \\}}
    , .{ args_str, ok.mods.items[ctx.mod_id].displayPath(), args_str });
    try TypDecl.genSlice(ctx);
    try Fun.GenReq.handle(.{ .id = .{
        .item = main,
        .mod_id = id,
        .generics = &.{},
    }, .fun = null }, ctx);
    while (ctx.fun_queue.items.len != 0) {
        const req = ctx.fun_queue.pop().?;
        try req.handle(ctx);
    }
    try ctx.writer.interface.print("\n", .{});
    try ctx.writer.interface.flush();
}

pub fn displayPath(self: Module) DisplayPath {
    return .{ .path = self.path, .name = self.name };
}

pub fn fillMap(id: u32, failer: *Failer) Error!void {
    const mod = &ok.mods.items[id];
    for (mod.items) |*item| {
        log.debug("load {f}.{s}", .{ mod.displayPath(), item.name.b });
        if (mod.map.get(item.name.b)) |prev| {
            failer.alreadyDeclared(item.name, prev.name.loc);
        } else try mod.map.put(ok.gpa, item.name.b, item);
    }
}

pub fn read(path: []const u8, location: ?Location) Error!Module {
    const source: Source = try .read(path, location);
    var lexer: Lexer = try .init(source);
    const tokens = try lexer.lex();
    defer ok.gpa.free(tokens);
    var parse_state = Parse.State{};
    defer parse_state.deinit(ok.gpa);
    const parse_ctx = Parse{ .s = &parse_state, .tokens = tokens };
    return parseOrDie(parse_ctx);
}

pub fn check(self: Module, kind: Kind, ctx: Check) Error!void {
    log.debug("Module.check {f}", .{self.displayPath()});
    for (self.items) |*item| {
        try item.check(ctx);
    }
    if (kind == .main) self.checkMain(&ctx.s.failer);
    self.checkUsage(ctx);
}

fn checkMain(self: Module, failer: *Failer) void {
    const main = self.map.get("main") orelse {
        failer.fail(self.location, "`main` function not found", .{});
        return;
    };
    if (main.kind != .fun) failer.fail(main.name.loc, "item `main` is not a function", .{});
    main.used = true;
}

pub const Kind = enum {
    main,
    simple,
};
