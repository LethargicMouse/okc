const std = @import("std");

pub const Codegen = @import("Codegen.zig");
pub const ConcatStr = @import("ConcatStr.zig");
pub const Counter = @import("Counter.zig");
pub const Expr = @import("Expr.zig");
pub const Failer = @import("Failer.zig");
pub const HashMap = @import("hash_map.zig").HashMap;
pub const Item = @import("Item.zig");
pub const Layout = @import("Layout.zig");
pub const Lexeme = @import("lexeme.zig").Lexeme;
pub const Lexer = @import("Lexer.zig");
pub const Location = @import("Location.zig");
pub const Memo = @import("memo.zig").Memo;
pub const Module = @import("Module.zig");
pub const Parser = @import("Parser.zig");
pub const Pos = @import("Pos.zig");
pub const Program = @import("Program.zig");
pub const PtrHashMap = @import("ptr_hash_map.zig").PtrHashMap;
pub const SliceHashMap = @import("slice_hash_map.zig").SliceHashMap;
pub const Source = @import("Source.zig");
pub const Stmt = @import("Stmt.zig");
pub const Typ = @import("typ.zig").Typ;
pub const Val = @import("val.zig").Val;

pub const std_options: std.Options = .{
    .log_level = .debug,
};

pub fn main(init: std.process.Init) u8 {
    const code = run(init) catch |err| {
        switch (err) {
            error.Handled => {},
            error.OutOfMemory => std.log.err("out of memory", .{}),
        }
        return 1;
    };
    return code;
}

const more_stack_trace_frames = false;

fn run(init: std.process.Init) !u8 {
    if (more_stack_trace_frames) {
        var safe = std.heap.SafeAllocator.init(init.gpa, .{
            .stack_trace_frames = 20,
        });
        defer _ = safe.deinit();
        return runCLI(init.io, safe.allocator(), init.minimal.args);
    }
    return runCLI(init.io, init.gpa, init.minimal.args);
}

fn runCLI(io: std.Io, gpa: std.mem.Allocator, args: std.process.Args) !u8 {
    var iter = args.iterate();
    // skip exec name
    std.debug.assert(iter.skip());
    if (iter.next()) |path| {
        return runFile(io, gpa, path, &iter);
    } else {
        std.log.err("no source path given", .{});
        return error.Handled;
    }
}

const build_dir_path = "build";
const out_ll_path = build_dir_path ++ "/out.ll";
pub const out_path = build_dir_path ++ "/out";

pub fn runFile(
    io: std.Io,
    gpa: std.mem.Allocator,
    path: []const u8,
    passthru: *std.process.Args.Iterator,
) !u8 {
    try compile(io, gpa, path);
    var argv = std.ArrayList([]const u8).empty;
    defer argv.deinit(gpa);
    try argv.append(gpa, out_path);
    while (passthru.next()) |arg| {
        try argv.append(gpa, arg);
    }
    return runCmd(io, argv.items);
}

pub fn compile(io: std.Io, gpa: std.mem.Allocator, path: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    Typ.memo = .init(gpa);
    defer Typ.memo.deinit();

    const root = std.Io.Dir.path.dirname(path) orelse ".";
    const name = std.Io.Dir.path.stem(path);
    const module: Module = try .read(path, name, io, gpa, &arena, null);
    var failer: Failer = .init();
    var program: Program = .init(gpa);
    defer program.deinit(gpa);
    try program.ast_modules.append(gpa, module);
    var check_queue = std.Deque(usize).empty;
    defer check_queue.deinit(gpa);
    var checked: std.StringHashMap(void) = .init(gpa);
    defer checked.deinit();
    var check_ctx: Module.Check = .{
        .io = io,
        .gpa = gpa,
        .arena = &arena,
        .failer = &failer,
        .program = &program,
        .checked_mods = &checked,
        .check_queue = &check_queue,
        .root = root,
        .mod_id = 0,
    };
    try module.makeInfo(check_ctx);
    try module.check(.main, check_ctx);
    while (check_queue.popFront()) |mod_id| {
        check_ctx.mod_id = mod_id;
        try program.ast_modules.items[mod_id].check(.simple, check_ctx);
    }
    try failer.ensureNoErrors();

    std.Io.Dir.cwd().createDirPath(io, build_dir_path) catch {
        std.log.err("failed to create `" ++ build_dir_path ++ "`", .{});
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
    });
    defer codegen_ctx.deinit();
    module.gen(name, &codegen_ctx) catch |err| switch (err) {
        error.WriteFailed => {
            std.log.err("failed to write to `" ++ out_ll_path ++ "`", .{});
            return error.Handled;
        },
        error.OutOfMemory => return error.OutOfMemory,
    };

    const code = try runCmd(io, &.{ "clang", "-o", out_path, out_ll_path });
    // `Checker` should prevent incorrect IR
    std.debug.assert(code == 0);
}

fn runCmd(io: std.Io, argv: []const []const u8) !u8 {
    var child = std.process.spawn(io, .{ .argv = argv }) catch {
        std.log.err("failed to run `{f}`", .{ConcatStr{ .items = argv }});
        return error.Handled;
    };
    const term = child.wait(io) catch {
        std.log.err("failed to wait for `{f}`", .{ConcatStr{ .items = argv }});
        return error.Handled;
    };
    return switch (term) {
        .exited => |code| code,
        .signal, .stopped, .unknown => 1,
    };
}

// numbered to enable `<`
pub const ControlFlow = enum(u2) {
    cont = 0,
    brek = 1,
    ret = 2,
    never = 3,
};

test {
    _ = &main;
    _ = @import("tests.zig");
}
