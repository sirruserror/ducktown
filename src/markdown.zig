const std = @import("std");
const Io = std.Io;
const frontmatter = @import("frontmatter.zig");
const highlight = @import("highlight.zig");

pub const Heading = struct {
    level: u8,
    id: []const u8,
    text: []const u8,
};

pub const Context = struct {
    io: Io,
    allocator: std.mem.Allocator,
    root: Io.Dir,
    site_title: []const u8 = "",
    site_description: []const u8 = "",
    site_base_url: []const u8 = "",
    site_language: []const u8 = "en",
    page_title: []const u8 = "",
    page_description: []const u8 = "",
    page_date: []const u8 = "",
    page_tags: []const u8 = "",
    highlight_enabled: bool = true,
    meta: ?*const frontmatter.Meta = null,
};

pub const RenderResult = struct {
    html: []const u8,
    headings: []Heading,
};

const State = struct {
    a: std.mem.Allocator,
    ctx: *const Context,
    out: *std.ArrayList(u8),
    headings: *std.ArrayList(Heading),
    ids: *std.StringHashMap(usize),
};

fn trim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r");
}

fn indexOfFrom(haystack: []const u8, start: usize, needle: []const u8) ?usize {
    if (start >= haystack.len or needle.len == 0 or needle.len > haystack.len - start) return null;
    if (std.mem.indexOfPos(u8, haystack, start, needle)) |idx| return idx;
    return null;
}

fn startsWithIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len > haystack.len) return false;
    return std.ascii.eqlIgnoreCase(haystack[0..needle.len], needle);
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

fn appendEscapedAttr(out: *std.ArrayList(u8), a: std.mem.Allocator, text: []const u8) !void {
    for (text) |c| {
        switch (c) {
            '&' => try out.appendSlice(a, "&amp;"),
            '<' => try out.appendSlice(a, "&lt;"),
            '>' => try out.appendSlice(a, "&gt;"),
            '"' => try out.appendSlice(a, "&quot;"),
            '\'' => try out.appendSlice(a, "&#39;"),
            else => try out.append(a, c),
        }
    }
}

fn splitLines(a: std.mem.Allocator, text: []const u8) !std.ArrayList([]const u8) {
    var lines: std.ArrayList([]const u8) = .empty;
    var pos: usize = 0;
    while (pos <= text.len) {
        if (pos == text.len) {
            if (text.len == 0) break;
            if (text[text.len - 1] == '\n') break;
            try lines.append(a, "");
            break;
        }
        const nl = std.mem.indexOfScalarPos(u8, text, pos, '\n') orelse text.len;
        var line = text[pos..nl];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        try lines.append(a, line);
        if (nl == text.len) break;
        pos = nl + 1;
    }
    return lines;
}

fn isBlank(line: []const u8) bool {
    return trim(line).len == 0;
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r';
}

fn stripTagsPlain(a: std.mem.Allocator, html: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < html.len) {
        if (html[i] == '<') {
            const end = std.mem.indexOfScalarPos(u8, html, i, '>') orelse html.len;
            i = if (end < html.len) end + 1 else html.len;
            continue;
        }
        if (html[i] == '&') {
            if (std.mem.startsWith(u8, html[i..], "&amp;")) {
                try out.append(a, '&');
                i += 5;
                continue;
            }
            if (std.mem.startsWith(u8, html[i..], "&lt;")) {
                try out.append(a, '<');
                i += 4;
                continue;
            }
            if (std.mem.startsWith(u8, html[i..], "&gt;")) {
                try out.append(a, '>');
                i += 4;
                continue;
            }
            if (std.mem.startsWith(u8, html[i..], "&quot;")) {
                try out.append(a, '"');
                i += 6;
                continue;
            }
            if (std.mem.startsWith(u8, html[i..], "&#39;")) {
                try out.append(a, '\'');
                i += 5;
                continue;
            }
        }
        try out.append(a, html[i]);
        i += 1;
    }
    return out.toOwnedSlice(a);
}

fn slugify(a: std.mem.Allocator, text: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var last_dash = false;
    for (text) |c| {
        if (std.ascii.isAlphanumeric(c)) {
            try out.append(a, std.ascii.toLower(c));
            last_dash = false;
        } else if (!last_dash and out.items.len > 0) {
            try out.append(a, '-');
            last_dash = true;
        }
    }
    while (out.items.len > 0 and out.items[out.items.len - 1] == '-') _ = out.pop();
    if (out.items.len == 0) return a.dupe(u8, "section");
    return out.toOwnedSlice(a);
}

fn lookupVar(st: *State, key_in: []const u8) ?[]const u8 {
    const key = trim(key_in);
    if (std.mem.startsWith(u8, key, "site.")) {
        const k = key["site.".len..];
        if (std.mem.eql(u8, k, "title")) return st.ctx.site_title;
        if (std.mem.eql(u8, k, "description")) return st.ctx.site_description;
        if (std.mem.eql(u8, k, "base_url")) return st.ctx.site_base_url;
        if (std.mem.eql(u8, k, "language")) return st.ctx.site_language;
        return null;
    }
    if (std.mem.startsWith(u8, key, "page.")) {
        const k = key["page.".len..];
        if (std.mem.eql(u8, k, "title")) return st.ctx.page_title;
        if (std.mem.eql(u8, k, "description")) return st.ctx.page_description;
        if (std.mem.eql(u8, k, "date")) return st.ctx.page_date;
        if (std.mem.eql(u8, k, "tags")) return st.ctx.page_tags;
    }
    if (st.ctx.meta) |meta| {
        if (meta.get(key)) |v| return v;
    }
    if (std.mem.eql(u8, key, "title")) return st.ctx.page_title;
    if (std.mem.eql(u8, key, "description")) return st.ctx.page_description;
    if (std.mem.eql(u8, key, "date")) return st.ctx.page_date;
    if (std.mem.eql(u8, key, "tags")) return st.ctx.page_tags;
    return null;
}

