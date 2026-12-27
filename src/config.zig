const std = @import("std");
const Io = std.Io;

pub const JsOptions = struct {
    entries: []const []const u8 = &.{},
    outdir: []const u8 = "assets",
    minify: bool = false,
    sourcemap: bool = false,
    target: []const u8 = "browser",
    format: []const u8 = "esm",
};

pub const LegacyFile = struct {
    name: []const u8,
    path: []const u8,
};

pub const Config = struct {
    title: []const u8 = "My Ducktown Site",
    description: []const u8 = "",
    base_url: []const u8 = "",
    language: []const u8 = "en",
    content_dir: []const u8 = "content",
    output_dir: []const u8 = "public",
    static_dir: ?[]const u8 = "static",
    template: ?[]const u8 = null,
    stylesheet: ?[]const u8 = null,
    script: ?[]const u8 = null,
    clean: bool = true,
    pretty_urls: bool = false,
    highlight: bool = true,
    js: JsOptions = .{},
    legacy: bool = false,
    legacy_files: []const LegacyFile = &.{},
    config_path: ?[]const u8 = null,
};

const default_config_names = [_][]const u8{ "ducktown.json", "site.json", "config/Sitefile", "Sitefile", ".Site" };

fn stripJsonComments(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    var in_string = false;
    var quote: u8 = 0;
    while (i < input.len) {
        const c = input[i];
        if (in_string) {
            try out.append(allocator, c);
            if (c == '\\' and i + 1 < input.len) {
                i += 1;
                try out.append(allocator, input[i]);
            } else if (c == quote) {
                in_string = false;
            }
            i += 1;
            continue;
        }
        if (c == '"') {
            in_string = true;
            quote = c;
            try out.append(allocator, c);
            i += 1;
            continue;
        }
        if (c == '/' and i + 1 < input.len and input[i + 1] == '/') {
            while (i < input.len and input[i] != '\n') : (i += 1) {}
            continue;
        }
        if (c == '/' and i + 1 < input.len and input[i + 1] == '*') {
            i += 2;
            while (i + 1 < input.len and !(input[i] == '*' and input[i + 1] == '/')) : (i += 1) {}
            if (i + 1 < input.len) i += 2 else i = input.len;
            continue;
        }
        try out.append(allocator, c);
        i += 1;
    }
    return out.toOwnedSlice(allocator);
}

fn valueString(value: std.json.Value, key: []const u8) ?[]const u8 {
    if (value != .object) return null;
    const field = value.object.get(key) orelse return null;
    return switch (field) {
        .string => |s| s,
        else => null,
    };
}

fn valueBool(value: std.json.Value, key: []const u8) ?bool {
    if (value != .object) return null;
    const field = value.object.get(key) orelse return null;
    return switch (field) {
        .bool => |b| b,
        else => null,
    };
}

fn parseJsOptions(allocator: std.mem.Allocator, value: std.json.Value) !JsOptions {
    var out = JsOptions{};
    if (value == .array) {
        var entries: std.ArrayList([]const u8) = .empty;
        for (value.array.items) |item| {
            if (item == .string) try entries.append(allocator, item.string);
        }
        out.entries = try entries.toOwnedSlice(allocator);
        return out;
    }
    if (value != .object) return out;
    if (valueString(value, "outdir")) |s| out.outdir = s;
    if (valueBool(value, "minify")) |b| out.minify = b;
    if (valueBool(value, "sourcemap")) |b| out.sourcemap = b;
    if (valueString(value, "target")) |s| out.target = s;
    if (valueString(value, "format")) |s| out.format = s;
    if (value.object.get("entries")) |entries_val| {
        if (entries_val == .array) {
            var entries: std.ArrayList([]const u8) = .empty;
            for (entries_val.array.items) |item| {
                if (item == .string) try entries.append(allocator, item.string);
            }
            out.entries = try entries.toOwnedSlice(allocator);
        }
    }
    return out;
}

