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


pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();

    const allocator = arena.allocator();
    var ts: core.TermStore = std.mem.zeroInit(core.TermStore, .{});
    defer ts.deinit(allocator);

    var sn: core.StringInterner = std.mem.zeroInit(core.StringInterner, .{});
    defer sn.deinit(allocator);
    // TernaryIf(None(), None(), Some())
    const ternary_node = try ts.putNode(
        allocator,
        @intCast(try sn.intern(allocator, "TernaryIf")),
        &[_]core.TermId{
            try ts.putNode(allocator, @intCast(try sn.intern(allocator, "Nil")), &[_]core.TermId{}),
            try ts.putNode(allocator, @intCast(try sn.intern(allocator, "Nil")), &[_]core.TermId{}),
            try ts.putNode(allocator, @intCast(try sn.intern(allocator, "Some")), &[_]core.TermId{}),});
    std.debug.print("Ternary node {}!\nSize of metadata is {} bits\n", .{ternary_node, @sizeOf(core.Metadata) * 8});
    try debugPrint(&ts, &sn, ternary_node);
    // Pattern: TenaryIf(x, y, z)
    const lhs_pat: core.Pattern = .{
        .kind = .CONS,
        .cons_id = @intCast(try sn.intern(allocator, "TernaryIf")),
        .variable = null,
        .children = &[_]core.Pattern{
            .{
                .kind = .VARIABLE,
                .cons_id = null,
                .variable = "x",
                .children = &[_]core.Pattern{}
            },
            .{
                .kind = .VARIABLE,
                .cons_id = null,
                .variable = "y",
                .children = &[_]core.Pattern{}
            },
            .{
                .kind = .VARIABLE,
                .cons_id = null,
                .variable = "z",
                .children = &[_]core.Pattern{}
            }
        }
    };
    // Pattern: Add(x, y)
    const rhs_pat: core.Pattern = .{
        .kind = .CONS,
        .cons_id = @intCast(try sn.intern(allocator, "Add")),
        .variable = null,
        .children = &[_]core.Pattern{
            .{
                .kind = .VARIABLE,
                .cons_id = null,
                .variable = "x",
                .children = &[_]core.Pattern{}
            },
            .{
                .kind = .VARIABLE,
                .cons_id = null,
                .variable = "y",
                .children = &[_]core.Pattern{}
            },
        }
    };
    var temp_arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer temp_arena.deinit();
    const temp_allocator = arena.allocator();
    
    var varn: core.StringInterner = std.mem.zeroInit(core.StringInterner, .{});
    defer varn.deinit(allocator);
    const add_node = try core.apply(
        allocator,
        temp_allocator,
        &ts,
        &varn,
        &.{
            .rule = .{
                .id = try sn.intern(allocator, "to-add"),
                .lhs = lhs_pat,
                .rhs = rhs_pat,
            }},
        ternary_node,
        null
    );
    if (add_node) |n| try debugPrint(&ts, &sn, n);
}