fn renderInline(st: *State, out: *std.ArrayList(u8), text: []const u8, depth: usize) !void {
    if (depth > 12) {
        try appendEscaped(out, st.a, text);
        return;
    }
    var i: usize = 0;
    while (i < text.len) {
        const c = text[i];
        // Backslash escapes
        if (c == '\\' and i + 1 < text.len and std.mem.indexOfScalar(u8, "\\`*_{}[]()#+-.!~|<>", text[i + 1]) != null) {
            try appendEscaped(out, st.a, text[i + 1 .. i + 2]);
            i += 2;
            continue;
        }
        // Inline code
        if (c == '`') {
            var ticks: usize = 1;
            while (i + ticks < text.len and text[i + ticks] == '`') : (ticks += 1) {}
            const marker = text[i .. i + ticks];
            if (indexOfFrom(text, i + ticks, marker)) |end| {
                var code = text[i + ticks .. end];
                if (code.len >= 2 and code[0] == ' ' and code[code.len - 1] == ' ') code = code[1 .. code.len - 1];
                try out.appendSlice(st.a, "<code>");
                try appendEscaped(out, st.a, code);
                try out.appendSlice(st.a, "</code>");
                i = end + ticks;
                continue;
            }
        }
        // Image
        if (c == '!' and i + 1 < text.len and text[i + 1] == '[') {
            const close_bracket = indexOfFrom(text, i + 2, "](");
            if (close_bracket) |cb| {
                if (indexOfFrom(text, cb + 2, ")") ) |cp| {
                    const alt = text[i + 2 .. cb];
                    const url = trim(text[cb + 2 .. cp]);
                    try out.appendSlice(st.a, "<img src=\"");
                    try appendEscapedAttr(out, st.a, url);
                    try out.appendSlice(st.a, "\" alt=\"");
                    try appendEscapedAttr(out, st.a, alt);
                    try out.appendSlice(st.a, "\" loading=\"lazy\" />");
                    i = cp + 1;
                    continue;
                }
            }
        }
        // Link
        if (c == '[') {
            if (indexOfFrom(text, i + 1, "](")) |cb| {
                if (indexOfFrom(text, cb + 2, ")")) |cp| {
                    const label = text[i + 1 .. cb];
                    const url = trim(text[cb + 2 .. cp]);
                    try out.appendSlice(st.a, "<a href=\"");
                    try appendEscapedAttr(out, st.a, url);
                    try out.appendSlice(st.a, "\">");
                    try renderInline(st, out, label, depth + 1);
                    try out.appendSlice(st.a, "</a>");
                    i = cp + 1;
                    continue;
                }
            }
        }
        // Strong / emphasis / strike / mark
        const pair_markers = [_]struct { m: []const u8, open: []const u8, close: []const u8 }{
            .{ .m = "**", .open = "<strong>", .close = "</strong>" },
            .{ .m = "__", .open = "<strong>", .close = "</strong>" },
            .{ .m = "~~", .open = "<del>", .close = "</del>" },
            .{ .m = "==", .open = "<mark>", .close = "</mark>" },
        };
        var handled_marker = false;
        for (pair_markers) |pm| {
            if (std.mem.startsWith(u8, text[i..], pm.m)) {
                if (indexOfFrom(text, i + pm.m.len, pm.m)) |end| {
                    if (end > i + pm.m.len) {
                        try out.appendSlice(st.a, pm.open);
                        try renderInline(st, out, text[i + pm.m.len .. end], depth + 1);
                        try out.appendSlice(st.a, pm.close);
                        i = end + pm.m.len;
                        handled_marker = true;
                        break;
                    }
                }
            }
        }
        if (handled_marker) continue;
        if (c == '*' or c == '_') {
            if (indexOfFrom(text, i + 1, text[i .. i + 1])) |end| {
                if (end > i + 1 and !(c == '_' and i > 0 and std.ascii.isAlphanumeric(text[i - 1]))) {
                    try out.appendSlice(st.a, "<em>");
                    try renderInline(st, out, text[i + 1 .. end], depth + 1);
                    try out.appendSlice(st.a, "</em>");
                    i = end + 1;
                    continue;
                }
            }
        }
        // Variables: {{ key }}
        if (c == '{' and i + 1 < text.len and text[i + 1] == '{') {
            if (indexOfFrom(text, i + 2, "}}")) |end| {
                const key = text[i + 2 .. end];
                if (lookupVar(st, key)) |value| {
                    try appendEscaped(out, st.a, value);
                } else {
                    try appendEscaped(out, st.a, text[i .. end + 2]);
                }
                i = end + 2;
                continue;
            }
        }
        // Raw inline HTML / autolinks
        if (c == '<') {
            if (std.mem.startsWith(u8, text[i..], "<http://") or std.mem.startsWith(u8, text[i..], "<https://") or std.mem.startsWith(u8, text[i..], "<mailto:")) {
                if (indexOfFrom(text, i + 1, ">")) |end| {
                    const url = text[i + 1 .. end];
                    try out.appendSlice(st.a, "<a href=\"");
                    try appendEscapedAttr(out, st.a, url);
                    try out.appendSlice(st.a, "\">");
                    try appendEscaped(out, st.a, url);
                    try out.appendSlice(st.a, "</a>");
                    i = end + 1;
                    continue;
                }
            }
            if (i + 1 < text.len and (std.ascii.isAlphabetic(text[i + 1]) or text[i + 1] == '/' or text[i + 1] == '!')) {
                if (indexOfFrom(text, i + 1, ">")) |end| {
                    try out.appendSlice(st.a, text[i .. end + 1]);
                    i = end + 1;
                    continue;
                }
            }
        }
        // entity passthrough
        if (c == '&') {
            var j = i + 1;
            while (j < text.len and j - i < 12 and (std.ascii.isAlphanumeric(text[j]) or text[j] == '#')) : (j += 1) {}
            if (j < text.len and text[j] == ';' and j > i + 1) {
                try out.appendSlice(st.a, text[i .. j + 1]);
                i = j + 1;
                continue;
            }
        }
        try appendEscaped(out, st.a, text[i .. i + 1]);
        i += 1;
    }
}

