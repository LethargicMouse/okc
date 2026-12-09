const std = @import("std");
const Dir = std.Io.Dir;
const process = std.process;
const ArenaAllocator = std.heap.ArenaAllocator;
const Io = std.Io;
const ArrayList = std.ArrayList;
const assert = std.debug.assert;
const SafeAllocator = std.heap.SafeAllocator;
const log = std.log;
const Init = std.process.Init;
const Allocator = std.mem.Allocator;

const util = @import("util.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Memo = @import("memo.zig").Memo;
const Module = @import("Module.zig");
const Program = @import("Program.zig");
const Typ = @import("typ.zig").Typ;

pub const std_options: std.Options = .{ .log_level = .debug };

pub fn main(init: Init) u8 {
    return run(init) catch |err| {
        switch (err) {
            error.Handled => {},
            error.OutOfMemory => log.err("out of memory", .{}),
        }
        return 1;
    };
}

const more_stack_trace_frames = false;

fn run(ini: Init) !u8 {
    var gpa = ini.gpa;
    var safe: SafeAllocator = undefined;
    if (more_stack_trace_frames) {
        safe = .init(ini.gpa, .{ .stack_trace_frames = 20 });
        gpa = safe.allocator();
    }
    defer if (more_stack_trace_frames) {
        _ = safe.deinit();
    };
    var iter = ini.minimal.args.iterate();
    // skip exec name
    assert(iter.skip());
    if (iter.next()) |path| {
        try compile(ini.io, gpa, path);
        var argv = ArrayList([]const u8).empty;
        defer argv.deinit(gpa);
        try argv.append(gpa, out_path);
        while (iter.next()) |arg| {
            try argv.append(gpa, arg);
        }
        return runCmd(ini.io, argv.items);
    } else {
        log.err("no source path given", .{});
        return error.Handled;
    }
}

const build_dir_path = "build";
const out_ll_path = build_dir_path ++ "/out.ll";
pub const out_path = build_dir_path ++ "/out";

pub fn compile(io: Io, gpa: Allocator, path: []const u8) Error!void {
    var arena: ArenaAllocator = .init(gpa);
    defer arena.deinit();

    var typ_memo = Memo(Typ){};
    defer typ_memo.deinit(gpa);

    const root = Dir.path.dirname(path) orelse ".";
    const name = Dir.path.stem(path);
    const module = try Module.read(path, name, null, .{
        .io = io,
        .gpa = gpa,
        .arena = &arena,
        .typ_memo = &typ_memo,
    });

    var program: Program = .init(gpa);
    defer program.deinit(gpa);

    try program.ast_modules.append(gpa, module);

    var check = Check.State.init(gpa);
    defer check.deinit(gpa);

    const ctx = Check{
        .typ_memo = &typ_memo,
        .s = &check,
        .arena = &arena,
        .gpa = gpa,
        .io = io,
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
    const code = try runCmd(io, &.{ "clang", "-o", out_path, out_ll_path });
    // `Checker` should prevent incorrect IR
    assert(code == 0);
}

pub const Error = error{ OutOfMemory, Handled };

fn runCmd(io: Io, argv: []const []const u8) Error!u8 {
    var child = process.spawn(io, .{ .argv = argv }) catch {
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

test {
    _ = &main;
    _ = @import("tests.zig");
}
