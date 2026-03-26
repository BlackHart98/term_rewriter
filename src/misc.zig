const std = @import("std");
const core = @import("core/core.zig");


pub fn debugPrint(ts: *const core.TermStore, s: *const core.StringInterner, term_id: core.TermId) !void {
    const meta = ts.metadata.items[term_id];
    switch (meta.arity) {
        .NODE0 => {
            std.debug.print("Node zero arity {s}()\n", .{s.getString(meta.kind)});
        },
        .NODE1 => {
            std.debug.print("Node 1 arity {s}(_)\n", .{s.getString(meta.kind)});
        },
        .NODE2 => {
            std.debug.print("Node 2 arity {s}(_, _)\n", .{s.getString(meta.kind)});
        },
        .NODE3 => {
            std.debug.print("Node 3 arity {s}(_, _, _)\n", .{s.getString(meta.kind)});
        },
        else => {
            std.debug.print("Node n-arity {s}(...)\n", .{s.getString(meta.kind)});
        },
    }
}


// debug print
pub fn serializeInstr(strat_bin: []const core.Instr) !void {
    for (strat_bin, 0..) |item, idx| {
        switch (item) {
            .id         => std.debug.print("[{}]: id\n", .{idx}),
            .fail       => std.debug.print("[{}]: fail\n", .{idx}),
            .rule       => |v| std.debug.print("[{}]: rule id@{}\n", .{idx, @intFromPtr(v)}),

            .jump       => |v| std.debug.print("[{}]: jump {}\n", .{idx, v}),
            .jump_ok    => |v| std.debug.print("[{}]: jump_ok {}\n", .{idx, v}),
            .jump_fail  => |v| std.debug.print("[{}]: jump_fail {}\n", .{idx, v}),

            .call       => |v| std.debug.print("[{}]: call {}\n", .{idx, v}),
            .ret        => std.debug.print("[{}]: ret\n", .{idx}),

            .save       => |v| std.debug.print("[{}]: save {}\n", .{idx, v}),
            .commit     => std.debug.print("[{}]: commit\n", .{idx}),

            .push_child => std.debug.print("[{}]: push_child\n", .{idx}),
            .next_child => std.debug.print("[{}]: next_child\n", .{idx}),
            .pop_child  => std.debug.print("[{}]: pop_child\n", .{idx}),
            .put_node   => std.debug.print("[{}]: put_node\n", .{idx}),
            .revert     => std.debug.print("[{}]: revert\n", .{idx}),
        }
    }
}