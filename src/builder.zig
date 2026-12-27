const std = @import("std");
const Io = std.Io;
const config = @import("config.zig");
const frontmatter = @import("frontmatter.zig");
const markdown = @import("markdown.zig");
const template = @import("template.zig");

pub const version = "0.3.0";
pub const embedded_template = @embedFile("default_template.html");

pub const BuildResult = struct {
    pages: usize,
    drafts: usize,
    static_files: usize,
    js_entries: usize,
    output: []const u8,
    config_path: ?[]const u8,
    title: []const u8,
};

const Page = struct {
    name: []const u8,
    title: []const u8,
    description: []const u8,
    href: []const u8,
    output_rel: []const u8,
    content_html: []const u8,
    draft: bool,
    meta: frontmatter.Meta,
};

const Discovered = struct {
    name: []const u8,
    path: []const u8,
};

fn join(a: std.mem.Allocator, root: []const u8, rel: []const u8) ![]const u8 {
    if (std.fs.path.isAbsolute(rel)) return a.dupe(u8, rel);
    if (root.len == 0 or std.mem.eql(u8, root, ".")) return a.dupe(u8, rel);
    return std.fs.path.join(a, &.{ root, rel });
}

pub fn openRoot(io: Io, root_path: []const u8) !Io.Dir {
    const opts: Io.Dir.OpenOptions = .{ .iterate = true };
    if (std.fs.path.isAbsolute(root_path)) return Io.Dir.openDirAbsolute(io, root_path, opts);
    if (std.mem.eql(u8, root_path, ".") or root_path.len == 0) return Io.Dir.cwd();
    return Io.Dir.cwd().openDir(io, root_path, opts);
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    return std.ascii.eqlIgnoreCase(a, b);
}

fn hasMarkdownExt(path: []const u8) bool {
    return eqlIgnoreCase(std.fs.path.extension(path), ".md") or eqlIgnoreCase(std.fs.path.extension(path), ".markdown");
}

fn cmpDiscovered(_: void, a: Discovered, b: Discovered) bool {
    const ai = eqlIgnoreCase(a.name, "index");
    const bi = eqlIgnoreCase(b.name, "index");
    if (ai != bi) return ai;
    return std.mem.order(u8, a.name, b.name) == .lt;
}

fn prettyUrlPath(a: std.mem.Allocator, name: []const u8, pretty: bool) ![]const u8 {
    if (eqlIgnoreCase(name, "index")) return "index.html";
    if (pretty) return std.fmt.allocPrint(a, "{s}/index.html", .{name});
    return std.fmt.allocPrint(a, "{s}.html", .{name});
}

fn pageHref(a: std.mem.Allocator, name: []const u8, pretty: bool, base_url: []const u8) ![]const u8 {
    const base = std.mem.trimEnd(u8, base_url, "/");
    if (eqlIgnoreCase(name, "index")) {
        if (base.len > 0) return std.fmt.allocPrint(a, "{s}/", .{base});
        return "/";
    }
    if (pretty) {
        if (base.len > 0) return std.fmt.allocPrint(a, "{s}/{s}/", .{ base, name });
        return std.fmt.allocPrint(a, "/{s}/", .{name});
    }
    if (base.len > 0) return std.fmt.allocPrint(a, "{s}/{s}.html", .{ base, name });
    return std.fmt.allocPrint(a, "/{s}.html", .{name});
}

fn loadTemplate(a: std.mem.Allocator, io: Io, root: Io.Dir, cfg: config.Config) ![]const u8 {
    if (cfg.template) |tp| {
        if (root.readFileAlloc(io, tp, a, .unlimited)) |data| return data else |_| {}
    }
    if (root.readFileAlloc(io, "templates/default.html", a, .unlimited)) |data| return data else |_| {}
    return a.dupe(u8, embedded_template);
}

