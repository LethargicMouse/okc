const std = @import("std");
const process = std.process;
const ArrayList = std.ArrayList;
const assert = std.debug.assert;
const SafeAllocator = std.heap.SafeAllocator;
const log = std.log;
const Init = std.process.Init;

const ok = @import("ok");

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
    ok.init(ini.io, gpa);
    var iter = ini.minimal.args.iterate();
    // skip exec name
    assert(iter.skip());
    if (iter.next()) |path| {
        try ok.compile(path);
        var argv = ArrayList([]const u8).empty;
        defer argv.deinit(gpa);
        try argv.append(gpa, ok.out_path);
        while (iter.next()) |arg| {
            try argv.append(gpa, arg);
        }
        return ok.runCmd(argv.items);
    } else {
        log.err("no source path given", .{});
        return error.Handled;
    }
}

test {
    _ = &main;
}
