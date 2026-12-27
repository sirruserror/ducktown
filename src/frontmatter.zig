const std = @import("std");

pub const Meta = std.StringHashMap([]const u8);

pub const Parsed = struct {
    meta: Meta,
    body: []const u8,
};

fn nextLine(text: []const u8, pos: *usize) ?[]const u8 {
    if (pos.* >= text.len) return null;
    const start = pos.*;
    const nl = std.mem.indexOfScalarPos(u8, text, start, '\n') orelse text.len;
    var line = text[start..nl];
    if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
    pos.* = if (nl < text.len) nl + 1 else text.len;
    return line;
}

fn parseMetaLine(allocator: std.mem.Allocator, meta: *Meta, raw: []const u8) !void {
    const line = std.mem.trim(u8, raw, " \t");
    if (line.len == 0 or line[0] == '#' or std.mem.indexOfScalar(u8, line, ':') == null) return;
    const colon = std.mem.indexOfScalar(u8, line, ':').?;
    var key = std.mem.trim(u8, line[0..colon], " \t");
    const key_owned = try allocator.alloc(u8, key.len);
    for (key, 0..) |c, i| key_owned[i] = switch (c) {
        'A'...'Z' => std.ascii.toLower(c),
        '-', ' ' => '_',
        else => c,
    };
    key = key_owned;
    var value = std.mem.trim(u8, line[colon + 1 ..], " \t");
    if (value.len >= 2 and ((value[0] == '"' and value[value.len - 1] == '"') or (value[0] == '\'' and value[value.len - 1] == '\''))) {
        value = value[1 .. value.len - 1];
    }
    if (std.ascii.eqlIgnoreCase(value, "true") or std.ascii.eqlIgnoreCase(value, "yes")) {
        value = "true";
    } else if (std.ascii.eqlIgnoreCase(value, "false") or std.ascii.eqlIgnoreCase(value, "no")) {
        value = "false";
    }
    try meta.put(key, value);
}

pub fn parse(allocator: std.mem.Allocator, raw: []const u8) !Parsed {
    var meta = Meta.init(allocator);
    var pos: usize = 0;
    const first = nextLine(raw, &pos) orelse return .{ .meta = meta, .body = raw };
    if (!std.mem.eql(u8, std.mem.trim(u8, first, " \t"), "---")) {
        return .{ .meta = meta, .body = raw };
    }
    while (nextLine(raw, &pos)) |line| {
        const trimmed = std.mem.trim(u8, line, " \t");
        if (std.mem.eql(u8, trimmed, "---")) {
            return .{ .meta = meta, .body = raw[pos..] };
        }
        try parseMetaLine(allocator, &meta, line);
    }
    // No closing marker: treat the whole file as body.
    meta.clearRetainingCapacity();
    return .{ .meta = meta, .body = raw };
}

pub fn isTrue(value: ?[]const u8) bool {
    const v = value orelse return false;
    return std.ascii.eqlIgnoreCase(std.mem.trim(u8, v, " \t"), "true");
}

test "front matter parses scalar and list values" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const parsed = try parse(arena.allocator(),
        \\---
        \\title: "Hello"
        \\description: A page
        \\draft: true
        \\tags: one, two
        \\---
        \\# Body
    );
    try std.testing.expectEqualStrings("Hello", parsed.meta.get("title").?);
    try std.testing.expectEqualStrings("true", parsed.meta.get("draft").?);
    try std.testing.expect(isTrue(parsed.meta.get("draft")));
    try std.testing.expectEqualStrings("# Body", parsed.body);
    try std.testing.expect(parsed.meta.get("missing") == null);
}

test "front matter without closing marker is plain body" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const raw = "---\ntitle: no close\n# still body\n";
    const parsed = try parse(arena.allocator(), raw);
    try std.testing.expectEqualStrings(raw, parsed.body);
    try std.testing.expect(parsed.meta.get("title") == null);
}
