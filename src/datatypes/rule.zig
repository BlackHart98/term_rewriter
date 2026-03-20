const std = @import("std");
const term = @import("term_store.zig");
const pattern = @import("pattern.zig");
const interner = @import("common.zig");

pub const TermId = term.TermId;
pub const Pattern = pattern.Pattern;
pub const PatternKind = pattern.PatternKind;
pub const RuleId = interner.StringId;

pub const Binding = struct {
    var_id:  u32,
    term_id: TermId,
};

pub const MatchResult = union(enum) {
    success: []Binding,
    failure,
};

pub const RuleError = error{
    WildcardInRhs,
    UnboundVariableInRhs,
    EmptyLhs,
    TooManyVariables,
};

pub const Rule = struct {
    id:  RuleId,
    lhs: Pattern,
    rhs: Pattern,

    pub fn init(
        id: RuleId,
        lhs: Pattern,
        rhs: Pattern,
        context_bindings: ?[]const Binding,
    ) RuleError!Rule {
        try validateLhs(&lhs);
        try validateRhs(&lhs, &rhs, context_bindings);
        return .{ .id = id, .lhs = lhs, .rhs = rhs };
    }

    pub fn deinit(self: *Rule, gpa: std.mem.Allocator) void {
        self.lhs.deinit(gpa);
        self.rhs.deinit(gpa);
    }

    fn validateLhs(p: *const Pattern) RuleError!void {
        if (p.kind != .CONS) return RuleError.EmptyLhs;
    }

    fn validateRhs(lhs: *const Pattern, rhs: *const Pattern, context_bindings: ?[]const Binding) RuleError!void {
        var lhs_vars: [256]u32 = undefined;
        var lhs_var_count: usize = 0;
        // collect LHS variables
        collectVars(lhs, &lhs_vars, &lhs_var_count);
        // merge context bindings
        if (context_bindings) |bindings| {
            for (bindings) |b| {
                if (256 <= lhs_var_count) return RuleError.TooManyVariables;
                lhs_vars[lhs_var_count] = b.var_id;
                lhs_var_count += 1;
            }
        }
        try checkRhs(rhs, &lhs_vars, lhs_var_count);
    }

    fn collectVars(p: *const Pattern, vars: *[256]u32, count: *usize) void {
        switch (p.kind) {
            .VARIABLE => {
                vars[count.*] = p.variable.?;
                count.* += 1;
            },
            .CONS => {
                for (p.children) |*child| {
                    collectVars(child, vars, count);
                }
            },
            .WILDCARD => {},
        }
    }

    fn checkRhs(p: *const Pattern, lhs_vars: *const [256]u32, lhs_var_count: usize,) RuleError!void {
        switch (p.kind) {
            .WILDCARD => return RuleError.WildcardInRhs,
            .VARIABLE => {
                const var_id = p.variable.?;
                for (lhs_vars[0..lhs_var_count]) |v| {
                    if (v == var_id) return;
                }
                return RuleError.UnboundVariableInRhs;
            },
            .CONS => {
                for (p.children) |*child| {
                    try checkRhs(child, lhs_vars, lhs_var_count);
                }
            },
        }
    }
};
