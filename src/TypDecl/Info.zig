const std = @import("std");
const StringHashMap = std.StringHashMapUnmanaged;
const Allocator = std.mem.Allocator;

const Check = @import("../Check.zig");
const Name = @import("../Name.zig");
const TypDecl = @import("../TypDecl.zig");

const Info = @This();
generics: []const Name,