fn renderCodeBlock(st: *State, code_in: []const u8, lang_in: []const u8, title: ?[]const u8) !void {
    var code = code_in;
    while (code.len > 0 and (code[code.len - 1] == '\n' or code[code.len - 1] == '\r')) code = code[0 .. code.len - 1];
    const lang = trim(lang_in);
    var safe_lang: []const u8 = lang;
    if (lang.len > 0) {
        const lower = try st.a.alloc(u8, lang.len);
        for (lang, 0..) |ch, idx| lower[idx] = std.ascii.toLower(ch);
        safe_lang = lower;
    }
    if (title) |t| {
        if (t.len > 0) {
            try st.out.appendSlice(st.a, "<figure class=\"code-block\"><figcaption>");
            try appendEscaped(st.out, st.a, t);
            try st.out.appendSlice(st.a, "</figcaption>");
        }
    }
    try st.out.appendSlice(st.a, "<pre><code");
    if (safe_lang.len > 0) {
        try st.out.appendSlice(st.a, " class=\"language-");
        try appendEscapedAttr(st.out, st.a, safe_lang);
        try st.out.append(st.a, '"');
    }
    try st.out.append(st.a, '>');
    if (st.ctx.highlight_enabled and safe_lang.len > 0 and highlight.isSupported(safe_lang)) {
        const hi = try highlight.highlight(st.a, code, safe_lang);
        try st.out.appendSlice(st.a, hi);
    } else {
        try appendEscaped(st.out, st.a, code);
    }
    try st.out.appendSlice(st.a, "</code></pre>\n");
    if (title) |t| {
        if (t.len > 0) try st.out.appendSlice(st.a, "</figure>\n");
    }
}

fn findAttrValue(text: []const u8, key: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < text.len) {
        while (i < text.len and isSpace(text[i])) : (i += 1) {}
        if (i >= text.len) break;
        const kstart = i;
        while (i < text.len and (std.ascii.isAlphanumeric(text[i]) or text[i] == '_' or text[i] == '-')) : (i += 1) {}
        const key_end = i;
        while (i < text.len and isSpace(text[i])) : (i += 1) {}
        if (i < text.len and text[i] == '=') {
            i += 1;
            while (i < text.len and isSpace(text[i])) : (i += 1) {}
            if (i < text.len and (text[i] == '"' or text[i] == '\'')) {
                const q = text[i];
                i += 1;
                const vstart = i;
                while (i < text.len and text[i] != q) : (i += 1) {}
                const value = text[vstart..i];
                if (i < text.len) i += 1;
                if (std.mem.eql(u8, text[kstart..key_end], key)) return value;
                continue;
            }
            const vstart = i;
            while (i < text.len and !isSpace(text[i])) : (i += 1) {}
            if (std.mem.eql(u8, text[kstart..key_end], key)) return text[vstart..i];
            continue;
        }
        // bare word; skip to next space
        while (i < text.len and !isSpace(text[i])) : (i += 1) {}
    }
    return null;
}

const DirectiveArgs = struct {
    title: ?[]const u8 = null,
    file: ?[]const u8 = null,
    lang: ?[]const u8 = null,
    lines: ?[]const u8 = null,
    free: ?[]const u8 = null,
};

fn parseDirectiveArgs(a: std.mem.Allocator, rest: []const u8) !DirectiveArgs {
    var out = DirectiveArgs{};
    var free: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < rest.len) {
        while (i < rest.len and isSpace(rest[i])) : (i += 1) {}
        if (i >= rest.len) break;
        const kstart = i;
        while (i < rest.len and (std.ascii.isAlphanumeric(rest[i]) or rest[i] == '_' or rest[i] == '-')) : (i += 1) {}
        const key_end = i;
        var j = i;
        while (j < rest.len and isSpace(rest[j])) : (j += 1) {}
        if (key_end > kstart and j < rest.len and rest[j] == '=') {
            i = j + 1;
            while (i < rest.len and isSpace(rest[i])) : (i += 1) {}
            var value: []const u8 = "";
            if (i < rest.len and (rest[i] == '"' or rest[i] == '\'')) {
                const q = rest[i];
                i += 1;
                const vstart = i;
                while (i < rest.len and rest[i] != q) : (i += 1) {}
                value = rest[vstart..i];
                if (i < rest.len) i += 1;
            } else {
                const vstart = i;
                while (i < rest.len and !isSpace(rest[i])) : (i += 1) {}
                value = rest[vstart..i];
            }
            const key = rest[kstart..key_end];
            if (std.mem.eql(u8, key, "title")) out.title = value else if (std.mem.eql(u8, key, "file")) out.file = value else if (std.mem.eql(u8, key, "lang")) out.lang = value else if (std.mem.eql(u8, key, "lines")) out.lines = value;
            continue;
        }
        // free word
        i = kstart;
        const wstart = i;
        while (i < rest.len and !isSpace(rest[i])) : (i += 1) {}
        if (free.items.len > 0) try free.append(a, ' ');
        try free.appendSlice(a, rest[wstart..i]);
    }
    if (free.items.len > 0) out.free = try free.toOwnedSlice(a);
    return out;
}

const DirectiveHeader = struct { name: []const u8, rest: []const u8 };

fn directiveHeader(trimmed: []const u8) ?DirectiveHeader {
    if (!std.mem.startsWith(u8, trimmed, ":::")) return null;
    var p: usize = 3;
    while (p < trimmed.len and trimmed[p] == ':') : (p += 1) {}
    while (p < trimmed.len and isSpace(trimmed[p])) : (p += 1) {}
    if (p >= trimmed.len) return null;
    const nstart = p;
    while (p < trimmed.len and (std.ascii.isAlphanumeric(trimmed[p]) or trimmed[p] == '_' or trimmed[p] == '-')) : (p += 1) {}
    if (p == nstart) return null;
    return .{ .name = trimmed[nstart..p], .rest = trim(trimmed[p..]) };
}

fn isDirectiveClose(trimmed: []const u8) bool {
    if (!std.mem.startsWith(u8, trimmed, ":::")) return false;
    var p: usize = 3;
    while (p < trimmed.len and trimmed[p] == ':') : (p += 1) {}
    while (p < trimmed.len and isSpace(trimmed[p])) : (p += 1) {}
    return p >= trimmed.len;
}