fn discoverPages(a: std.mem.Allocator, io: Io, root: Io.Dir, cfg: config.Config) ![]Discovered {
    var list: std.ArrayList(Discovered) = .empty;
    if (cfg.legacy) {
        for (cfg.legacy_files) |f| {
            try list.append(a, .{ .name = f.name, .path = f.path });
        }
        return list.toOwnedSlice(a);
    }
    var cdir = root.openDir(io, cfg.content_dir, .{ .iterate = true }) catch |e| switch (e) {
        error.FileNotFound => return error.ContentDirNotFound,
        else => return e,
    };
    defer cdir.close(io);
    var walker = try cdir.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const rel = try a.dupe(u8, entry.path);
        if (!hasMarkdownExt(rel)) continue;
        const base = std.fs.path.basename(rel);
        const stem = std.fs.path.stem(base);
        try list.append(a, .{ .name = try a.dupe(u8, stem), .path = try join(a, cfg.content_dir, rel) });
    }
    std.mem.sort(Discovered, list.items, {}, cmpDiscovered);
    return list.toOwnedSlice(a);
}

fn writeFileWithParents(io: Io, dir: Io.Dir, rel_path: []const u8, data: []const u8) !void {
    if (std.fs.path.dirname(rel_path)) |d| {
        if (d.len > 0 and !std.mem.eql(u8, d, ".")) try dir.createDirPath(io, d);
    }
    try dir.writeFile(io, .{ .sub_path = rel_path, .data = data });
}

fn copyStatic(a: std.mem.Allocator, io: Io, root: Io.Dir, out_dir: Io.Dir, static_dir_path: ?[]const u8) !usize {
    const rel_dir = static_dir_path orelse return 0;
    if (rel_dir.len == 0) return 0;
    var sdir = root.openDir(io, rel_dir, .{ .iterate = true }) catch |e| switch (e) {
        error.FileNotFound => return 0,
        else => return e,
    };
    defer sdir.close(io);
    var walker = try sdir.walk(a);
    defer walker.deinit();
    var count: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const rel = try a.dupe(u8, entry.path);
        const data = try sdir.readFileAlloc(io, rel, a, .unlimited);
        try writeFileWithParents(io, out_dir, rel, data);
        count += 1;
    }
    return count;
}

fn copyConfigAsset(a: std.mem.Allocator, io: Io, root: Io.Dir, out_dir: Io.Dir, rel_path: ?[]const u8) !?[]const u8 {
    const path = rel_path orelse return null;
    if (path.len == 0) return null;
    const data = root.readFileAlloc(io, path, a, .unlimited) catch return null;
    const base = std.fs.path.basename(path);
    out_dir.access(io, base, .{ .read = true }) catch {
        try out_dir.writeFile(io, .{ .sub_path = base, .data = data });
    };
    return try std.fmt.allocPrint(a, "/{s}", .{base});
}

fn jsExtensionSupported(path: []const u8) bool {
    const exts = [_][]const u8{ ".js", ".mjs", ".cjs", ".jsx", ".ts", ".mts", ".cts", ".tsx", ".json" };
    const ext = std.fs.path.extension(path);
    for (exts) |e| if (eqlIgnoreCase(ext, e)) return true;
    return false;
}

fn bunConfigValid(cfg: config.JsOptions) bool {
    const targets = [_][]const u8{ "browser", "bun", "node" };
    var ok_t = false;
    for (targets) |t| if (std.mem.eql(u8, cfg.target, t)) {
        ok_t = true;
    };
    if (!ok_t) return false;
    const formats = [_][]const u8{ "esm", "cjs", "iife" };
    var ok_f = false;
    for (formats) |f| if (std.mem.eql(u8, cfg.format, f)) {
        ok_f = true;
    };
    return ok_f;
}

