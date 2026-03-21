const std = @import("std");


pub const ConstructorId = u16;
pub const TermId = u32; // index of the node on the metadata table


pub const TermArity = enum(u3) {
    NODE0, NODE1, NODE2, NODE3, NODEN
};


pub const Metadata = packed struct(u64) {
    free:       u7, // I have not decided what I will use this for
    tombstone:  u1,  // Used by the garbage collector to make living/dead nodes
    kind:       u16, // The node type Add, Div etc.
    @"type":    u8,  // This is used to encode the type of the data, which can be node, int, str, real etc.
    arity:      TermArity,  // Numbers of parameters in the node 0, 1, 2, 3, ...N
    location:   u29  // Location in the node ith arity table
};


pub const TermStoreConfig = struct {
    max_metadata: u32 = 500_000, // This is use to tune the Garbage collector trigger (tentative)
};

// Snapshot
pub const Snapshot = struct {
    metadata_mark:        u32,
    node_0_mark:          u32,
    node_1_mark:          u32,
    node_2_mark:          u32,
    node_3_mark:          u32,
    node_n_mark:          u32,
    node_n_offsets_mark:  u32,
    node_n_children_mark: u32,
    tombstoned:           std.ArrayList(TermId),
};


// Node partitions
pub const Node0 = struct {
    metadata_id:    u32,
    constructor:    ConstructorId,
    fingerprint:    u32,
};


pub const Node1 = struct {
    metadata_id:    u32,
    constructor:    ConstructorId,
    fingerprint:    u32,
    child:          TermId,
};


pub const Node2 = struct {
    metadata_id:    u32,
    constructor:    ConstructorId,
    fingerprint:    u32,
    children:       [2]TermId,
};


pub const Node3 = struct {
    metadata_id:    u32,
    constructor:    ConstructorId,
    fingerprint:    u32,
    children:       [3]TermId,
};


pub const NodeN = struct {
    metadata_id:    u32,
    constructor:    ConstructorId,
    fingerprint:    u32,
    offset:         u32,
};


pub const Node0Table = struct {nodes: std.ArrayList(Node0)};
pub const Node1Table = struct {nodes: std.ArrayList(Node1)};
pub const Node2Table = struct {nodes: std.ArrayList(Node2)};
pub const Node3Table = struct {nodes: std.ArrayList(Node3)};
pub const NodeNTable = struct {
    nodes: std.ArrayList(NodeN),
    offsets: std.ArrayList(u32),
    children: std.ArrayList(TermId),
};

