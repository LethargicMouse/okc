const std = @import("std");
const Build = std.Build;
const Step = std.Build.Step;

const zlinter = @import("zlinter");

pub fn build(b: *Build) void {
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

    const run_step = b.addRunArtifact(exe);
    run_step.addPassthruArgs();
    run_step.step.dependOn(b.getInstallStep());

    const mod_tests = b.addTest(.{ .root_module = mod });
    mod_tests.step.dependOn(&exe.step);

    const run_mod_tests = b.addRunArtifact(mod_tests);

    const lint_step = makeLintStep(b);
    lint_step.dependOn(&exe.step);

    const run_cmd = b.step("run", "Run the app");
    run_cmd.dependOn(&run_step.step);

    const test_cmd = b.step("test", "Run tests");
    test_cmd.dependOn(&run_mod_tests.step);
    test_cmd.dependOn(lint_step);

    const lint_cmd = b.step("lint", "Lint source code.");
    lint_cmd.dependOn(lint_step);
}

fn makeLintStep(b: *Build) *Step {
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
    return builder.build();
}