fn bundleJs(io: Io, a: std.mem.Allocator, root_path: []const u8, root: Io.Dir, cfg: config.Config, err_w: *Io.Writer) !usize {
    if (cfg.js.entries.len == 0) return 0;
    if (!bunConfigValid(cfg.js)) {
        try err_w.print("error: invalid js config (target must be browser|bun|node, format esm|cjs|iife)\n", .{});
        return error.InvalidJsConfig;
    }
    const out_subdir = try join(a, cfg.output_dir, cfg.js.outdir);
    try root.createDirPath(io, out_subdir);

    // Reject entry basename collisions up front.
    var names = std.StringHashMap(void).init(a);
    for (cfg.js.entries) |entry| {
        if (!jsExtensionSupported(entry)) {
            try err_w.print("error: unsupported js/ts entry '{s}' (use .js .mjs .cjs .jsx .ts .mts .cts .tsx .json)\n", .{entry});
            return error.UnsupportedJsEntry;
        }
        const stem = std.fs.path.stem(std.fs.path.basename(entry));
        if (names.contains(stem)) {
            try err_w.print("error: two js/ts entries share the output name '{s}.js' (entries: {s})\n", .{ stem, entry });
            return error.DuplicateJsEntry;
        }
        try names.put(stem, {});
        root.access(io, entry, .{ .read = true }) catch {
            try err_w.print("error: js/ts entry not found: {s}\n", .{entry});
            return error.JsEntryNotFound;
        };
    }

    for (cfg.js.entries) |entry| {
        var argv_buf: [16][]const u8 = undefined;
        var argc: usize = 0;
        argv_buf[argc] = "bun";
        argc += 1;
        argv_buf[argc] = "build";
        argc += 1;
        argv_buf[argc] = entry;
        argc += 1;
        argv_buf[argc] = "--outdir";
        argc += 1;
        argv_buf[argc] = out_subdir;
        argc += 1;
        argv_buf[argc] = "--target";
        argc += 1;
        argv_buf[argc] = cfg.js.target;
        argc += 1;
        argv_buf[argc] = "--format";
        argc += 1;
        argv_buf[argc] = cfg.js.format;
        argc += 1;
        if (cfg.js.minify) {
            argv_buf[argc] = "--minify";
            argc += 1;
        }
        if (cfg.js.sourcemap) {
            argv_buf[argc] = "--sourcemap=external";
            argc += 1;
        }
        const res = std.process.run(a, io, .{
            .argv = argv_buf[0..argc],
            .cwd = .{ .path = root_path },
            .stdout_limit = .limited(64 * 1024),
            .stderr_limit = .limited(64 * 1024),
        }) catch |e| {
            try err_w.print("error: could not run bun for '{s}': {s}\n", .{ entry, @errorName(e) });
            return error.JsBundlerUnavailable;
        };
        if (!res.term.success()) {
            try err_w.print("error: bun build failed for '{s}': {s}\n", .{ entry, res.stderr });
            return error.JsBundleFailed;
        }
    }
    return cfg.js.entries.len;
}

fn writeSitemap(io: Io, a: std.mem.Allocator, out_dir: Io.Dir, base_url: []const u8, pages: []const Page) !void {
    if (base_url.len == 0) return;
    const base = std.mem.trimEnd(u8, base_url, "/");
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n");
    for (pages) |p| {
        if (p.draft) continue;
        const loc = if (std.mem.startsWith(u8, p.href, "http://") or std.mem.startsWith(u8, p.href, "https://"))
            p.href
        else if (p.href.len > 0 and p.href[0] == '/')
            try std.fmt.allocPrint(a, "{s}{s}", .{ base, p.href })
        else
            try std.fmt.allocPrint(a, "{s}/{s}", .{ base, p.href });
        try out.appendSlice(a, "  <url><loc>");
        for (loc) |c| {
            switch (c) {
                '&' => try out.appendSlice(a, "&amp;"),
                '<' => try out.appendSlice(a, "&lt;"),
                '>' => try out.appendSlice(a, "&gt;"),
                else => try out.append(a, c),
            }
        }
        try out.appendSlice(a, "</loc></url>\n");
    }
    try out.appendSlice(a, "</urlset>\n");
    try out_dir.writeFile(io, .{ .sub_path = "sitemap.xml", .data = out.items });
}

