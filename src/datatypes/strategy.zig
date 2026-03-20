const std = @import("std");
const rule = @import("rule.zig");

pub const Rule = rule.Rule;

pub const Strategy = union(enum) {
    rule:     Rule,
    topdown:  *const Strategy,
    bottomup: *const Strategy,
    // anywhere: *const Strategy,
    once:     *const Strategy,
    seq:      struct { left: *const Strategy, right: *const Strategy },
    try_s:    *const Strategy,
    repeat:   *const Strategy,
    all:      *const Strategy,
    one:      *const Strategy,
};
