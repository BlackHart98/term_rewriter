const std = @import("std");
const term_store = @import("term_store.zig");

pub const ConstructorId = term_store.ConstructorId;
pub const TermArity = term_store.TermArity;

pub const PatternKind = enum(u8) {
    CONS,
    VARIABLE,
    WILDCARD,
};

pub const Pattern = struct {
    kind:     PatternKind,
    cons_id:  ?ConstructorId,
    variable: ?[]const u8,
    children: []const Pattern,

    // pub fn initWildcard() Pattern {
    //     return .{
    //         .kind     = .WILDCARD,
    //         .cons_id  = null,
    //         .variable = null,
    //         .children = &.{},
    //     };
    // }

    // pub fn initVariable(var_id: u32) Pattern {
    //     return .{
    //         .kind     = .VARIABLE,
    //         .cons_id  = null,
    //         .variable = var_id,
    //         .children = &.{},
    //     };
    // }

    // pub fn initCons(
    //     gpa: std.mem.Allocator,
    //     cons_id: ConstructorId,
    //     children: []const Pattern,
    // ) !Pattern {
    //     const owned = try gpa.dupe(Pattern, children);
    //     return .{
    //         .kind     = .CONS,
    //         .cons_id  = cons_id,
    //         .variable = null,
    //         .children = owned,
    //     };
    // }

    // pub fn deinit(self: *Pattern, gpa: std.mem.Allocator) void {
    //     for (self.children) |*child| {
    //         var c = child.*;
    //         c.deinit(gpa);
    //     }
    //     gpa.free(self.children);
    // }

    // pub fn getTermKindFromChildCount(self: *const Pattern) usize {
    //     return self.children.len;
    // }

    pub fn getArity(self: *const Pattern) TermArity {
        std.debug.assert(.CONS == self.kind);
        return switch (self.children.len) {
            0       => .NODE0,
            1       => .NODE1,
            2       => .NODE2,
            3       => .NODE3,
            else    => .NODEN
        };
    }
};
