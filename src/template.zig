const std = @import("std");

pub const PageView = struct {
    name: []const u8,
    title: []const u8,
    href: []const u8,
};

pub const Options = struct {
    title: []const u8,
    description: []const u8,
    brand: []const u8,
    nav_html: []const u8,
    content_html: []const u8,
    stylesheet_href: ?[]const u8 = null,
    script_src: ?[]const u8 = null,
};

fn trim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn indexOfIgnoreCase(haystack: []const u8, start: usize, needle: []const u8) ?usize {
    if (needle.len == 0 or start >= haystack.len or needle.len > haystack.len - start) return null;
    var i = start;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return i;
    }
    return null;
}

fn tagNameEnd(tag: []const u8) usize {
    var i: usize = 1;
    if (i < tag.len and tag[i] == '/') i += 1;
    while (i < tag.len and (std.ascii.isAlphanumeric(tag[i]) or tag[i] == '-' or tag[i] == ':' or tag[i] == '_')) : (i += 1) {}
    return i;
}

fn tagName(tag: []const u8, buf: []u8) []const u8 {
    const end = tagNameEnd(tag);
    var start: usize = 1;
    if (start < end and tag[start] == '/') start += 1;
    const raw = tag[start..end];
    const n = @min(raw.len, buf.len);
    for (raw[0..n], 0..) |c, i| buf[i] = std.ascii.toLower(c);
    return buf[0..n];
}

fn findTagEnd(html: []const u8, start: usize) ?usize {
    if (start >= html.len or html[start] != '<') return null;
    var i = start + 1;
    var quote: u8 = 0;
    while (i < html.len) : (i += 1) {
        const c = html[i];
        if (quote != 0) {
            if (c == quote) quote = 0;
            continue;
        }
        if (c == '"' or c == '\'') {
            quote = c;
        } else if (c == '>') {
            return i;
        }
    }
    return null;
}

const Attr = struct {
    value: []const u8,
    value_start: usize,
    value_end: usize,
    quote: u8,
};

fn findAttr(tag: []const u8, wanted: []const u8) ?Attr {
    var i = tagNameEnd(tag);
    if (i < tag.len and tag[i] == '>') return null;
    while (i < tag.len) {
        while (i < tag.len and (tag[i] == ' ' or tag[i] == '\t' or tag[i] == '\r' or tag[i] == '\n')) : (i += 1) {}
        if (i >= tag.len or tag[i] == '>') break;
        if (tag[i] == '/') {
            i += 1;
            continue;
        }
        const name_start = i;
        while (i < tag.len and tag[i] != '=' and tag[i] != '>' and tag[i] != '/' and tag[i] != ' ' and tag[i] != '\t' and tag[i] != '\r' and tag[i] != '\n') : (i += 1) {}
        const name_end = i;
        while (i < tag.len and (tag[i] == ' ' or tag[i] == '\t' or tag[i] == '\r' or tag[i] == '\n')) : (i += 1) {}
        var value: []const u8 = "";
        var value_start: usize = i;
        var value_end: usize = i;
        var quote: u8 = 0;
        if (i < tag.len and tag[i] == '=') {
            i += 1;
            while (i < tag.len and (tag[i] == ' ' or tag[i] == '\t' or tag[i] == '\r' or tag[i] == '\n')) : (i += 1) {}
            if (i < tag.len and (tag[i] == '"' or tag[i] == '\'')) {
                quote = tag[i];
                i += 1;
                value_start = i;
                while (i < tag.len and tag[i] != quote) : (i += 1) {}
                value_end = i;
                value = tag[value_start..value_end];
                if (i < tag.len) i += 1;
            } else {
                value_start = i;
                while (i < tag.len and tag[i] != '>' and tag[i] != ' ' and tag[i] != '\t' and tag[i] != '\r' and tag[i] != '\n') : (i += 1) {}
                value_end = i;
                value = tag[value_start..value_end];
            }
        }
        if (std.ascii.eqlIgnoreCase(tag[name_start..name_end], wanted)) {
            return .{ .value = value, .value_start = value_start, .value_end = value_end, .quote = quote };
        }
        if (name_end == name_start) i += 1;
    }
    return null;
}

fn appendEscaped(out: *std.ArrayList(u8), a: std.mem.Allocator, text: []const u8) !void {
    for (text) |c| {
        switch (c) {
            '&' => try out.appendSlice(a, "&amp;"),
            '<' => try out.appendSlice(a, "&lt;"),
            '>' => try out.appendSlice(a, "&gt;"),
            '"' => try out.appendSlice(a, "&quot;"),
            else => try out.append(a, c),
        }
    }
}

