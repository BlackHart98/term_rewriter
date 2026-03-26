const std = @import("std");
const rule = @import("rule.zig");

pub const Rule = rule.Rule;

// I intend to phase this guy out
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


pub const StrategyV2 = union(enum) {
    id,
    fail,
    rule:           *const Rule,

    where:          *const StrategyV2,
    try_s:          *const StrategyV2,
    seq:            struct { left: *const StrategyV2, right: *const StrategyV2 },
    choice:         struct { left: *const StrategyV2, right: *const StrategyV2 },
    guarded_choice: struct { s1: *const StrategyV2, s2: *const StrategyV2, s3: *const StrategyV2 },
    if_then_else:   struct { @"if": *const StrategyV2, @"then": *const StrategyV2, @"else": *const StrategyV2},
    
    all:            *const StrategyV2,
    one:            *const StrategyV2,
    topdown:        *const StrategyV2,
    bottomup:       *const StrategyV2,
};


pub const Instr = union(enum) {
    id,                         // identity transformation
    fail,                       // Set state to fail
    rule:       *const Rule,

    jump:       usize,
    jump_ok:    usize,
    jump_fail:  usize,

    call:       usize,
    ret,

    save:       usize,
    commit,
    revert,

    // traversal
    push_child, // focus = first child, push cursor frame
    next_child, // focus = next child, fail if exhausted
    pop_child,  // discard cursor frame, restore focus to parent
    put_node,   // reconstruct parent from cursor scratch, focus = new TermId
};


pub const Compiler = struct {
    code: std.ArrayList(Instr),
    subs: std.AutoHashMapUnmanaged(usize, u32),
    const Self = @This();

    pub const empty: Self = .{
        .code = .empty,
        .subs = .empty,
    };

    pub fn deinit(self: *Compiler, gpa: std.mem.Allocator) void {
        self.code.deinit(gpa);
        self.subs.deinit(gpa);
    }

    pub fn finalize(self: *Compiler, gpa: std.mem.Allocator) ![]const Instr {
        return self.code.toOwnedSlice(gpa);
    }

    fn here(self: *Compiler) usize {
        return self.code.items.len;
    }

    fn emit(self: *Compiler, gpa: std.mem.Allocator, instr: Instr) !usize {
        const addr = self.here();
        try self.code.append(gpa, instr);
        return addr;
    }

    fn hole(self: *Compiler, gpa: std.mem.Allocator, instr: Instr) !usize {
        return self.emit(gpa, instr);
    }

    // Patch is used to resolve points ahead
    fn patch(self: *Compiler, addr: usize, target: usize) void {
        switch (self.code.items[addr]) {
            .jump      => self.code.items[addr] = .{ .jump      = target },
            .jump_ok   => self.code.items[addr] = .{ .jump_ok   = target },
            .jump_fail => self.code.items[addr] = .{ .jump_fail = target },
            .save      => self.code.items[addr] = .{ .save      = target },
            else       => unreachable,
        }
    }

    // Collect traversal strategies
    fn collect(self: *Compiler, gpa: std.mem.Allocator, temp_a: std.mem.Allocator, strat: *const StrategyV2) !void {
        const CollectionFrame = struct {cursor: *const StrategyV2};
        var stack: std.ArrayList(CollectionFrame) = .empty;
        defer stack.deinit(temp_a);
        try stack.append(temp_a, .{ .cursor =  strat });
        while (stack.pop()) |elem|{
            switch (elem.cursor.*) {
                .topdown  => |body| {
                    if (!self.subs.contains(@intFromPtr(elem.cursor))) {
                        try self.subs.put(gpa, @intFromPtr(elem.cursor), 0);
                        try stack.append(temp_a, .{ .cursor = body });
                    }
                },
                .bottomup => |body| {
                    if (!self.subs.contains(@intFromPtr(elem.cursor))) {
                        try self.subs.put(gpa, @intFromPtr(elem.cursor), 0);
                        try stack.append(temp_a, .{ .cursor = body });
                    }
                },
                .seq    => |v| { try stack.append(temp_a, .{ .cursor = v.left }); try stack.append(temp_a, .{ .cursor = v.right });},
                .choice => |v| { try stack.append(temp_a, .{ .cursor = v.left }); try stack.append(temp_a, .{ .cursor = v.right });},
                .if_then_else => |v| { 
                    try stack.append(temp_a, .{ .cursor = v.@"if" });
                    try stack.append(temp_a, .{ .cursor = v.@"then" }); 
                    try stack.append(temp_a, .{ .cursor = v.@"else" });},
                .all    => |v| try stack.append(temp_a, .{ .cursor = v }),
                .one    => |v| try stack.append(temp_a, .{ .cursor = v }),
                else    => {},
            }
        }
    }

    // Compile strategies
    pub fn compile(self: *Compiler, gpa: std.mem.Allocator, strat: *const StrategyV2) !void {
        switch (strat.*) {
            .id     => _ = try self.emit(gpa, .id),
            .fail   => _ = try self.emit(gpa, .fail),
            .rule   => |r| _ = try self.emit(gpa, .{ .rule = r }),
            .seq    => |v| {
                try self.compile(gpa, v.left);
                const bail = try self.hole(gpa, .{ .jump_fail = 0 });
                try self.compile(gpa, v.right);
                self.patch(bail, self.here());
                _          = try self.emit(gpa, .id);
            },
            .where   => |v| {
                const savepoint = try self.hole(gpa, .{ .save = 0 });
                try self.compile(gpa, v);
                _               = try self.emit(gpa, .revert);
                self.patch(savepoint, self.here());

            },
            .try_s   => |v| {
                // desugar choice(l, r) to guarded_choice(l, id, r)
                const desugared_try: *const StrategyV2 = &.{
                    .guarded_choice = .{
                        .s1 = v,
                        .s2 = &.id,
                        .s3 = &.id,
                    }
                };
                try self.compile(gpa, desugared_try);
            },
            .choice  => |v| {
                // desugar choice(l, r) to guarded_choice(l, id, r)
                const desugared_choice: *const StrategyV2 = &.{
                    .guarded_choice = .{
                        .s1 = v.left,
                        .s2 = &.id,
                        .s3 = v.right,
                    }
                };
                try self.compile(gpa, desugared_choice);
            },
            .if_then_else => |v| {
                // desugar if_then_else(x, y, z) to guarded_choice(where(x), y, z)
                const desugared_if: *const StrategyV2 = &.{
                    .guarded_choice = .{
                        .s1 = &.{
                            .where = v.@"if"
                        },
                        .s2 = v.@"then",
                        .s3 = v.@"else",
                    }
                };
                try self.compile(gpa, desugared_if);
            },
            .guarded_choice => |v| {
                const savepoint = try self.hole(gpa, .{ .save = 0 }); 
                try self.compile(gpa, v.s1);

                _               = try self.emit(gpa, .commit);
                try self.compile(gpa, v.s2);
                const bail      = try self.hole(gpa, .{ .jump = 0 });
                self.patch(savepoint, self.here());

                try self.compile(gpa, v.s3);
                self.patch(bail, self.here());
                _               = try self.emit(gpa, .id);
            },
            else => unreachable,
        }
    }

    pub fn compileStrategy(self: *Compiler, gpa: std.mem.Allocator, temp_a: std.mem.Allocator, strat: *const StrategyV2) ![]const Instr {
        try self.collect(gpa, temp_a, strat);
        try self.compile(gpa, strat);
        return self.finalize(gpa);
    }
};
