const std = @import("std");
const core = @import("core/core.zig");
const misc = @import("misc.zig");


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
    try misc.debugPrint(&ts, &sn, ternary_node);

    var compiler: core.Compiler = .empty;
    defer compiler.deinit(allocator);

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

    // topdown_strat = seq(to_add, to_add).
    const topdown_strat: *const core.StrategyV2 = &.{
        .choice = .{
            .left = &.{
                .rule = &.{
                    .id = try sn.intern(allocator, "to-add"),
                    .lhs = lhs_pat,
                    .rhs = rhs_pat,
                }},
            .right = &.{
                .rule = &.{
                    .id = try sn.intern(allocator, "to-add"),
                    .lhs = lhs_pat,
                    .rhs = rhs_pat,
                }},
        }
    };

    var temp_arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer temp_arena.deinit();

    const tallocator = temp_arena.allocator();
    const strat_bin: []const core.Instr = try compiler.compileStrategy(allocator, tallocator, topdown_strat);
    try misc.serializeInstr(strat_bin); // debug printer
}