fn sliceLineRange(a: std.mem.Allocator, text: []const u8, range: []const u8) ![]const u8 {
    const trimmed = trim(range);
    const dash = std.mem.indexOfScalar(u8, trimmed, '-');
    const start_s = if (dash) |d| trimmed[0..d] else trimmed;
    const end_s = if (dash) |d| trimmed[d + 1 ..] else trimmed;
    const start = std.fmt.parseInt(usize, trim(start_s), 10) catch 1;
    const end = std.fmt.parseInt(usize, trim(end_s), 10) catch std.math.maxInt(usize);
    if (start == 0 or end < start) return error.InvalidLineRange;
    var out: std.ArrayList(u8) = .empty;
    var pos: usize = 0;
    var line_no: usize = 1;
    while (pos <= text.len) {
        if (pos == text.len) {
            if (text.len == 0) break;
            if (text[text.len - 1] == '\n') break;
        }
        const nl = std.mem.indexOfScalarPos(u8, text, pos, '\n') orelse text.len;
        var line = text[pos..nl];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        if (line_no >= start and line_no <= end) {
            try out.appendSlice(a, line);
            try out.append(a, '\n');
        }
        if (line_no >= end or nl == text.len) break;
        pos = nl + 1;
        line_no += 1;
    }
    return out.toOwnedSlice(a);
}

fn renderDirective(st: *State, name_raw: []const u8, rest: []const u8, body_lines: []const []const u8, depth: usize) !void {
    const name = try st.a.alloc(u8, name_raw.len);
    for (name_raw, 0..) |c, i| name[i] = std.ascii.toLower(c);
    const args = try parseDirectiveArgs(st.a, rest);

    if (std.mem.eql(u8, name, "code")) {
        const file = args.file orelse return error.MissingCodeFile;
        const raw = st.ctx.root.readFileAlloc(st.ctx.io, file, st.a, .unlimited) catch return error.CodeFileNotFound;
        const selected = if (args.lines) |range| try sliceLineRange(st.a, raw, range) else raw;
        const lang = args.lang orelse highlight.inferFromPath(file);
        const title = args.title orelse file;
        try renderCodeBlock(st, selected, lang, title);
        return;
    }

    if (std.mem.eql(u8, name, "note") or std.mem.eql(u8, name, "tip") or std.mem.eql(u8, name, "warning") or
        std.mem.eql(u8, name, "danger") or std.mem.eql(u8, name, "caution") or std.mem.eql(u8, name, "info") or
        std.mem.eql(u8, name, "details"))
    {
        const is_details = std.mem.eql(u8, name, "details");
        const default_title: []const u8 = if (is_details) "Details" else switch (name[0]) {
            'n' => "Note",
            't' => "Tip",
            'w' => "Warning",
            'd' => "Danger",
            'c' => "Caution",
            else => "Info",
        };
        const title = args.title orelse args.free orelse default_title;
        if (is_details) {
            try st.out.appendSlice(st.a, "<details class=\"callout callout-details\"><summary>");
            try appendEscaped(st.out, st.a, title);
            try st.out.appendSlice(st.a, "</summary><div class=\"callout-body\">\n");
        } else {
            try st.out.appendSlice(st.a, "<aside class=\"callout callout-");
            try st.out.appendSlice(st.a, name);
            try st.out.appendSlice(st.a, "\" role=\"note\">\n<p class=\"callout-title\">");
            try appendEscaped(st.out, st.a, title);
            try st.out.appendSlice(st.a, "</p>\n<div class=\"callout-body\">\n");
        }
        var body: std.ArrayList(u8) = .empty;
        for (body_lines, 0..) |line, idx| {
            if (idx > 0) try body.append(st.a, '\n');
            try body.appendSlice(st.a, line);
        }
        try renderBlocks(st, body.items, depth + 1);
        if (is_details) {
            try st.out.appendSlice(st.a, "</div></details>\n");
        } else {
            try st.out.appendSlice(st.a, "</div>\n</aside>\n");
        }
        return;
    }
    return error.UnknownDirective;
}

fn isHr(trimmed: []const u8) bool {
    if (trimmed.len < 3) return false;
    var ch: u8 = 0;
    var count: usize = 0;
    for (trimmed) |c| {
        if (c == ' ') continue;
        if (c != '-' and c != '*' and c != '_') return false;
        if (ch == 0) ch = c;
        if (c != ch) return false;
        count += 1;
    }
    return count >= 3;
}

fn headingStart(line: []const u8) ?struct { level: u8, content: []const u8 } {
    var p: usize = 0;
    while (p < line.len and p < 3 and line[p] == ' ') : (p += 1) {}
    const hash_start = p;
    while (p < line.len and line[p] == '#' and p - hash_start < 7) : (p += 1) {}
    const level = p - hash_start;
    if (level == 0 or level > 6) return null;
    if (p < line.len and line[p] != ' ' and line[p] != '\t') return null;
    var content = trim(line[p..]);
    // strip closing hashes
    var end = content.len;
    while (end > 0 and content[end - 1] == '#') end -= 1;
    if (end < content.len and end > 0 and (content[end - 1] == ' ' or content[end - 1] == '\t')) content = trim(content[0..end]);
    return .{ .level = @intCast(level), .content = content };
}

fn listMarker(line: []const u8) ?struct { ordered: bool, num: usize, content_start: usize } {
    var p: usize = 0;
    while (p < line.len and p < 4 and line[p] == ' ') : (p += 1) {}
    if (p >= line.len) return null;
    if ((line[p] == '-' or line[p] == '*' or line[p] == '+') and p + 1 < line.len and (line[p + 1] == ' ' or line[p + 1] == '\t')) {
        var cs = p + 2;
        while (cs < line.len and (line[cs] == ' ' or line[cs] == '\t')) : (cs += 1) {}
        return .{ .ordered = false, .num = 1, .content_start = cs };
    }
    if (std.ascii.isDigit(line[p])) {
        var q = p;
        while (q < line.len and std.ascii.isDigit(line[q])) : (q += 1) {}
        if (q + 1 < line.len and (line[q] == '.' or line[q] == ')') and (line[q + 1] == ' ' or line[q + 1] == '\t')) {
            const num = std.fmt.parseInt(usize, line[p..q], 10) catch 1;
            var cs = q + 2;
            while (cs < line.len and (line[cs] == ' ' or line[cs] == '\t')) : (cs += 1) {}
            return .{ .ordered = true, .num = num, .content_start = cs };
        }
    }
    return null;
}

