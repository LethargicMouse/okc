const std = @import("std");
const ArrayList = std.ArrayList;
const StringHashMap = std.StringHashMapUnmanaged;
const assert = std.debug.assert;
const log = std.log;
const spawn = std.process.spawn;
const Dir = std.Io.Dir;
const Io = std.Io;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Memo = @import("memo.zig").Memo;
const Module = @import("Module.zig");
pub const Typ = @import("typ.zig").Typ;
const util = @import("util.zig");

pub const Error = error{ OutOfMemory, Handled };

pub var io: Io = undefined;
pub var gpa: Allocator = undefined;
pub var initialized = false;

pub var arena: ArenaAllocator = undefined;
pub var typ_memo: Memo(Typ) = undefined;
pub var mods: ArrayList(Module) = undefined;
pub var mods_info: ArrayList(Module.Info) = undefined;
pub var mods_map: StringHashMap(u32) = undefined;

pub fn init(iio: Io, igpa: Allocator) void {
    assert(!initialized);
    io = iio;
    gpa = igpa;
    initialized = true;
}

pub fn compile(path: []const u8) Error!void {
    assert(initialized);

    arena = .init(gpa);
    defer arena.deinit();

    typ_memo = .{};
    defer typ_memo.deinit();

    mods = .empty;
    defer mods.deinit(gpa);
    defer for (mods.items) |*mod| mod.deinit();

    mods_info = .empty;
    defer mods_info.deinit(gpa);
    defer for (mods_info.items) |*info| info.deinit();

    mods_map = .empty;
    defer mods_map.deinit(gpa);

    const root = Dir.path.dirname(path) orelse ".";
    const name = Dir.path.stem(path);

    try mods.append(gpa, try .read(path, name, null));
    try mods_map.put(gpa, name, 0);

    var check = Check.State{};
    defer check.deinit(gpa);

    const ctx = Check{
        .typ_memo = &typ_memo,
        .s = &check,
        .mod_id = 0,
        .root = root,
    };

    try mods_info.append(gpa, try .init(Module.get(0).items.len, gpa));
    try Module.fillMap(0, &ctx.s.failer);
    try Module.check(0, .main, ctx);

    while (ctx.s.check_queue.popFront()) |mod_id| {
        try Module.check(mod_id, .simple, ctx.inMod(mod_id));
    }
    try ctx.s.failer.ensureNoErrors();

    Io.Dir.cwd().createDirPath(io, build_dir_path) catch {
        log.err("failed to create `" ++ build_dir_path ++ "`", .{});
        return error.Handled;
    };

    var write_buf: [4096]u8 = undefined;

    const file = Io.Dir.cwd().createFile(io, out_ll_path, .{}) catch {
        log.err("failed to create `{s}`", .{out_ll_path});
        return error.Handled;
    };
    defer file.close(io);

    var codegen_ctx = Codegen{ .file = file, .writer = file.writer(io, &write_buf) };
    defer codegen_ctx.deinit();

    Module.gen(0, &codegen_ctx) catch |err| switch (err) {
        error.WriteFailed => {
            log.err("failed to write to `" ++ out_ll_path ++ "`", .{});
            return error.Handled;
        },
        error.OutOfMemory => return error.OutOfMemory,
        error.Handled => return error.Handled,
    };

    const code = try runCmd(&.{ "clang", "-o", out_path, out_ll_path });
    // `Checker` should prevent incorrect IR
    assert(code == 0);
}

pub fn runCmd(argv: []const []const u8) Error!u8 {
    assert(initialized);
    var child = spawn(io, .{ .argv = argv }) catch {
        log.err("failed to run `{f}`", .{util.Concat{ .items = argv }});
        return error.Handled;
    };
    const term = child.wait(io) catch {
        log.err("failed to wait for `{f}`", .{util.Concat{ .items = argv }});
        return error.Handled;
    };
    return switch (term) {
        .exited => |code| code,
        .signal, .stopped, .unknown => 1,
    };
}

const build_dir_path = "build";
const out_ll_path = build_dir_path ++ "/out.ll";
pub const out_path = build_dir_path ++ "/out";

test {
    _ = @import("tests.zig");
}
