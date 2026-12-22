const std = @import("std");
const bit_set = std.bit_set;
const StringHashMap = std.StringHashMapUnmanaged;
const assert = std.debug.assert;
const mem = std.mem;
const log = std.log;
const Allocator = std.mem.Allocator;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Failer = @import("Failer.zig");
const Item = @import("Item.zig");
const Lexeme = @import("lexeme.zig").Lexeme;
const Lexer = @import("Lexer.zig");
const Location = @import("Location.zig");
const Name = @import("Name.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Scope = @import("Scope.zig");
const Source = @import("Source.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");

const Module = @This();
name: []const u8,
items: []Item,
map: StringHashMap(u32) = .empty,
registered: bit_set.Dynamic,
items_info: []Item.Info,
location: Location,

pub fn checkUsage(id: u32, ctx: Check) void {
    for (get(id).items_info, 0..) |item, i| {
        if (get(id).registered.isSet(i)) {
            item.checkUsage(ctx);
        } else {
            ctx.s.failer.unused(get(id).items[i].name);
        }
    }
}

pub fn getItem(name: []const u8, ctx: Check) Error!?*Item.Info {
    log.debug(
        "Module.getItem `{s}` scope {x} mod {s}",
        .{ name, Scope.debugId(ctx.scope), Module.getName(ctx) },
    );
    const item_id = Module.get(ctx.mod_id).map.get(name) orelse return null;
    assert(item_id < get(ctx.mod_id).items.len);
    log.debug("found #{}", .{item_id});
    if (!get(ctx.mod_id).registered.isSet(item_id)) {
        const info = try Module.get(ctx.mod_id).items[item_id].makeInfo(ctx.inScope(null));
        get(ctx.mod_id).items_info[item_id] = info;
        get(ctx.mod_id).registered.set(item_id);
    }
    return &get(ctx.mod_id).items_info[item_id];
}

pub fn deinit(self: *Module) void {
    self.map.deinit(ok.gpa);
    for (self.items_info, 0..) |*item, i| {
        if (self.registered.isSet(i)) {
            item.kind.deinit(ok.gpa);
        }
    }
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

pub fn getName(ctx: Check) []const u8 {
    return ok.mods.items[ctx.mod_id].name;
}

pub fn load(
    dirs: []const []const u8,
    name: Name,
    ctx: Check,
) Error!void {
    if (ok.mods_map.contains(name.b)) return;
    const new_id: u32 = @intCast(ok.mods.items.len);
    try ok.mods_map.put(ok.gpa, name.b, new_id);
    const path = try makePath(dirs, name.b, ctx);
    log.debug("Module.load {s}", .{path});
    try ok.mods.append(ok.gpa, try .read(path, name.b, name.loc));
    if (!ctx.s.checked_mods.contains(name.b)) {
        try ctx.s.check_queue.pushBack(ok.gpa, new_id);
        try ctx.s.checked_mods.put(ok.gpa, name.b, {});
    }
    try Module.fillMap(new_id, &ctx.s.failer);
}

fn parseOrDie(name: []const u8, ctx: Parse) Error!Module {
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
        .registered = try .initEmpty(ok.arena.allocator(), items.len),
        .items_info = try ok.arena.allocator().alloc(Item.Info, items.len),
        .location = location,
    };
}

pub fn gen(id: u32, ctx: *Codegen) Codegen.Error!void {
    ctx.mod_id = id;
    try ctx.writer.interface.writeAll("target triple = \"x86_64-pc-linux-gnu\"");
    try TypDecl.genSlice(ctx);
    try Item.Fun.GenReq.handle(.{
        .mod_id = ctx.mod_id,
        .name = .{ .name = "main" },
        .fun = .{
            .params = &.{.{ .name = .{ .name = "Args" } }},
            .context = &.{},
            .ret_typ = try Typ.box(.{ .prime = .i32 }),
        },
    }, ctx);
    while (ctx.fun_queue.items.len != 0) {
        const req = ctx.fun_queue.pop().?;
        try req.handle(ctx);
    }
    try ctx.writer.interface.print("\n", .{});
    try ctx.writer.interface.flush();
}

pub fn fillMap(id: u32, failer: *Failer) Error!void {
    const mod = &ok.mods.items[id];
    for (mod.items, 0..) |item, i| {
        const name = Name{
            .loc = item.name.loc,
            .b = if (mem.eql(u8, item.name.b, "Self"))
                mod.name
            else
                item.name.b,
        };
        assert(!mem.eql(u8, name.b, "Self"));
        log.debug("load {s}.{s}", .{ mod.name, name.b });
        if (mod.map.get(name.b)) |prev|
            failer.alreadyDeclared(name, mod.items[prev].name.loc)
        else
            try mod.map.put(ok.gpa, name.b, @intCast(i));
    }
}

pub fn read(path: []const u8, name: []const u8, location: ?Location) Error!Module {
    const source: Source = try .read(path, location);
    var lexer: Lexer = try .init(ok.gpa, source);
    const tokens = try lexer.lex(ok.gpa);
    defer ok.gpa.free(tokens);
    var parse_state = Parse.State{};
    defer parse_state.deinit(ok.gpa);
    const parse_ctx = Parse{ .s = &parse_state, .tokens = tokens };
    return parseOrDie(name, parse_ctx);
}

pub fn check(id: u32, kind: Kind, ctx: Check) Error!void {
    log.debug("Module.check {s}", .{getName(ctx)});
    for (get(id).items) |*item| {
        try item.check(ctx);
    }
    if (kind == .main) checkMain(id, get(id).location, &ctx.s.failer);
    checkUsage(id, ctx);
}

fn checkMain(id: u32, location: Location, failer: *Failer) void {
    const main_id = get(id).map.get("main") orelse {
        failer.fail(location, "`main` function not found", .{});
        return;
    };
    const item = &get(id).items_info[main_id];
    if (item.kind != .fun) {
        failer.fail(item.name.loc, "item `main` is not a function", .{});
    }
    item.used = true;
}

pub fn get(id: u32) *Module {
    return &ok.mods.items[id];
}

pub const Kind = enum {
    main,
    simple,
};