fn isBlockStart(st: *State, lines: []const []const u8, idx: usize) bool {
    _ = st;
    const line = lines[idx];
    const t = trim(line);
    if (t.len == 0) return true;
    if (headingStart(line) != null) return true;
    if (std.mem.startsWith(u8, t, "```") or std.mem.startsWith(u8, t, "~~~")) return true;
    if (std.mem.startsWith(u8, t, ":::")) return true;
    if (std.mem.eql(u8, t, "[[toc]]") or std.ascii.eqlIgnoreCase(t, "[[toc]]")) return true;
    if (isHr(t)) return true;
    if (listMarker(line) != null) return true;
    if (t[0] == '>') return true;
    if (isHtmlBlockStart(t)) return true;
    if (std.mem.indexOfScalar(u8, t, '|') != null and idx + 1 < lines.len and isTableSeparatorLine(lines[idx + 1])) return true;
    return false;
}

fn countTagInLine(line: []const u8, tag: []const u8) i32 {
    var count: i32 = 0;
    var i: usize = 0;
    while (i < line.len) {
        if (line[i] != '<') {
            i += 1;
            continue;
        }
        i += 1;
        var closing = false;
        if (i < line.len and line[i] == '/') {
            closing = true;
            i += 1;
        }
        const start = i;
        while (i < line.len and (std.ascii.isAlphanumeric(line[i]) or line[i] == '-' or line[i] == ':')) : (i += 1) {}
        const name = line[start..i];
        if (name.len == 0) continue;
        if (i < line.len and !(line[i] == ' ' or line[i] == '\t' or line[i] == '>' or line[i] == '/' or line[i] == '\r')) continue;
        if (std.ascii.eqlIgnoreCase(name, tag)) {
            if (closing) count -= 1 else count += 1;
        }
    }
    return count;
}

fn firstTagName(t: []const u8, buf: []u8) []const u8 {
    if (t.len < 2 or t[0] != '<') return "";
    var p: usize = 1;
    if (t[p] == '/') p += 1;
    if (p >= t.len or !std.ascii.isAlphabetic(t[p])) return "";
    const start = p;
    while (p < t.len and (std.ascii.isAlphanumeric(t[p]) or t[p] == '-' or t[p] == ':')) : (p += 1) {}
    const raw = t[start..p];
    const n = @min(raw.len, buf.len);
    for (raw[0..n], 0..) |c, i| buf[i] = std.ascii.toLower(c);
    return buf[0..n];
}

fn htmlBlockEnd(ls: []const []const u8, start: usize) usize {
    const t = trim(ls[start]);
    if (std.mem.startsWith(u8, t, "<!--")) {
        var j = start;
        while (j < ls.len) : (j += 1) {
            if (std.mem.indexOf(u8, ls[j], "-->") != null) return j;
        }
        return ls.len - 1;
    }
    var name_buf: [32]u8 = undefined;
    const tag = firstTagName(t, &name_buf);
    const self_closing = t.len >= 2 and t[t.len - 2] == '/' and t[t.len - 1] == '>';
    if (tag.len == 0 or self_closing or isVoidHtmlTag(tag)) {
        var j = start;
        while (j < ls.len and !isBlank(ls[j])) : (j += 1) {}
        return if (j == start) start else j - 1;
    }
    var depth: i32 = 0;
    var j = start;
    while (j < ls.len) : (j += 1) {
        depth += countTagInLine(ls[j], tag);
        if (depth <= 0) return j;
    }
    return ls.len - 1;
}

fn isVoidHtmlTag(tag: []const u8) bool {
    const voids = [_][]const u8{ "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr" };
    for (voids) |v| if (std.ascii.eqlIgnoreCase(tag, v)) return true;
    return false;
}

fn isHtmlBlockStart(t: []const u8) bool {
    if (t.len < 2 or t[0] != '<') return false;
    if (std.mem.startsWith(u8, t, "<!--" ) or std.mem.startsWith(u8, t, "<!") or std.mem.startsWith(u8, t, "<?")) return true;
    var p: usize = 1;
    if (t[p] == '/') p += 1;
    if (p >= t.len or !std.ascii.isAlphabetic(t[p])) return false;
    const start = p;
    while (p < t.len and (std.ascii.isAlphanumeric(t[p]) or t[p] == '-' or t[p] == ':')) : (p += 1) {}
    const tag = t[start..p];
    const block_tags = [_][]const u8{
        "address", "article", "aside", "base", "blockquote", "body", "caption", "center", "col", "colgroup", "dd",
        "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form", "frame",
        "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend", "li", "link",
        "main", "menu", "menuitem", "nav", "noframes", "ol", "optgroup", "option", "p", "param", "pre", "script",
        "search", "section", "style", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "title", "tr", "track", "ul",
    };
    for (block_tags) |bt| {
        if (std.ascii.eqlIgnoreCase(tag, bt)) return true;
    }
    return false;
}

fn splitTableRow(a: std.mem.Allocator, line: []const u8) !std.ArrayList([]const u8) {
    var cells: std.ArrayList([]const u8) = .empty;
    var s = trim(line);
    if (s.len > 0 and s[0] == '|') s = s[1..];
    if (s.len > 0 and s[s.len - 1] == '|') s = s[0 .. s.len - 1];
    var start: usize = 0;
    while (start <= s.len) {
        const bar = std.mem.indexOfScalarPos(u8, s, start, '|');
        const end = bar orelse s.len;
        try cells.append(a, trim(s[start..end]));
        if (bar == null) break;
        start = end + 1;
    }
    return cells;
}

fn isTableSeparatorCell(cell: []const u8) bool {
    var s = trim(cell);
    if (s.len == 0) return false;
    if (s[0] == ':') s = s[1..];
    if (s.len > 0 and s[s.len - 1] == ':') s = s[0 .. s.len - 1];
    if (s.len < 3) return false;
    for (s) |c| {
        if (c != '-') return false;
    }
    return true;
}