fn escapeAttrAlloc(a: std.mem.Allocator, text: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    for (text) |c| {
        switch (c) {
            '&' => try out.appendSlice(a, "&amp;"),
            '<' => try out.appendSlice(a, "&lt;"),
            '>' => try out.appendSlice(a, "&gt;"),
            '"' => try out.appendSlice(a, "&quot;"),
            else => try out.append(a, c),
        }
    }
    return out.toOwnedSlice(a);
}

fn isVoidTag(name: []const u8) bool {
    const voids = [_][]const u8{ "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr" };
    for (voids) |v| if (std.ascii.eqlIgnoreCase(name, v)) return true;
    return false;
}

fn replaceElementInner(a: std.mem.Allocator, html: []const u8, attr_name: []const u8, replacement: []const u8) ![]u8 {
    var pos: usize = 0;
    while (pos < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, pos, '<') orelse break;
        if (std.mem.startsWith(u8, html[lt..], "<!--")) {
            const end = std.mem.indexOfPos(u8, html, lt + 4, "-->") orelse break;
            pos = end + 3;
            continue;
        }
        if (lt + 1 >= html.len or html[lt + 1] == '!' or html[lt + 1] == '?' or html[lt + 1] == '/') {
            pos = lt + 1;
            continue;
        }
        const gt = findTagEnd(html, lt) orelse break;
        const tag = html[lt .. gt + 1];
        if (findAttr(tag, attr_name) != null) {
            var name_buf: [32]u8 = undefined;
            const name = tagName(tag, &name_buf);
            const self_closing = gt > lt and html[gt - 1] == '/';
            if (self_closing or isVoidTag(name)) {
                pos = gt + 1;
                continue;
            }
            // Find matching close tag, accounting for nesting of the same tag.
            var depth: usize = 1;
            var scan = gt + 1;
            var inner_end: ?usize = null;
            while (scan < html.len) {
                const nlt = std.mem.indexOfScalarPos(u8, html, scan, '<') orelse break;
                if (std.mem.startsWith(u8, html[nlt..], "<!--")) {
                    const end = std.mem.indexOfPos(u8, html, nlt + 4, "-->") orelse break;
                    scan = end + 3;
                    continue;
                }
                const ngt = findTagEnd(html, nlt) orelse break;
                const ntag = html[nlt .. ngt + 1];
                var nb: [32]u8 = undefined;
                const nname = tagName(ntag, &nb);
                if (std.ascii.eqlIgnoreCase(nname, name)) {
                    if (ntag.len >= 2 and ntag[1] == '/') {
                        depth -= 1;
                        if (depth == 0) {
                            inner_end = nlt;
                            break;
                        }
                    } else if (!isVoidTag(nname) and !(ngt > nlt and html[ngt - 1] == '/')) {
                        depth += 1;
                    }
                }
                scan = ngt + 1;
            }
            const end_idx = inner_end orelse {
                pos = gt + 1;
                continue;
            };
            var out: std.ArrayList(u8) = .empty;
            try out.appendSlice(a, html[0 .. gt + 1]);
            try out.appendSlice(a, replacement);
            try out.appendSlice(a, html[end_idx..]);
            return out.toOwnedSlice(a);
        }
        pos = gt + 1;
    }
    return a.dupe(u8, html);
}

fn replaceTitle(a: std.mem.Allocator, html: []const u8, title: []const u8) ![]u8 {
    const escaped = try escapeAttrAlloc(a, title);
    const open = indexOfIgnoreCase(html, 0, "<title") orelse return insertBeforeClosingHead(a, html, try std.fmt.allocPrint(a, "<title>{s}</title>", .{escaped}));
    const gt = findTagEnd(html, open) orelse return a.dupe(u8, html);
    const close = indexOfIgnoreCase(html, gt + 1, "</title>") orelse return a.dupe(u8, html);
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, html[0 .. gt + 1]);
    try out.appendSlice(a, escaped);
    try out.appendSlice(a, html[close..]);
    return out.toOwnedSlice(a);
}

fn insertBeforeClosingHead(a: std.mem.Allocator, html: []const u8, snippet: []const u8) ![]u8 {
    if (indexOfIgnoreCase(html, 0, "</head>")) |idx| {
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(a, html[0..idx]);
        try out.appendSlice(a, snippet);
        try out.appendSlice(a, html[idx..]);
        return out.toOwnedSlice(a);
    }
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, snippet);
    try out.appendSlice(a, html);
    return out.toOwnedSlice(a);
}