pub fn build(io: Io, allocator: std.mem.Allocator, root_path: []const u8, explicit_config: ?[]const u8, err_w: *Io.Writer) !BuildResult {
    const a = allocator;
    var root = try openRoot(io, root_path);
    defer if (!std.mem.eql(u8, root_path, ".") and root_path.len != 0) root.close(io);
    const cfg = try config.load(a, io, root, explicit_config);
    const tpl = try loadTemplate(a, io, root, cfg);
    const discovered = try discoverPages(a, io, root, cfg);

    var pages: std.ArrayList(Page) = .empty;
    var drafts: usize = 0;
    for (discovered) |d| {
        const raw = root.readFileAlloc(io, d.path, a, .unlimited) catch |e| {
            try err_w.print("error: could not read page source '{s}': {s}\n", .{ d.path, @errorName(e) });
            return error.PageSourceNotFound;
        };
        const parsed = try frontmatter.parse(a, raw);
        var meta = parsed.meta;
        const title_meta = meta.get("title");
        const description = meta.get("description") orelse cfg.description;
        const draft = frontmatter.isTrue(meta.get("draft"));
        const name = d.name;
        const output_rel = try prettyUrlPath(a, name, cfg.pretty_urls);
        const href = try pageHref(a, name, cfg.pretty_urls, cfg.base_url);
        const ctx = markdown.Context{
            .io = io,
            .allocator = a,
            .root = root,
            .site_title = cfg.title,
            .site_description = cfg.description,
            .site_base_url = cfg.base_url,
            .site_language = cfg.language,
            .page_title = title_meta orelse name,
            .page_description = description,
            .page_date = meta.get("date") orelse "",
            .page_tags = meta.get("tags") orelse "",
            .highlight_enabled = cfg.highlight,
            .meta = &meta,
        };
        const rendered = markdown.render(a, &ctx, parsed.body) catch |e| {
            try err_w.print("error: markdown render failed in '{s}': {s}\n", .{ d.path, @errorName(e) });
            return e;
        };
        const title = if (title_meta) |t| t else (try markdown.extractTitle(a, rendered.html) orelse name);
        try pages.append(a, .{
            .name = name,
            .title = title,
            .description = description,
            .href = href,
            .output_rel = output_rel,
            .content_html = rendered.html,
            .draft = draft,
            .meta = meta,
        });
        if (draft) drafts += 1;
    }

    const out_path = try join(a, root_path, cfg.output_dir);
    if (cfg.clean) {
        try root.deleteTree(io, cfg.output_dir);
    }
    try root.createDirPath(io, cfg.output_dir);
    var out_dir = try root.openDir(io, cfg.output_dir, .{ .iterate = true });
    defer out_dir.close(io);

    // Published page list for navigation.
    var views: std.ArrayList(template.PageView) = .empty;
    for (pages.items) |p| {
        if (p.draft) continue;
        try views.append(a, .{ .name = p.name, .title = p.title, .href = p.href });
    }

    const stylesheet_href = try copyConfigAsset(a, io, root, out_dir, cfg.stylesheet);
    const script_src = try copyConfigAsset(a, io, root, out_dir, cfg.script);

    var published: usize = 0;
    for (pages.items) |p| {
        if (p.draft) continue;
        const nav_html = try template.buildNav(a, views.items, p.name);
        const html = template.apply(a, tpl, .{
            .title = p.title,
            .description = p.description,
            .brand = cfg.title,
            .nav_html = nav_html,
            .content_html = p.content_html,
            .stylesheet_href = stylesheet_href,
            .script_src = script_src,
        }) catch |e| {
            try err_w.print("error: template apply failed in '{s}': {s}\n", .{ p.name, @errorName(e) });
            return e;
        };
        try writeFileWithParents(io, out_dir, p.output_rel, html);
        published += 1;
    }

    const static_count = try copyStatic(a, io, root, out_dir, cfg.static_dir);
    const js_count = try bundleJs(io, a, root_path, root, cfg, err_w);
    try writeSitemap(io, a, out_dir, cfg.base_url, pages.items);

    return .{
        .pages = published,
        .drafts = drafts,
        .static_files = static_count,
        .js_entries = js_count,
        .output = out_path,
        .config_path = cfg.config_path,
        .title = cfg.title,
    };
}