fn isTableSeparatorLine(line: []const u8) bool {
    if (std.mem.indexOfScalar(u8, line, '-') == null) return false;
    if (std.mem.indexOfScalar(u8, line, '|') == null and !std.mem.startsWith(u8, trim(line), "---")) {
        // A single-cell separator without pipes is unusual; require a pipe to avoid matching hr.
        return false;
    }
    var cells: std.ArrayList([]const u8) = .empty;
    defer cells.deinit(std.heap.page_allocator);
    // Use a simple stack allocation independent of caller allocator.
    var s = trim(line);
    if (s.len > 0 and s[0] == '|') s = s[1..];
    if (s.len > 0 and s[s.len - 1] == '|') s = s[0 .. s.len - 1];
    var start: usize = 0;
    while (start <= s.len) {
        const bar = std.mem.indexOfScalarPos(u8, s, start, '|');
        const end = bar orelse s.len;
        if (!isTableSeparatorCell(trim(s[start..end]))) return false;
        if (bar == null) break;
        start = end + 1;
    }
    return true;
}

fn tableAlign(cell: []const u8) ?[]const u8 {
    const s = trim(cell);
    if (s.len == 0) return null;
    const left = s[0] == ':';
    const right = s[s.len - 1] == ':';
    if (left and right) return "center";
    if (right) return "right";
    if (left) return "left";
    return null;
}