fn replaceMetaDescription(a: std.mem.Allocator, html: []const u8, desc: []const u8) ![]u8 {
    const escaped = try escapeAttrAlloc(a, desc);
    var pos: usize = 0;
    while (pos < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, pos, '<') orelse break;
        if (lt + 1 >= html.len or html[lt + 1] == '!' or html[lt + 1] == '?' or html[lt + 1] == '/') {
            pos = lt + 1;
            continue;
        }
        const gt = findTagEnd(html, lt) orelse break;
        const tag = html[lt .. gt + 1];
        var name_buf: [24]u8 = undefined;
        if (std.ascii.eqlIgnoreCase(tagName(tag, &name_buf), "meta")) {
            if (findAttr(tag, "name")) |name_attr| {
                if (std.ascii.eqlIgnoreCase(name_attr.value, "description")) {
                    var new_tag: std.ArrayList(u8) = .empty;
                    if (findAttr(tag, "content")) |cattr| {
                        try new_tag.appendSlice(a, tag[0..cattr.value_start]);
                        try new_tag.appendSlice(a, escaped);
                        try new_tag.appendSlice(a, tag[cattr.value_end..]);
                    } else {
                        const insert_at = if (tag.len > 2 and tag[tag.len - 2] == '/') tag.len - 2 else tag.len - 1;
                        try new_tag.appendSlice(a, tag[0..insert_at]);
                        try new_tag.appendSlice(a, " content=\"");
                        try new_tag.appendSlice(a, escaped);
                        try new_tag.append(a, '"');
                        try new_tag.appendSlice(a, tag[insert_at..]);
                    }
                    var out: std.ArrayList(u8) = .empty;
                    try out.appendSlice(a, html[0..lt]);
                    try out.appendSlice(a, new_tag.items);
                    try out.appendSlice(a, html[gt + 1 ..]);
                    return out.toOwnedSlice(a);
                }
            }
        }
        pos = gt + 1;
    }
    const snippet = try std.fmt.allocPrint(a, "<meta name=\"description\" content=\"{s}\">", .{escaped});
    return insertBeforeClosingHead(a, html, snippet);
}

fn replaceLinkHref(a: std.mem.Allocator, html: []const u8, href: []const u8) ![]u8 {
    const escaped = try escapeAttrAlloc(a, href);
    var pos: usize = 0;
    while (pos < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, pos, '<') orelse break;
        if (lt + 1 >= html.len or html[lt + 1] == '!' or html[lt + 1] == '?' or html[lt + 1] == '/') {
            pos = lt + 1;
            continue;
        }
        const gt = findTagEnd(html, lt) orelse break;
        const tag = html[lt .. gt + 1];
        var nb: [24]u8 = undefined;
        if (std.ascii.eqlIgnoreCase(tagName(tag, &nb), "link")) {
            if (findAttr(tag, "rel")) |rel| {
                if (indexOfIgnoreCase(rel.value, 0, "stylesheet") != null) {
                    if (findAttr(tag, "href")) |h| {
                        var new_tag: std.ArrayList(u8) = .empty;
                        try new_tag.appendSlice(a, tag[0..h.value_start]);
                        try new_tag.appendSlice(a, escaped);
                        try new_tag.appendSlice(a, tag[h.value_end..]);
                        var out: std.ArrayList(u8) = .empty;
                        try out.appendSlice(a, html[0..lt]);
                        try out.appendSlice(a, new_tag.items);
                        try out.appendSlice(a, html[gt + 1 ..]);
                        return out.toOwnedSlice(a);
                    }
                }
            }
        }
        pos = gt + 1;
    }
    // Insert a link if none exists.
    if (indexOfIgnoreCase(html, 0, "</head>")) |idx| {
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(a, html[0..idx]);
        try out.appendSlice(a, "<link rel=\"stylesheet\" href=\"");
        try out.appendSlice(a, escaped);
        try out.appendSlice(a, "\">");
        try out.appendSlice(a, html[idx..]);
        return out.toOwnedSlice(a);
    }
    return a.dupe(u8, html);
}

