const std = @import("std");

// StringInterner
pub const StringId = u32;
// Unmanaged string interner struct
pub const StringInterner = struct {
    data: std.ArrayList(u8),
    offsets: std.ArrayList(u32),
    str_lens: std.ArrayList(u32),

    index: std.StringHashMapUnmanaged(StringId),

    pub fn deinit(self: *StringInterner, gpa: std.mem.Allocator) void {
        self.data.deinit(gpa);
        self.offsets.deinit(gpa);
        self.str_lens.deinit(gpa);
        self.index.deinit(gpa);
    }

    pub fn intern(self: *StringInterner, gpa: std.mem.Allocator, str: []const u8) !StringId {
        if (self.index.get(str)) |id| return id;
        const str_id: StringId = @intCast(self.offsets.items.len);
        const off: u32 = @intCast(self.data.items.len);
        const str_len: u32 = @intCast(str.len);
        try self.data.appendSlice(gpa, str);
        try self.offsets.append(gpa, off);
        try self.str_lens.append(gpa, str_len);
        try self.index.put(gpa, str, str_id);
        return str_id;
    }

    pub fn getString(self: *const StringInterner, str_id: StringId) []const u8 {
        std.debug.assert(str_id < self.offsets.items.len and str_id < self.str_lens.items.len);
        const off = self.offsets.items[str_id];
        const end = off + self.str_lens.items[str_id];
        return self.data.items[off..end];
    }
    
};