pub const TermStore = struct {
    config: TermStoreConfig,
    metadata: std.ArrayList(Metadata),
    node_0: Node0Table,
    node_1: Node1Table,
    node_2: Node2Table,
    node_3: Node3Table,
    node_n: NodeNTable,

    pub fn init() TermStore {
        return .{
            .metadata = .empty,
            .node_0 = .{.nodes = .empty},
            .node_1 = .{.nodes = .empty}, 
            .node_2 = .{.nodes = .empty}, 
            .node_3 = .{.nodes = .empty},
            .node_n = .{
                .nodes      = .empty,
                .offsets    = .empty, 
                .children   = .empty
            },
        };
    }

    pub fn deinit(self: *TermStore, gpa: std.mem.Allocator) void {
        self.metadata.deinit(gpa);
        self.node_0.nodes.deinit(gpa);
        self.node_1.nodes.deinit(gpa);
        self.node_2.nodes.deinit(gpa);
        self.node_3.nodes.deinit(gpa);
        self.node_n.nodes.deinit(gpa);
        self.node_n.offsets.deinit(gpa);
        self.node_n.children.deinit(gpa);
    }

    fn putMetadata(
        self: *TermStore,
        gpa: std.mem.Allocator,
        location: u29,
        arity: TermArity,
        kind: u16,
        type_: u8,
    ) !TermId {
        if (self.metadata.items.len >= self.config.max_metadata) {
            try self.compact(gpa);
            if (self.metadata.items.len >= self.config.max_metadata) {
                return error.TermStoreExhausted;
            }
        }
        const id: TermId = @intCast(self.metadata.items.len);
        try self.metadata.append(gpa, .{
            .location  = location,
            .arity     = arity,
            .kind      = kind,
            .@"type"   = type_,
            .tombstone = 0,
            .free      = 0,
        });
        return id;
    }

    fn putNode0(
        self: *TermStore,
        gpa: std.mem.Allocator,
        cons: ConstructorId,
        // value: u64,
    ) !TermId {
        const location: u29 = @intCast(self.node_0.nodes.items.len);
        const id = try self.putMetadata(gpa, location, .NODE0, cons, 0);
        try self.node_0.nodes.append(gpa, .{
            .metadata_id = id,
            .constructor = cons,
            .fingerprint = 0,
            // .value       = value,
        });
        return id;
    }

    fn putNode1(
        self: *TermStore,
        gpa: std.mem.Allocator,
        cons: ConstructorId,
        child_0: TermId,
    ) !TermId {
        const location: u29 = @intCast(self.node_1.nodes.items.len);
        const id = try self.putMetadata(gpa, location, .NODE1, cons, 0);
        try self.node_1.nodes.append(gpa, .{
            .metadata_id = id,
            .constructor = cons,
            .fingerprint = 0,
            .child       = child_0,
        });
        return id;
    }

    fn putNode2(
        self: *TermStore,
        gpa: std.mem.Allocator,
        cons: ConstructorId,
        child_0: TermId,
        child_1: TermId,
    ) !TermId {
        const location: u29 = @intCast(self.node_2.nodes.items.len);
        const id = try self.putMetadata(gpa, location, .NODE2, cons, 0);
        try self.node_2.nodes.append(gpa, .{
            .metadata_id    = id,
            .constructor    = cons,
            .fingerprint    = 0,
            .children       = [_]TermId{child_0, child_1,},
        });
        return id;
    }

    fn putNode3(
        self: *TermStore,
        gpa: std.mem.Allocator,
        cons: ConstructorId,
        child_0: TermId,
        child_1: TermId,
        child_2: TermId,
    ) !TermId {
        const location: u29 = @intCast(self.node_3.nodes.items.len);
        const id = try self.putMetadata(gpa, location, .NODE3, cons, 0);
        try self.node_3.nodes.append(gpa, .{
            .metadata_id    = id,
            .constructor    = cons,
            .fingerprint    = 0,
            .children       = [_]TermId{child_0, child_1, child_2,}
        });
        return id;
    }

    fn putNodeN(
        self: *TermStore,
        gpa: std.mem.Allocator,
        cons: ConstructorId,
        children: []const TermId,
    ) !TermId {
        std.debug.assert(children.len > 3);
        const location: u29 = @intCast(self.node_n.nodes.items.len);
        const id = try self.putMetadata(gpa, location, .NODEN, cons, 0);
        const offset: u32 = @intCast(self.node_n.offsets.items.len);
        try self.node_n.offsets.append(gpa, @intCast(self.node_n.children.items.len));
        try self.node_n.children.appendSlice(gpa, children);
        try self.node_n.nodes.append(gpa, .{
            .metadata_id = id,
            .constructor = cons,
            .fingerprint = 0,
            .offset      = offset,
        });
        return id;
    }

    pub fn putNode(
        self: *TermStore,
        gpa: std.mem.Allocator,
        cons: ConstructorId,
        children: []const TermId,
    ) !TermId {
        switch (children.len) {
            0    => return self.putNode0(gpa, cons,),
            1    => return self.putNode1(gpa, cons, children[0]),
            2    => return self.putNode2(gpa, cons, children[0], children[1]),
            3    => return self.putNode3(gpa, cons, children[0], children[1], children[2]),
            else => return self.putNodeN(gpa, cons, children),
        }
    }

    pub fn getConstructor(self: *const TermStore, term_id: TermId) ConstructorId {
        return self.metadata.items[term_id].kind;
    }

    pub fn getArity(self: *const TermStore, term_id: TermId) u3 {
        return self.metadata.items[term_id].arity;
    }

    pub fn getFingerprint(self: *const TermStore, term_id: TermId) u64 {
        const meta = self.metadata.items[term_id];
        return switch (meta.arity) {
            0 => self.node_0.nodes.items[meta.location].fingerprint,
            1 => self.node_1.nodes.items[meta.location].fingerprint,
            2 => self.node_2.nodes.items[meta.location].fingerprint,
            3 => self.node_3.nodes.items[meta.location].fingerprint,
            4 => self.node_n.nodes.items[meta.location].fingerprint,
            else => unreachable,
        };
    }

    pub fn getChild(
        self: *const TermStore,
        term_id: TermId,
        child_idx: u32,
    ) ?TermId {
        const meta = self.metadata.items[term_id];
        const loc  = meta.location;
        return switch (meta.arity) {
            .NODE0 => null,
            .NODE1 => self.node_1.nodes.items[loc].child,
            .NODE2 => switch (child_idx) {
                0 => self.node_2.nodes.items[loc].children[0],
                1 => self.node_2.nodes.items[loc].children[1],
                else => unreachable,
            },
            .NODE3 => switch (child_idx) {
                0 => self.node_3.nodes.items[loc].children[0],
                1 => self.node_3.nodes.items[loc].children[1],
                2 => self.node_3.nodes.items[loc].children[2],
                else => unreachable,
            },
            .NODEN => blk: {
                const node  = self.node_n.nodes.items[loc];
                const start = self.node_n.offsets.items[node.offset];
                break :blk self.node_n.children.items[start + child_idx];
            },
        };
    }

    pub fn getNodeNCount(self: *const TermStore, term_id: TermId) usize {
        const meta = self.metadata.items[term_id];
        std.debug.assert(4 == meta.arity);
        const node  = self.node_n.nodes.items[meta.location];
        const start = self.node_n.offsets.items[node.offset];
        const end   = if (node.offset + 1 < self.node_n.offsets.items.len)
            self.node_n.offsets.items[node.offset + 1]
        else
            self.node_n.children.items.len;
        return end - start;
    }

    pub fn tombstone(
        self: *TermStore,
        gpa: std.mem.Allocator,
        term_id: TermId,
        snapshot: ?*Snapshot,
    ) !void {
        self.metadata.items[term_id].tombstone = 1;
        if (snapshot) |s| {
            try s.tombstoned.append(gpa, term_id);
        }
    }


    pub fn takeSnapshot(self: *const TermStore) Snapshot {
        return .{
            .metadata_mark        = @intCast(self.metadata.items.len),
            .node_0_mark          = @intCast(self.node_0.nodes.items.len),
            .node_1_mark          = @intCast(self.node_1.nodes.items.len),
            .node_2_mark          = @intCast(self.node_2.nodes.items.len),
            .node_3_mark          = @intCast(self.node_3.nodes.items.len),
            .node_n_mark          = @intCast(self.node_n.nodes.items.len),
            .node_n_offsets_mark  = @intCast(self.node_n.offsets.items.len),
            .node_n_children_mark = @intCast(self.node_n.children.items.len),
            .tombstoned           = .empty,
        };
    }


    pub fn restoreSnapshot(self: *TermStore, gpa: std.mem.Allocator, snapshot: *Snapshot) void {
        // restore tombstoned nodes
        for (snapshot.tombstoned.items) |term_id| {
            self.metadata.items[term_id].tombstone = 0;
        }
        // truncate arrays
        self.metadata.shrinkRetainingCapacity(snapshot.metadata_mark);
        self.node_0.nodes.shrinkRetainingCapacity(snapshot.node_0_mark);
        self.node_1.nodes.shrinkRetainingCapacity(snapshot.node_1_mark);
        self.node_2.nodes.shrinkRetainingCapacity(snapshot.node_2_mark);
        self.node_3.nodes.shrinkRetainingCapacity(snapshot.node_3_mark);
        self.node_n.nodes.shrinkRetainingCapacity(snapshot.node_n_mark);
        self.node_n.offsets.shrinkRetainingCapacity(snapshot.node_n_offsets_mark);
        self.node_n.children.shrinkRetainingCapacity(snapshot.node_n_children_mark);
        // clean up tombstone list
        snapshot.tombstoned.deinit(gpa);
    }


    fn compactPartition(
        self: *TermStore,
        comptime NodeType: type,
        nodes: *std.ArrayList(NodeType),
    ) void {
        var write_idx: u32 = 0;
        for (nodes.items) |node| {
            const meta = &self.metadata.items[node.metadata_id];
            if (1 == meta.tombstone) continue;
            nodes.items[write_idx] = node;
            meta.location = @intCast(write_idx);
            write_idx += 1;
        }
        nodes.shrinkRetainingCapacity(write_idx);
    }

    fn compactNodeN(self: *TermStore, gpa: std.mem.Allocator) !void {
        var new_children = std.ArrayList(TermId).empty;
        var new_offsets  = std.ArrayList(u32).empty;
        var write_idx: u32 = 0;

        for (self.node_n.nodes.items) |*node| {
            const meta = &self.metadata.items[node.metadata_id];
            if (1 == meta.tombstone) continue;

            const start    = self.node_n.offsets.items[node.offset];
            const end      = if (node.offset + 1 < self.node_n.offsets.items.len)
                self.node_n.offsets.items[node.offset + 1]
            else
                self.node_n.children.items.len;
            const children = self.node_n.children.items[start..end];

            const new_offset: u32 = @intCast(new_offsets.items.len);
            try new_offsets.append(gpa, @intCast(new_children.items.len));
            try new_children.appendSlice(gpa, children);

            node.offset   = new_offset;
            meta.location = @intCast(write_idx);
            self.node_n.nodes.items[write_idx] = node.*;
            write_idx += 1;
        }

        self.node_n.nodes.shrinkRetainingCapacity(write_idx);
        self.node_n.children.deinit(gpa);
        self.node_n.offsets.deinit(gpa);
        self.node_n.children = new_children;
        self.node_n.offsets  = new_offsets;
    }

    pub fn compact(self: *TermStore, gpa: std.mem.Allocator) !void {
        self.compactPartition(Node0, &self.node_0.nodes);
        self.compactPartition(Node1, &self.node_1.nodes);
        self.compactPartition(Node2, &self.node_2.nodes);
        self.compactPartition(Node3, &self.node_3.nodes);
        try self.compactNodeN(gpa);

        // compact metadata last — after all locations are updated
        var write_idx: u32 = 0;
        for (self.metadata.items) |meta| {
            if (1 == meta.tombstone) continue;
            self.metadata.items[write_idx] = meta;
            write_idx += 1;
        }
        self.metadata.shrinkRetainingCapacity(write_idx);
    }

    // Structural equality
    pub fn eql(self: *const TermStore, temp_a: std.mem.Allocator, t1: TermId, t2: TermId) !bool {
        const EqualStackFrame = struct {t1: TermId, t2: TermId,};
        var frame: std.ArrayList(EqualStackFrame) = .empty;
        defer frame.deinit(temp_a);
        var result: bool = true;
        try frame.append(temp_a, .{.t1 = t1, .t2 = t2});
        while (0 < frame.items.len) {
            const local_frame = frame.pop();
            if (local_frame) |elem| {
                const meta_lhs = self.metadata.items[elem.t1];
                const meta_rhs = self.metadata.items[elem.t2];
                const loc_lhs: usize = meta_lhs.location;
                const loc_rhs: usize = meta_rhs.location;
                if (meta_lhs.arity != meta_rhs.arity) {result = false; break;}
                switch (meta_lhs.arity) {
                    .NODE0 => {
                        if (meta_lhs.kind != meta_rhs.kind) {
                            result = false; break;
                        }
                    },
                    .NODE1 => {
                        if (meta_lhs.kind != meta_rhs.kind) {
                            result = false; break;
                        }
                        try frame.append(temp_a, .{.t1 = self.node_1.nodes.items[loc_lhs].child, .t2 = self.node_1.nodes.items[loc_rhs].child});
                    },
                    .NODE2 => {
                        if (meta_lhs.kind != meta_rhs.kind) {
                            result = false; break;
                        }
                        inline for (0..2) |idx| {
                            try frame.append(temp_a, .{
                                .t1 = self.node_2.nodes.items[loc_lhs].children[2 - (idx + 1)], 
                                .t2 = self.node_2.nodes.items[loc_rhs].children[2 - (idx + 1)]});
                        }
                    },
                    .NODE3 => {
                        if (meta_lhs.kind != meta_rhs.kind) {
                            result = false; break;
                        }
                        inline for (0..3) |idx| {
                            try frame.append(temp_a, .{
                                .t1 = self.node_3.nodes.items[loc_lhs].children[3 - (idx + 1)], 
                                .t2 = self.node_3.nodes.items[loc_rhs].children[3 - (idx + 1)]});
                        }
                    },
                    .NODEN => {
                        @panic("Not yet implemented!");
                    },
                }
            }
        }
        return result;
    }
};