fn parseLegacy(allocator: std.mem.Allocator, value: std.json.Value, cfg: *Config) !void {
    cfg.legacy = true;
    cfg.content_dir = "build/marks";
    cfg.output_dir = "build/out";
    cfg.static_dir = null;
    cfg.pretty_urls = false;
    if (value.object.get("metadata")) |meta_val| {
        if (meta_val == .object) {
            if (meta_val.object.get("Title")) |v| if (v == .string) {
                cfg.title = v.string;
            };
            if (meta_val.object.get("Description")) |v| if (v == .string) {
                cfg.description = v.string;
            };
            if (meta_val.object.get("Stylesheet-file")) |v| if (v == .string and v.string.len > 0) {
                cfg.stylesheet = v.string;
            };
            if (meta_val.object.get("Script-file")) |v| if (v == .string and v.string.len > 0) {
                cfg.script = v.string;
            };
        }
    }
    if (value.object.get("Files")) |files_val| {
        if (files_val == .object) {
            var files: std.ArrayList(LegacyFile) = .empty;
            var it = files_val.object.iterator();
            while (it.next()) |entry| {
                if (entry.value_ptr.* == .string) {
                    try files.append(allocator, .{
                        .name = try allocator.dupe(u8, entry.key_ptr.*),
                        .path = try allocator.dupe(u8, entry.value_ptr.string),
                    });
                }
            }
            cfg.legacy_files = try files.toOwnedSlice(allocator);
        }
    }
}

fn findConfigFile(io: Io, root: Io.Dir, explicit: ?[]const u8) !?[]const u8 {
    if (explicit) |path| {
        root.access(io, path, .{ .read = true }) catch return error.ConfigNotFound;
        return path;
    }
    for (default_config_names) |name| {
        root.access(io, name, .{ .read = true }) catch continue;
        return name;
    }
    return null;
}

pub fn load(allocator: std.mem.Allocator, io: Io, root: Io.Dir, explicit_config: ?[]const u8) !Config {
    var cfg = Config{};
    const config_name = (try findConfigFile(io, root, explicit_config)) orelse return cfg;
    cfg.config_path = try allocator.dupe(u8, config_name);
    const raw = try root.readFileAlloc(io, config_name, allocator, .unlimited);
    const cleaned = try stripJsonComments(allocator, raw);
    const value = std.json.parseFromSliceLeaky(std.json.Value, allocator, cleaned, .{}) catch return error.InvalidConfig;
    if (value != .object) return error.InvalidConfig;

    if (value.object.contains("metadata") and value.object.contains("Files")) {
        try parseLegacy(allocator, value, &cfg);
        return cfg;
    }

    if (valueString(value, "title") orelse valueString(value, "site_name")) |t| cfg.title = t;
    if (valueString(value, "description")) |s| cfg.description = s;
    if (valueString(value, "base_url")) |s| cfg.base_url = s;
    if (valueString(value, "language")) |s| cfg.language = s;
    if (valueString(value, "content_dir")) |s| cfg.content_dir = s;
    if (valueString(value, "output_dir")) |s| cfg.output_dir = s;
    if (value.object.get("static_dir")) |v| switch (v) {
        .string => |s| cfg.static_dir = s,
        .null => cfg.static_dir = null,
        else => {},
    };
    if (value.object.get("template")) |v| switch (v) {
        .string => |s| if (s.len > 0) {
            cfg.template = s;
        },
        .null => cfg.template = null,
        else => {},
    };
    if (value.object.get("stylesheet")) |v| switch (v) {
        .string => |s| if (s.len > 0) {
            cfg.stylesheet = s;
        },
        .null => cfg.stylesheet = null,
        else => {},
    };
    if (value.object.get("script")) |v| switch (v) {
        .string => |s| if (s.len > 0) {
            cfg.script = s;
        },
        .null => cfg.script = null,
        else => {},
    };
    if (valueBool(value, "clean")) |b| cfg.clean = b;
    if (valueBool(value, "pretty_urls")) |b| cfg.pretty_urls = b;
    if (valueBool(value, "highlight")) |b| cfg.highlight = b;
    if (value.object.get("js")) |js_val| {
        cfg.js = try parseJsOptions(allocator, js_val);
    }
    return cfg;
}

test "config parses js options and comments" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cleaned = try stripJsonComments(a,
        \\{
        \\  // title
        \\  "title": "Test", /* block */
        \\  "js": { "entries": ["src/app.ts", "src/ui.tsx"], "minify": true, "outdir": "assets" },
        \\  "pretty_urls": true
        \\}
    );
    const value = try std.json.parseFromSliceLeaky(std.json.Value, a, cleaned, .{});
    try std.testing.expectEqualStrings("Test", valueString(value, "title").?);
    const js = try parseJsOptions(a, value.object.get("js").?);
    try std.testing.expectEqual(@as(usize, 2), js.entries.len);
    try std.testing.expect(js.minify);
    try std.testing.expectEqualStrings("assets", js.outdir);
}
