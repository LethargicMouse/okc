const std = @import("std");
const HashMap = std.HashMap;
const hash_map = std.hash_map;
const Wyhash = std.hash.Wyhash;

pub fn SliceHashMap(K: type, V: type) type {
    return HashMap([]const K, V, Context(K), hash_map.default_max_load_percentage).Unmanaged;
}

fn Context(K: type) type {
    return struct {
        pub fn hash(_: @This(), keys: []const K) u64 {
            var hasher = Wyhash.init(0);
            for (keys) |key| {
                key.hashIn(&hasher);
            }
            return hasher.final();
        }

        pub fn eql(_: @This(), as: []const K, bs: []const K) bool {
            if (as.len != bs.len) {
                return false;
            }
            for (as, bs) |a, b| {
                if (!a.eql(b)) {
                    return false;
                }
            }
            return true;
        }
    };
}
