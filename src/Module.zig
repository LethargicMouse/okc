const std = @import("std");
const assert = std.debug.assert;
const mem = std.mem;
const log = std.log;
const Allocator = std.mem.Allocator;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Item = @import("Item.zig");
const Lexeme = @import("lexeme.zig").Lexeme;
const Lexer = @import("Lexer.zig");
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Module = @import("Module.zig");
pub const GenInfo = @import("Module/GenInfo.zig");
pub const Info = @import("Module/Info.zig");
const Name = @import("Name.zig");
const Parse = @import("Parse.zig");
const Source = @import("Source.zig");
const Typ = @import("typ.zig").Typ;
const TypDecl = @import("TypDecl.zig");

name: []const u8,
items: []Item,
location: Location,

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
    return ctx.program.ast_modules.items[ctx.mod_id].name;
}

pub fn load(
    dirs: []const []const u8,
    name: Name,
    ctx: Check,
) Error!void {
    if (ctx.program.map.contains(name.b)) {
        return;
    }
    const new_id = ctx.program.modules.items.len;
    try ctx.program.map.put(ok.gpa, name.b, new_id);
    const path = try makePath(dirs, name.b, ctx);
    log.debug("Module.load {s}", .{path});
    const module = try Module.read(path, name.b, name.loc);
    try ctx.program.ast_modules.append(ok.gpa, module);
    if (!ctx.s.checked_mods.contains(name.b)) {
        try ctx.s.check_queue.pushBack(ok.gpa, new_id);
        try ctx.s.checked_mods.put(ok.gpa, name.b, {});
    }
    try module.makeInfo(ctx.inMod(new_id));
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
        .location = location,
    };
}

pub fn gen(self: Module, name: []const u8, ctx: *Codegen) Codegen.Error!void {
    const info = try self.makeGenInfo(ok.gpa, name);
    try ctx.modules.put(ok.gpa, name, info);
    ctx.module = info;
    try ctx.writer.interface.writeAll("target triple = \"x86_64-pc-linux-gnu\"");
    try TypDecl.genSlice(ctx);
    try Item.Fun.GenReq.handle(.{
        .module = ctx.module,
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

pub fn makeGenInfo(self: Module, gpa: Allocator, name: []const u8) Allocator.Error!*GenInfo {
    const res = try gpa.create(GenInfo);
    res.* = .init(gpa, name);
    for (self.items) |item| {
        const item_name = if (mem.eql(u8, item.name.b, "Self")) name else item.name.b;
        try res.items.put(item_name, item.kind);
    }
    return res;
}

pub fn makeInfo(self: Module, ctx: Check) Error!void {
    assert(ctx.mod_id == ctx.program.modules.items.len);
    var info = try Info.init(self.items, ok.gpa);
    for (self.items, 0..) |item, i| {
        const name = Name{
            .loc = item.name.loc,
            .b = if (mem.eql(u8, item.name.b, "Self"))
                self.name
            else
                item.name.b,
        };
        assert(!mem.eql(u8, name.b, "Self"));
        log.debug("load {s}.{s}", .{ self.name, name.b });
        if (info.map.get(name.b)) |prev| {
            ctx.s.failer.alreadyDeclared(name, self.items[prev].name.loc);
        } else {
            try info.map.put(name.b, i);
        }
    }
    try ctx.program.modules.append(ok.gpa, info);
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

pub fn check(self: Module, kind: Kind, ctx: Check) Error!void {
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
