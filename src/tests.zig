const std = @import("std");
const assert = std.debug.assert;
const fmt = std.fmt;
const testing = std.testing;
const process = std.process;

const ok = @import("ok.zig");

fn testFileWithCode(comptime name: []const u8, output: []const u8, code: u8) !void {
    assert(ok.initialized);
    const ok_path = fmt.comptimePrint("examples/{s}.ok", .{name});
    try ok.compile(ok_path);

    const run_res = try process.run(ok.gpa, ok.io, .{ .argv = &.{ok.out_path} });
    defer ok.gpa.free(run_res.stdout);
    defer ok.gpa.free(run_res.stderr);

    try testing.expectEqual(run_res.term.exited, code);
    try testing.expectEqualStrings(output, run_res.stdout);
}

fn testFile(comptime name: []const u8, output: []const u8) !void {
    try testFileWithCode(name, output, 0);
}

test "examples" {
    ok.init(testing.io, testing.allocator);
    try testFileWithCode("Empty", "", 123);
    try testFile("Simple_Call", "hello\n");
    try testFile("Simple_Call_2", "123");
    try testFile("Var", "wazzup niggas\n");
    try testFile("Var_Assign", "oh gotta go nvm bye\n");
    try testFile("Arith", "1");
    try testFile("If", "SIXSEVEEEN!\n");
    try testFile("Fizzbuzz", fizzbuzz_output);
    try testFile("Str", "6-7!!!\n");
    try testFile("Void_Fun", "hello\n");
    try testFile("Ignore", "");
    try testFile("Fun_Arg", "hello there\n");
    try testFile("Struct", "six seven\n");
    try ok.compile("examples/Raw_Term.ok");
    try testFile("Nest_Ret", "does return\n");
    try testFile("Unreachable", "reachable\n");
    try testFile("Infer_Struct", "6-7\n");
    try testFile("Mut_Ptr", "six seven\n");
    try testFile("Comment", "comments\n");
    try testFile("Ret_Void", "hello");
    try testFile("Nest_Var", "six\nseven\n");
    try testFile("Generic_Struct", "67\n");
    try testFile("Slice_Elem", "6-7...");
    try testFile("Generic_Fun", "six 7\n");
    try testFile("Mut_Slice", "6 7\n");
    try testFile("Fun_Ptr", "hello\n");
    try testFile("Array_To_Slice", "6 7");
    try testFile("Constant", "six seven\n");
    try testFile("Default_Field", "six seven\n");
    try testFile("Box", "6 7");
    try testFile("Infer_Int", "");
    try testFile("Typed_Array", "six\nseven\n");
    try testFile("For", "six seven\n");
    try testFile("Fizzbuzz_2", fizzbuzz_output);
    try testFile("Subslice", "6\n7\n");
    try testFile("Type_Alias", "hello world");
    try testFile("Method", "katze says six\nkatze says seven\n");
    try testFile("Enum", "go\n");
    try testFile("Enum_Infer", "go\n");
    try testFile("Enum_Array", "go");
    try testFileWithCode("Context", "fatal: can't launch rockets cuz I'm not evil\n", 1);
    try testFile("Maybe", "hello world\n");
    try testFile("Bool_Eq", "");
    try testFile("../Std_Test", "hello world\none two three build/out\n");
}

const fizzbuzz_output =
    \\1
    \\2
    \\fizz
    \\4
    \\buzz
    \\fizz
    \\7
    \\8
    \\fizz
    \\buzz
    \\11
    \\fizz
    \\13
    \\14
    \\fizzbuzz
    \\16
    \\17
    \\fizz
    \\19
    \\buzz
    \\
;
