const std = @import("std");
const HashMap = std.HashMap;
const hash_map = std.hash_map;
const Wyhash = std.hash.Wyhash;

pub fn PtrHashMap(K: type, V: type) type {
    return HashMap(*const K, V, Context(K), hash_map.default_max_load_percentage).Unmanaged;
}

pub fn Context(K: type) type {
    return struct {
        pub fn hash(_: @This(), key: *const K) u64 {
            var hasher = Wyhash.init(0);
            key.hashIn(&hasher);
            return hasher.final();
        }

        pub fn eql(_: @This(), a: *const K, b: *const K) bool {
            return a.eql(b.*);
        }
    };
}