pub fn cleanSite(io: Io, allocator: std.mem.Allocator, root_path: []const u8) !bool {
    const a = allocator;
    var root = try openRoot(io, root_path);
    defer if (!std.mem.eql(u8, root_path, ".") and root_path.len != 0) root.close(io);
    const cfg = try config.load(a, io, root, null);
    _ = root.statFile(io, cfg.output_dir, .{}) catch return false;
    try root.deleteTree(io, cfg.output_dir);
    return true;
}

fn slugifyName(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var last_dash = false;
    for (name) |c| {
        if (std.ascii.isAlphanumeric(c)) {
            try out.append(a, std.ascii.toLower(c));
            last_dash = false;
        } else if (!last_dash and out.items.len > 0) {
            try out.append(a, '-');
            last_dash = true;
        }
    }
    while (out.items.len > 0 and out.items[out.items.len - 1] == '-') _ = out.pop();
    if (out.items.len == 0) return a.dupe(u8, "new-page");
    return out.toOwnedSlice(a);
}

pub fn newPage(io: Io, allocator: std.mem.Allocator, root_path: []const u8, name: []const u8, force: bool, explicit_config: ?[]const u8) ![]const u8 {
    const a = allocator;
    var root = try openRoot(io, root_path);
    defer if (!std.mem.eql(u8, root_path, ".") and root_path.len != 0) root.close(io);
    const cfg = try config.load(a, io, root, explicit_config);
    try root.createDirPath(io, cfg.content_dir);
    const slug = try slugifyName(a, name);
    const rel = try std.fmt.allocPrint(a, "{s}/{s}.md", .{ cfg.content_dir, slug });
    root.access(io, rel, .{ .read = true }) catch {
        const title = std.mem.trim(u8, name, " \t");
        const title_out = if (title.len > 0) title else slug;
        const content = try std.fmt.allocPrint(a,
            \\---
            \\title: {s}
            \\description: 
            \\draft: false
            \\---
            \\
            \\# {s}
            \\
            \\Write here.
            \\
        , .{ title_out, title_out });
        try root.writeFile(io, .{ .sub_path = rel, .data = content });
        return rel;
    };
    if (!force) return error.PageExists;
    const title = std.mem.trim(u8, name, " \t");
    const title_out = if (title.len > 0) title else slug;
    const content = try std.fmt.allocPrint(a,
        \\---
        \\title: {s}
        \\description: 
        \\draft: false
        \\---
        \\
        \\# {s}
        \\
        \\Write here.
        \\
    , .{ title_out, title_out });
    try root.writeFile(io, .{ .sub_path = rel, .data = content });
    return rel;
}

fn dirEmpty(io: Io, dir: Io.Dir) !bool {
    var it = dir.iterate();
    return (try it.next(io)) == null;
}

fn fileExists(io: Io, dir: Io.Dir, path: []const u8) bool {
    dir.access(io, path, .{ .read = true }) catch return false;
    return true;
}

pub fn initSite(io: Io, allocator: std.mem.Allocator, args: struct { path: []const u8, force: bool }) !void {
    _ = allocator;
    const cwd = Io.Dir.cwd();
    var exists = false;
    var root: Io.Dir = undefined;
    if (cwd.openDir(io, args.path, .{ .iterate = true })) |d| {
        exists = true;
        root = d;
    } else |_| {
        try cwd.createDirPath(io, args.path);
        root = try openRoot(io, args.path);
    }
    defer if (!std.mem.eql(u8, args.path, ".")) root.close(io);
    if (exists and !args.force) {
        if (!try dirEmpty(io, root)) return error.TargetNotEmpty;
    }
    try root.createDirPath(io, "content");
    try root.createDirPath(io, "static");
    try root.createDirPath(io, "templates");

    const cfg_content =
        \\{
        \\  "title": "My Ducktown Site",
        \\  "description": "A small site built with Ducktown.",
        \\  "base_url": "",
        \\  "content_dir": "content",
        \\  "output_dir": "public",
        \\  "static_dir": "static",
        \\  "template": "templates/default.html",
        \\  "clean": true,
        \\  "pretty_urls": false,
        \\  "highlight": true
        \\}
        \\
    ;
    if (args.force or !fileExists(io, root, "ducktown.json")) {
        try root.writeFile(io, .{ .sub_path = "ducktown.json", .data = cfg_content });
    }

    const index_content =
        \\---
        \\title: Home
        \\description: Welcome to my Ducktown site.
        \\---
        \\
        \\# Hello from Ducktown
        \\
        \\This site is built with **Ducktown**, a tiny static site generator.
        \\
        \\- Edit `content/index.md`
        \\- Run `ducktown build`
        \\- Run `ducktown serve` for local preview
        \\
    ;
    const about_content =
        \\---
        \\title: About
        \\description: About this site.
        \\---
        \\
        \\# About
        \\
        \\Write something here.
        \\
    ;
    if (args.force or !fileExists(io, root, "content/index.md")) {
        try root.writeFile(io, .{ .sub_path = "content/index.md", .data = index_content });
    }
    if (args.force or !fileExists(io, root, "content/about.md")) {
        try root.writeFile(io, .{ .sub_path = "content/about.md", .data = about_content });
    }
    if (args.force or !fileExists(io, root, "templates/default.html")) {
        try root.writeFile(io, .{ .sub_path = "templates/default.html", .data = embedded_template });
    }
    if (args.force or !fileExists(io, root, ".gitignore")) {
        try root.writeFile(io, .{ .sub_path = ".gitignore", .data = "public/\n.DS_Store\n" });
    }
}