fn replaceScriptSrc(a: std.mem.Allocator, html: []const u8, src: []const u8) ![]u8 {
    const escaped = try escapeAttrAlloc(a, src);
    var pos: usize = 0;
    while (pos < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, pos, '<') orelse break;
        if (lt + 1 >= html.len or html[lt + 1] == '!' or html[lt + 1] == '?' or html[lt + 1] == '/') {
            pos = lt + 1;
            continue;
        }
        const gt = findTagEnd(html, lt) orelse break;
        const tag = html[lt .. gt + 1];
        var nb: [24]u8 = undefined;
        if (std.ascii.eqlIgnoreCase(tagName(tag, &nb), "script")) {
            if (findAttr(tag, "src")) |sattr| {
                var new_tag: std.ArrayList(u8) = .empty;
                try new_tag.appendSlice(a, tag[0..sattr.value_start]);
                try new_tag.appendSlice(a, escaped);
                try new_tag.appendSlice(a, tag[sattr.value_end..]);
                var out: std.ArrayList(u8) = .empty;
                try out.appendSlice(a, html[0..lt]);
                try out.appendSlice(a, new_tag.items);
                try out.appendSlice(a, html[gt + 1 ..]);
                return out.toOwnedSlice(a);
            }
        }
        pos = gt + 1;
    }
    if (indexOfIgnoreCase(html, 0, "</body>")) |idx| {
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(a, html[0..idx]);
        try out.appendSlice(a, "<script src=\"");
        try out.appendSlice(a, escaped);
        try out.appendSlice(a, "\"></script>");
        try out.appendSlice(a, html[idx..]);
        return out.toOwnedSlice(a);
    }
    return a.dupe(u8, html);
}

pub fn buildNav(a: std.mem.Allocator, pages: []const PageView, current_name: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    for (pages) |p| {
        try out.appendSlice(a, "<a href=\"");
        try out.appendSlice(a, try escapeAttrAlloc(a, p.href));
        try out.append(a, '"');
        if (std.mem.eql(u8, p.name, current_name)) try out.appendSlice(a, " aria-current=\"page\"");
        try out.append(a, '>');
        try appendEscaped(&out, a, p.title);
        try out.appendSlice(a, "</a>");
    }
    return out.toOwnedSlice(a);
}

pub fn apply(a: std.mem.Allocator, template: []const u8, opts: Options) ![]u8 {
    var work = try a.dupe(u8, template);
    work = try replaceTitle(a, work, opts.title);
    work = try replaceMetaDescription(a, work, opts.description);
    if (opts.stylesheet_href) |href| work = try replaceLinkHref(a, work, href);
    if (opts.script_src) |src| work = try replaceScriptSrc(a, work, src);
    work = try replaceElementInner(a, work, "data-ducktown-nav", opts.nav_html);
    work = try replaceElementInner(a, work, "data-ducktown-content", opts.content_html);
    const escaped_brand = try escapeAttrAlloc(a, opts.brand);
    work = try replaceElementInner(a, work, "data-ducktown-brand", escaped_brand);
    return work;
}

test "template fills title meta hooks and nav" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const tpl =
        \\<!doctype html><html><head><title>Old</title><meta name="description" content="old"></head><body>
        \\<a data-ducktown-brand>Old</a><nav data-ducktown-nav></nav><main data-ducktown-content><p>old</p></main>
        \\</body></html>
    ;
    const pages = [_]PageView{
        .{ .name = "index", .title = "Home", .href = "/" },
        .{ .name = "about", .title = "About", .href = "/about.html" },
    };
    const nav = try buildNav(a, &pages, "about");
    const html = try apply(a, tpl, .{
        .title = "About <Us>",
        .description = "A \"site\"",
        .brand = "Ducktown & Co",
        .nav_html = nav,
        .content_html = "<h1>About</h1>",
    });
    try std.testing.expect(std.mem.indexOf(u8, html, "<title>About &lt;Us&gt;</title>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "content=\"A &quot;site&quot;\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, ">Ducktown &amp; Co</a>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<main data-ducktown-content=\"\"><h1>About</h1></main>") != null or std.mem.indexOf(u8, html, "<main data-ducktown-content><h1>About</h1></main>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "aria-current=\"page\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<p>old</p>") == null);
}

test "template handles nested same tags around content hook" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const tpl = "<html><body><main data-ducktown-content><div><main>inner</main></div></main><p>after</p></body></html>";
    const html = try apply(a, tpl, .{
        .title = "T",
        .description = "D",
        .brand = "B",
        .nav_html = "",
        .content_html = "<p>new</p>",
    });
    try std.testing.expect(std.mem.indexOf(u8, html, "<main data-ducktown-content><p>new</p></main><p>after</p>") != null);
}
