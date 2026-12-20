const std = @import("std");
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
const Program = @import("Program.zig");
pub const Typ = @import("typ.zig").Typ;
const util = @import("util.zig");

pub const Error = error{ OutOfMemory, Handled };

pub var io: Io = undefined;
pub var gpa: Allocator = undefined;
pub var initialized = false;
pub var arena: ArenaAllocator = undefined;
pub var typ_memo: Memo(Typ) = undefined;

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

    const root = Dir.path.dirname(path) orelse ".";
    const name = Dir.path.stem(path);
    const module = try Module.read(path, name, null);

    var program = Program{};
    defer program.deinit(gpa);

    try program.ast_modules.append(gpa, module);

    var check = Check.State{};
    defer check.deinit(gpa);

    const ctx = Check{
        .typ_memo = &typ_memo,
        .s = &check,
        .mod_id = 0,
        .program = &program,
        .root = root,
    };
    try module.makeInfo(ctx);
    try module.check(.main, ctx);
    while (ctx.s.check_queue.popFront()) |mod_id| {
        try program.ast_modules.items[mod_id].check(.simple, ctx.inMod(mod_id));
    }
    try ctx.s.failer.ensureNoErrors();
    Io.Dir.cwd().createDirPath(io, build_dir_path) catch {
        log.err("failed to create `" ++ build_dir_path ++ "`", .{});
        return error.Handled;
    };
    var write_buf: [4096]u8 = undefined;
    var codegen_ctx = try Codegen.init(.{
        .io = io,
        .gpa = gpa,
        .arena = &arena,
        .ast_modules = try program.ast_modules.toOwnedSlice(gpa),
        .mods_map = program.map,
        .write_buf = &write_buf,
        .path = out_ll_path,
        .typ_memo = &typ_memo,
    });
    defer codegen_ctx.deinit();

    module.gen(name, &codegen_ctx) catch |err| switch (err) {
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