fn hashFileStat(io: Io, dir: Io.Dir, path: []const u8, hasher: *std.hash.Wyhash) void {
    const stat = dir.statFile(io, path, .{}) catch return;
    hasher.update(path);
    hasher.update(std.mem.asBytes(&stat.size));
    hasher.update(std.mem.asBytes(&stat.mtime.nanoseconds));
}

fn hashDir(io: Io, a: std.mem.Allocator, root: Io.Dir, rel_dir: []const u8, hasher: *std.hash.Wyhash) void {
    if (rel_dir.len == 0) return;
    var dir = root.openDir(io, rel_dir, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var walker = dir.walk(a) catch return;
    defer walker.deinit();
    while (walker.next(io) catch null) |entry| {
        if (entry.kind != .file) continue;
        const full = join(a, rel_dir, entry.path) catch continue;
        hashFileStat(io, root, full, hasher);
    }
}

pub fn fingerprint(io: Io, allocator: std.mem.Allocator, root_path: []const u8, explicit_config: ?[]const u8) !u64 {
    const a = allocator;
    var root = try openRoot(io, root_path);
    defer if (!std.mem.eql(u8, root_path, ".") and root_path.len != 0) root.close(io);
    const cfg = config.load(a, io, root, explicit_config) catch return 0;
    var hasher = std.hash.Wyhash.init(0);
    if (cfg.config_path) |cp| hashFileStat(io, root, cp, &hasher);
    if (cfg.template) |tp| hashFileStat(io, root, tp, &hasher);
    hashFileStat(io, root, "templates/default.html", &hasher);
    if (cfg.legacy) {
        for (cfg.legacy_files) |f| hashFileStat(io, root, f.path, &hasher);
    } else {
        hashDir(io, a, root, cfg.content_dir, &hasher);
    }
    if (cfg.static_dir) |sd| hashDir(io, a, root, sd, &hasher);
    for (cfg.js.entries) |entry| hashFileStat(io, root, entry, &hasher);
    return hasher.final();
}

test "slug and href helpers" {
    const a = std.testing.allocator;
    defer {
        // helper allocations are small; tests use arena elsewhere
    }
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const al = arena.allocator();
    try std.testing.expectEqualStrings("hello-world", try slugifyName(al, "Hello, World!"));
    try std.testing.expectEqualStrings("index.html", try prettyUrlPath(al, "Index", false));
    try std.testing.expectEqualStrings("about.html", try prettyUrlPath(al, "about", false));
    try std.testing.expectEqualStrings("about/index.html", try prettyUrlPath(al, "about", true));
    try std.testing.expectEqualStrings("/about/", try pageHref(al, "about", true, ""));
    try std.testing.expectEqualStrings("https://x.test/about.html", try pageHref(al, "about", false, "https://x.test/"));
}