fn renderBlocks(st: *State, text: []const u8, depth: usize) anyerror!void {
    if (depth > 16) {
        try appendEscaped(st.out, st.a, text);
        return;
    }
    var lines = try splitLines(st.a, text);
    defer lines.deinit(st.a);
    const ls = lines.items;
    var i: usize = 0;
    while (i < ls.len) {
        const line = ls[i];
        const t = trim(line);
        if (t.len == 0) {
            i += 1;
            continue;
        }
        // Fenced code
        if (std.mem.startsWith(u8, t, "```") or std.mem.startsWith(u8, t, "~~~")) {
            const fence_char = t[0];
            var fence_len: usize = 0;
            while (fence_len < t.len and t[fence_len] == fence_char) : (fence_len += 1) {}
            if (fence_len >= 3) {
                const info = trim(t[fence_len..]);
                var sp: usize = 0;
                while (sp < info.len and !isSpace(info[sp])) : (sp += 1) {}
                const lang = info[0..sp];
                const attrs = trim(info[sp..]);
                const title = findAttrValue(attrs, "title");
                var code: std.ArrayList(u8) = .empty;
                var j = i + 1;
                var closed = false;
                while (j < ls.len) : (j += 1) {
                    const ct = trim(ls[j]);
                    var clen: usize = 0;
                    while (clen < ct.len and ct[clen] == fence_char) : (clen += 1) {}
                    if (clen >= fence_len and ct[clen..].len == 0) {
                        closed = true;
                        break;
                    }
                    if (code.items.len > 0) try code.append(st.a, '\n');
                    try code.appendSlice(st.a, ls[j]);
                }
                if (!closed) return error.UnclosedCodeFence;
                try renderCodeBlock(st, code.items, lang, title);
                i = j + 1;
                continue;
            }
        }
        // Custom directive containers
        if (directiveHeader(t)) |hdr| {
            var j = i + 1;
            var nest: usize = 1;
            var body: std.ArrayList([]const u8) = .empty;
            var found_close = false;
            while (j < ls.len) : (j += 1) {
                const lt = trim(ls[j]);
                if (isDirectiveClose(lt)) {
                    nest -= 1;
                    if (nest == 0) {
                        found_close = true;
                        break;
                    }
                    try body.append(st.a, ls[j]);
                } else if (directiveHeader(lt) != null) {
                    nest += 1;
                    try body.append(st.a, ls[j]);
                } else {
                    try body.append(st.a, ls[j]);
                }
            }
            if (!found_close) return error.UnclosedDirective;
            try renderDirective(st, hdr.name, hdr.rest, body.items, depth);
            i = j + 1;
            continue;
        }
        // Raw HTML block (keeps blank lines inside paired top-level elements).
        if (isHtmlBlockStart(t)) {
            const end = htmlBlockEnd(ls, i);
            while (i <= end and i < ls.len) : (i += 1) {
                try st.out.appendSlice(st.a, ls[i]);
                try st.out.append(st.a, '\n');
            }
            continue;
        }
        // TOC placeholder
        if (std.ascii.eqlIgnoreCase(t, "[[toc]]")) {
            try st.out.appendSlice(st.a, "<!--DUCKTOWN_TOC-->");
            i += 1;
            continue;
        }
        // Heading
        if (headingStart(line)) |h| {
            var content = h.content;
            var explicit_id: ?[]const u8 = null;
            if (content.len > 4 and std.mem.endsWith(u8, content, "}")) {
                if (std.mem.lastIndexOfScalar(u8, content, '{')) |open| {
                    if (open > 0 and content[open + 1] == '#') {
                        explicit_id = trim(content[open + 2 .. content.len - 1]);
                        content = trim(content[0..open]);
                    }
                }
            }
            var rendered: std.ArrayList(u8) = .empty;
            try renderInline(st, &rendered, content, 0);
            const plain = try stripTagsPlain(st.a, rendered.items);
            var id = if (explicit_id) |eid| try st.a.dupe(u8, eid) else try slugify(st.a, plain);
            if (id.len == 0) id = "section";
            var count: usize = st.ids.get(id) orelse 0;
            while (count > 0) {
                count += 1;
                const candidate = try std.fmt.allocPrint(st.a, "{s}-{d}", .{ id, count });
                if (!st.ids.contains(candidate)) {
                    id = candidate;
                    break;
                }
            }
            try st.ids.put(id, 1);
            try st.headings.append(st.a, .{ .level = h.level, .id = id, .text = plain });
            try st.out.print(st.a, "<h{d} id=\"", .{h.level});
            try appendEscapedAttr(st.out, st.a, id);
            try st.out.appendSlice(st.a, "\">");
            try st.out.appendSlice(st.a, rendered.items);
            try st.out.print(st.a, "</h{d}>\n", .{h.level});
            i += 1;
            continue;
        }
        // Horizontal rule
        if (isHr(t)) {
            try st.out.appendSlice(st.a, "<hr />\n");
            i += 1;
            continue;
        }
        // Table
        if (std.mem.indexOfScalar(u8, t, '|') != null and i + 1 < ls.len and isTableSeparatorLine(ls[i + 1])) {
            const headers = try splitTableRow(st.a, ls[i]);
            const seps = try splitTableRow(st.a, ls[i + 1]);
            var aligns: std.ArrayList(?[]const u8) = .empty;
            for (headers.items, 0..) |_, ci| {
                const sep = if (ci < seps.items.len) seps.items[ci] else "---";
                try aligns.append(st.a, tableAlign(sep));
            }
            try st.out.appendSlice(st.a, "<div class=\"table-wrap\"><table>\n<thead>\n<tr>");
            for (headers.items, 0..) |cell, ci| {
                try st.out.appendSlice(st.a, "<th");
                if (aligns.items[ci]) |al| {
                    try st.out.appendSlice(st.a, " style=\"text-align:");
                    try st.out.appendSlice(st.a, al);
                    try st.out.append(st.a, '"');
                }
                try st.out.append(st.a, '>');
                try renderInline(st, st.out, cell, 0);
                try st.out.appendSlice(st.a, "</th>");
            }
            try st.out.appendSlice(st.a, "</tr>\n</thead>\n<tbody>\n");
            var j = i + 2;
            while (j < ls.len and !isBlank(ls[j]) and std.mem.indexOfScalar(u8, ls[j], '|') != null) : (j += 1) {
                const row = try splitTableRow(st.a, ls[j]);
                try st.out.appendSlice(st.a, "<tr>");
                var ci: usize = 0;
                while (ci < headers.items.len) : (ci += 1) {
                    const cell = if (ci < row.items.len) row.items[ci] else "";
                    try st.out.appendSlice(st.a, "<td");
                    if (ci < aligns.items.len) if (aligns.items[ci]) |al| {
                        try st.out.appendSlice(st.a, " style=\"text-align:");
                        try st.out.appendSlice(st.a, al);
                        try st.out.append(st.a, '"');
                    };
                    try st.out.append(st.a, '>');
                    try renderInline(st, st.out, cell, 0);
                    try st.out.appendSlice(st.a, "</td>");
                }
                try st.out.appendSlice(st.a, "</tr>\n");
            }
            try st.out.appendSlice(st.a, "</tbody>\n</table></div>\n");
            i = j;
            continue;
        }
        // Blockquote
        if (t[0] == '>') {
            var quote: std.ArrayList(u8) = .empty;
            var j = i;
            while (j < ls.len) : (j += 1) {
                const ql = trim(ls[j]);
                if (ql.len == 0 or ql[0] != '>') break;
                var rest = ql[1..];
                if (rest.len > 0 and rest[0] == ' ') rest = rest[1..];
                if (quote.items.len > 0) try quote.append(st.a, '\n');
                try quote.appendSlice(st.a, rest);
            }
            try st.out.appendSlice(st.a, "<blockquote>\n");
            try renderBlocks(st, quote.items, depth + 1);
            try st.out.appendSlice(st.a, "</blockquote>\n");
            i = j;
            continue;
        }
        // Lists
        if (listMarker(line)) |first_marker| {
            const ordered = first_marker.ordered;
            var j = i;
            var items: std.ArrayList([]const u8) = .empty;
            while (j < ls.len) {
                const m = listMarker(ls[j]) orelse break;
                if (m.ordered != ordered) break;
                var buf: std.ArrayList(u8) = .empty;
                try buf.appendSlice(st.a, trim(ls[j][m.content_start..]));
                j += 1;
                while (j < ls.len) {
                    if (isBlank(ls[j])) {
                        // skip loose blank only when followed by another item of the same type
                        if (j + 1 < ls.len) {
                            if (listMarker(ls[j + 1])) |nm| {
                                if (nm.ordered == ordered) {
                                    j += 1;
                                    break;
                                }
                            }
                        }
                        break;
                    }
                    if (listMarker(ls[j]) != null) break;
                    const cont = ls[j];
                    if (cont.len > 0 and (cont[0] == ' ' or cont[0] == '\t')) {
                        const ctrim = trim(cont);
                        if (ctrim.len > 0) {
                            if (buf.items.len > 0) try buf.append(st.a, ' ');
                            try buf.appendSlice(st.a, ctrim);
                        }
                        j += 1;
                        continue;
                    }
                    break;
                }
                try items.append(st.a, buf.items);
                // if we skipped a blank and broke, continue outer if next item matches
                if (j >= ls.len) break;
                if (listMarker(ls[j]) == null) break;
            }
            const tag: []const u8 = if (ordered) "ol" else "ul";
            try st.out.append(st.a, '<');
            try st.out.appendSlice(st.a, tag);
            if (ordered and first_marker.num != 1) {
                try st.out.print(st.a, " start=\"{d}\"", .{first_marker.num});
            }
            try st.out.appendSlice(st.a, ">\n");
            for (items.items) |item| {
                var content = item;
                var task: ?u8 = null;
                if (content.len >= 4 and content[0] == '[' and content[2] == ']' and content[3] == ' ') {
                    const c = std.ascii.toLower(content[1]);
                    if (c == ' ' or c == 'x') {
                        task = c;
                        content = content[4..];
                    }
                }
                try st.out.appendSlice(st.a, "<li>");
                if (task) |tc| {
                    try st.out.appendSlice(st.a, "<input type=\"checkbox\" disabled");
                    if (tc == 'x') try st.out.appendSlice(st.a, " checked");
                    try st.out.appendSlice(st.a, " /> ");
                }
                try renderInline(st, st.out, content, 0);
                try st.out.appendSlice(st.a, "</li>\n");
            }
            try st.out.appendSlice(st.a, "</");
            try st.out.appendSlice(st.a, tag);
            try st.out.appendSlice(st.a, ">\n");
            i = j;
            continue;
        }
        // Paragraph
        var para: std.ArrayList(u8) = .empty;
        while (i < ls.len and !isBlank(ls[i])) {
            if (para.items.len > 0 and isBlockStart(st, ls, i)) break;
            if (para.items.len > 0) try para.append(st.a, '\n');
            try para.appendSlice(st.a, trim(ls[i]));
            i += 1;
        }
        if (para.items.len > 0) {
            try st.out.appendSlice(st.a, "<p>");
            try renderInline(st, st.out, para.items, 0);
            try st.out.appendSlice(st.a, "</p>\n");
        }
    }
}

