watch:
    watchexec -c -w Std -w Std.ok -w Std_Test.ok -w src "zig build test --error-style minimal_clear"

run name *args:
  zig build run {{args}} -- examples/{{name}}.ok
