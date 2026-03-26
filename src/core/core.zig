const std = @import("std");
const term_store = @import("../datatypes/term_store.zig");
const pattern = @import("../datatypes/pattern.zig");
const rule = @import("../datatypes/rule.zig");
const strategy = @import("../datatypes/strategy.zig");
const common = @import("../datatypes/common.zig");

pub const TermId = term_store.TermId;
pub const TermStore = term_store.TermStore;
pub const Snapshot = term_store.Snapshot;
pub const Pattern = pattern.Pattern;
pub const PatternKind = pattern.PatternKind;
pub const Rule = rule.Rule;
pub const Binding = rule.Binding;
pub const MatchResult = rule.MatchResult;
pub const Strategy = strategy.Strategy;
pub const StringInterner = common.StringInterner;
pub const Metadata = term_store.Metadata;
pub const StringId = common.StringId;

// Strategy compiler
pub const Compiler = strategy.Compiler;
pub const StrategyV2 = strategy.StrategyV2;
pub const Instr = strategy.Instr;

pub const ResultFrame = struct {
    constructor:   u16,
    children:      []TermId,
    children_done: u32,
    term_id:       TermId,
};


// Match
pub fn match(gpa: std.mem.Allocator, varn: *StringInterner, ts: TermStore, pat: Pattern, term_id: TermId) !MatchResult {
    const MatchFrame = struct { pat: *const Pattern, term_id: TermId,};
    var bindings: std.ArrayList(Binding) = .empty;

    var stack: std.ArrayList(MatchFrame) = .empty;
    defer stack.deinit(gpa);
    try stack.append(gpa, .{ .pat = &pat, .term_id = term_id });
    while (stack.items.len > 0) {
        const frame = stack.pop().?;
        switch (frame.pat.kind) {
            .WILDCARD => continue,
            .VARIABLE => {
                const variable_name = frame.pat.variable.?;
                const var_id: StringId = try varn.intern(gpa, variable_name);
                try bindings.append(gpa, .{.var_id = var_id, .term_id = frame.term_id,});
            },
            .CONS => {
                const meta = ts.metadata.items[frame.term_id];
                // fail fast from metadata — no node fetch
                if (frame.pat.cons_id.? != meta.kind)   return .failure;
                if (frame.pat.getArity() != meta.arity) return .failure;
                // push children onto stack
                for (frame.pat.children, 0..) |*child_pat, i| {
                    const child_id = ts.getChild(frame.term_id, @intCast(i)) orelse return .failure;
                    try stack.append(gpa, .{.pat = child_pat, .term_id = child_id,});
                }
            },
        }
    }
    // post-processing
    var seen_var = std.mem.zeroInit(std.AutoHashMapUnmanaged(u32, TermId), .{});
    defer seen_var.deinit(gpa);
    for (0..bindings.items.len) |idx| {
        if (seen_var.contains(bindings.items[idx].var_id)) {
            const matched = try ts.eql(
                gpa, bindings.items[idx].term_id, seen_var.get(bindings.items[idx].var_id).?);
            if (!matched) return .failure;
        } else {
            try seen_var.put(gpa, bindings.items[idx].var_id, bindings.items[idx].term_id);
        }
    }
    return .{ .success = bindings.items };
}

// Substitute

pub fn substitute(
    gpa: std.mem.Allocator,
    temp_a: std.mem.Allocator,
    ts: *TermStore,
    varn: *StringInterner,
    rhs: Pattern,
    bindings: []const Binding,
) !TermId {
    const SubstFrame = struct {pat: *const Pattern, parent_id: ?u32, child_idx: u32,};
    var stack: std.ArrayList(SubstFrame)    = .empty;
    var results: std.ArrayList(ResultFrame) = .empty;
    defer stack.deinit(temp_a);
    defer results.deinit(temp_a);

    try stack.append(temp_a, .{.pat = &rhs, .parent_id = null, .child_idx = 0,});
    while (stack.items.len > 0) {
        const frame = stack.pop().?;
        switch (frame.pat.kind) {
            .WILDCARD => unreachable,
            .VARIABLE => {
                const variable_name: []const u8 = frame.pat.variable.?;
                const var_id: StringId = try varn.intern(gpa, variable_name);
                const tid: TermId = blk: {
                    for (bindings) |b| {
                        if (b.var_id == var_id) break :blk b.term_id;
                    }
                    unreachable; // validated rule guarantees all vars bound
                };
                if (frame.parent_id) |pid| {
                    results.items[pid].children[frame.child_idx] = tid;
                    results.items[pid].children_done += 1;
                    try maybeConstruct(gpa, ts, &results, pid);
                }
            },
            .CONS => {
                const child_count: usize = frame.pat.children.len;
                const result_id: u32 = @intCast(results.items.len);
                const children: []TermId = try temp_a.alloc(TermId, child_count);
                try results.append(temp_a, .{
                    .constructor   = frame.pat.cons_id.?,
                    .children      = children,
                    .children_done = 0,
                    .term_id       = undefined,
                });
                if (0 == child_count) {
                    const new_id = try ts.putNode(gpa, frame.pat.cons_id.?, &.{});
                    results.items[result_id].term_id = new_id;
                    if (frame.parent_id) |pid| {
                        results.items[pid].children[frame.child_idx] = new_id;
                        results.items[pid].children_done += 1;
                        try maybeConstruct(gpa, ts, &results, pid);
                    }
                } else {
                    for (frame.pat.children, 0..) |*child, i| {
                        try stack.append(gpa, .{.pat = child, .parent_id = result_id, .child_idx = @intCast(i),});
                    }
                }
            },
        }
    }

    return results.items[0].term_id;
}