fn replaceAll(a: std.mem.Allocator, input: []const u8, needle: []const u8, replacement: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var pos: usize = 0;
    while (indexOfFrom(input, pos, needle)) |idx| {
        try out.appendSlice(a, input[pos..idx]);
        try out.appendSlice(a, replacement);
        pos = idx + needle.len;
    }
    try out.appendSlice(a, input[pos..]);
    return out.toOwnedSlice(a);
}

fn buildToc(a: std.mem.Allocator, headings: []const Heading) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "<nav class=\"toc\" aria-label=\"Table of contents\">\n<p class=\"toc-title\">On this page</p>\n<ul>\n");
    for (headings) |h| {
        try out.print(a, "<li class=\"toc-level-{d}\"><a href=\"#", .{h.level});
        try appendEscapedAttr(&out, a, h.id);
        try out.appendSlice(a, "\">");
        try appendEscaped(&out, a, h.text);
        try out.appendSlice(a, "</a></li>\n");
    }
    try out.appendSlice(a, "</ul>\n</nav>\n");
    return out.toOwnedSlice(a);
}

pub fn render(allocator: std.mem.Allocator, ctx: *const Context, input: []const u8) !RenderResult {
    var out: std.ArrayList(u8) = .empty;
    var headings: std.ArrayList(Heading) = .empty;
    var ids = std.StringHashMap(usize).init(allocator);
    var st = State{
        .a = allocator,
        .ctx = ctx,
        .out = &out,
        .headings = &headings,
        .ids = &ids,
    };
    try renderBlocks(&st, input, 0);
    var html: []const u8 = out.items;
    if (indexOfFrom(html, 0, "<!--DUCKTOWN_TOC-->") != null) {
        const toc = try buildToc(allocator, headings.items);
        html = try replaceAll(allocator, html, "<!--DUCKTOWN_TOC-->", toc);
    }
    return .{ .html = html, .headings = try headings.toOwnedSlice(allocator) };
}

pub fn extractTitle(a: std.mem.Allocator, html: []const u8) !?[]const u8 {
    var search: usize = 0;
    while (indexOfFrom(html, search, "<h1") orelse indexOfFrom(html, search, "<h2")) |idx| {
        const tag_open = std.mem.indexOfScalarPos(u8, html, idx, '>') orelse return null;
        const close_tag = if (std.mem.startsWith(u8, html[idx..], "<h1")) "</h1>" else "</h2>";
        const end = indexOfFrom(html, tag_open + 1, close_tag) orelse return null;
        const plain = try stripTagsPlain(a, html[tag_open + 1 .. end]);
        const trimmed = trim(plain);
        if (trimmed.len > 0) return try a.dupe(u8, trimmed);
        search = end + close_tag.len;
    }
    return null;
}

test "markdown renders headings lists code tables and raw html" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const meta = frontmatter.Meta.init(a);
    const ctx = Context{ .io = std.testing.io, .allocator = a, .root = std.Io.Dir.cwd(), .page_title = "Demo", .meta = &meta };
    const src =
        \\# Hello {#top}
        \\
        \\A paragraph with **bold**, *em*, `code`, and ==mark==.
        \\
        \\- one
        \\- two
        \\
        \\| Name | Value |
        \\| --- | ---: |
        \\| alpha | 1 |
        \\
        \\```ts title="app.ts"
        \\const x: number = 1;
        \\```
        \\
        \\<div class="raw">keep <b>me</b></div>
    ;
    const res = try render(a, &ctx, src);
    try std.testing.expect(indexOfFrom(res.html, 0, "<h1 id=\"top\">Hello</h1>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<strong>bold</strong>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<mark>mark</mark>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<li>one</li>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<table>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<figcaption>app.ts</figcaption>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "tok-k\">const</span>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<div class=\"raw\">keep <b>me</b></div>") != null);
}

test "raw html block keeps blank lines and pre content" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const meta = frontmatter.Meta.init(a);
    const ctx = Context{ .io = std.testing.io, .allocator = a, .root = std.Io.Dir.cwd(), .meta = &meta };
    const src =
        \\<section class="demo">
        \\<pre><code>line one
        \\
        \\line two</code></pre>
        \\<p>after</p>
        \\</section>
        \\
        \\Outside paragraph.
    ;
    const res = try render(a, &ctx, src);
    try std.testing.expect(indexOfFrom(res.html, 0, "<pre><code>line one\n\nline two</code></pre>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<p>after</p>\n</section>") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<p>Outside paragraph.</p>") != null);
}

test "custom markdown syntax: callouts, variables, toc, code include" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const meta = frontmatter.Meta.init(a);
    const ctx = Context{
        .io = std.testing.io,
        .allocator = a,
        .root = std.Io.Dir.cwd(),
        .site_title = "Ducktown",
        .page_title = "Guide",
        .page_date = "2026-12-27",
        .meta = &meta,
    };
    const src =
        \\[[toc]]
        \\
        \\## Start
        \\
        \\:::note Read this
        \\Hello {{site.title}} on {{date}}.
        \\:::
        \\
        \\:::details More
        \\- [x] done
        \\:::
    ;
    const res = try render(a, &ctx, src);
    try std.testing.expect(indexOfFrom(res.html, 0, "<nav class=\"toc\"") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "href=\"#start\"") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<aside class=\"callout callout-note\"") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "Ducktown on 2026-12-27.") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "<details class=\"callout callout-details\">") != null);
    try std.testing.expect(indexOfFrom(res.html, 0, "checked") != null);
}

test "unknown directive and unclosed fence fail" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const meta = frontmatter.Meta.init(a);
    const ctx = Context{ .io = std.testing.io, .allocator = a, .root = std.Io.Dir.cwd(), .meta = &meta };
    try std.testing.expectError(error.UnknownDirective, render(a, &ctx, ":::wat\nx\n:::\n"));
    try std.testing.expectError(error.UnclosedCodeFence, render(a, &ctx, "```js\nconst x = 1;\n"));
}
