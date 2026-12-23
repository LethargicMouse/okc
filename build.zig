const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const mod = b.addModule("ok", .{
        .root_source_file = b.path("src/ok.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "okc",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "ok", .module = mod }},
        }),
    });
    b.installArtifact(exe);
    const run_step = b.step("run", "Run the app");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    const mod_tests = b.addTest(.{ .root_module = mod });
    const run_mod_tests = b.addRunArtifact(mod_tests);
    const exe_tests = b.addTest(.{ .root_module = exe.root_module });
    const run_exe_tests = b.addRunArtifact(exe_tests);
    run_mod_tests.step.dependOn(&run_exe_tests.step);
    const zlinter = @import("zlinter");
    const lint_cmd = b.step("lint", "Lint source code.");
    const lint_step = step: {
        var builder = zlinter.builder(b, .{});
        inline for (@typeInfo(zlinter.BuiltinLintRule).@"enum".field_values) |field_value| {
            const rule: zlinter.BuiltinLintRule = @fromBackingInt(field_value);
            if (rule == .require_doc_comment or
                rule == .import_ordering or
                rule == .declaration_naming or
                rule == .no_global_vars or
                rule == .field_naming) continue;
            builder.addRule(.{ .builtin = rule }, .{});
        }
        break :step builder.build();
    };
    lint_cmd.dependOn(lint_step);
    lint_step.dependOn(&run_exe_tests.step);
    lint_step.dependOn(&run_mod_tests.step);
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_exe_tests.step);
    test_step.dependOn(&run_mod_tests.step);
    test_step.dependOn(lint_cmd);
}