fn maybeConstruct(gpa: std.mem.Allocator, ts: *TermStore, results: *std.ArrayList(ResultFrame), result_id: u32) !void {
    const r = &results.items[result_id];
    if (r.children_done == r.children.len) r.term_id = try ts.putNode(gpa, r.constructor, r.children);
}

// Apply

pub fn apply(
    gpa: std.mem.Allocator,
    temp_a: std.mem.Allocator,
    ts: *TermStore,
    varn: *StringInterner,
    strat: *const Strategy,
    term_id: TermId,
    snapshot: ?*Snapshot,
) anyerror!?TermId {
    switch (strat.*) {
        .rule => |r| {
            const result = try match(temp_a, varn, ts.*, r.lhs, term_id);
            switch (result) {
                .failure    => return null,
                .success    => |bindings| {
                    // tombstone old node
                    try ts.tombstone(gpa, term_id, snapshot);
                    return try substitute(gpa, temp_a, ts, varn, r.rhs, bindings);
                },
            }
        },
        .topdown => |s| {
            const result  = try apply(gpa, temp_a, ts, varn, s, term_id, snapshot);
            const current = result orelse term_id;
            return try applyChildren(gpa, temp_a, ts, varn, s, current, snapshot);
        },
        .bottomup => |s| {
            const rewritten = try applyChildren(gpa, temp_a, ts, varn, s, term_id, snapshot);
            const current   = rewritten orelse term_id;
            return try apply(gpa, temp_a, ts, varn, s, current, snapshot);
        },
        // .anywhere => |s| {
        //     const result       = try apply(gpa, temp_a, ts, s, term_id, snapshot);
        //     const child_result = try applyChildren(gpa, temp_a, ts, s, term_id, snapshot);
        //     return result orelse child_result;
        // },
        .once => |s| {
            if (try apply(gpa, temp_a, ts, varn, s, term_id, snapshot)) |result| return result;
            return try applyOne(gpa, temp_a, ts, varn, s, term_id, snapshot);
        },
        .seq => |s| {
            const result = try apply(gpa, temp_a, ts, varn, s.left, term_id, snapshot) orelse return null;
            return try apply(gpa, temp_a, ts, varn, s.right, result, snapshot);
        },
        .try_s => |s| {
            var snap = ts.takeSnapshot();
            const result = try apply(gpa, temp_a, ts, varn, s, term_id, &snap);
            if (null == result) {
                ts.restoreSnapshot(temp_a, &snap);
                return term_id;
            }
            snap.tombstoned.deinit(temp_a);
            return result;
        },
        .repeat => |s| {
            var current = term_id;
            while (true) {
                const result = try apply(gpa, temp_a, ts, varn, s, current, snapshot) orelse break;
                if (try ts.eql(temp_a, current, current)) break;
                current = result;
            }
            return current;
        },
        .all => |s| {
            return try applyChildren(gpa, temp_a, ts, varn, s, term_id, snapshot);
        },
        .one => |s| {
            return try applyOne(gpa, temp_a, ts, varn, s, term_id, snapshot);
        },
    }
}


fn applyChildren(
    gpa: std.mem.Allocator,
    temp_a: std.mem.Allocator,
    ts: *TermStore,
    varn: *StringInterner,
    strat: *const Strategy,
    term_id: TermId,
    snapshot: ?*Snapshot,
) !?TermId {
    const meta  = ts.metadata.items[term_id];
    const arity: usize = @intFromEnum(meta.arity);
    if (0 == arity) return null;

    var changed  = false;
    var children = try temp_a.alloc(TermId, arity);
    for (0..arity) |i| {
        const child_id = ts.getChild(term_id, @intCast(i)).?;
        const new_term_id = try apply(gpa, temp_a, ts, varn, strat, child_id, snapshot);
        if (new_term_id) |new_child| {
            children[i] = new_child;
            changed = true;
        } else {
            children[i] = child_id;
        }
    }

    if (!changed) return null;
    return try ts.putNode(gpa, meta.kind, children);
}


fn applyOne(
    gpa: std.mem.Allocator,
    temp_a: std.mem.Allocator,
    ts: *TermStore,
    varn: *StringInterner,
    strat: *const Strategy,
    term_id: TermId,
    snapshot: ?*Snapshot,
) !?TermId {
    const meta  = ts.metadata.items[term_id];
    const arity: usize = @intFromEnum(meta.arity);
    if (0 == arity) return null;

    var children = try temp_a.alloc(TermId, arity);
    for (0..arity) |i| {
        children[i] = ts.getChild(term_id, @intCast(i)).?;
    }

    for (0..arity) |i| {
        if (try apply(gpa, temp_a, ts, varn, strat, children[i], snapshot)) |new_child| {
            children[i] = new_child;
            return try ts.putNode(gpa, meta.kind, children);
        }
    }
    return null;
}
