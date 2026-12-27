const std = @import("std");

fn isIdentStart(c: u8) bool {
    return std.ascii.isAlphabetic(c) or c == '_' or c == '$';
}

fn isIdentContinue(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '$';
}

pub fn canonicalLang(lang_in: []const u8) ?[]const u8 {
    const lang = std.mem.trim(u8, lang_in, " \t\r\n");
    if (lang.len == 0) return null;
    var buf: [24]u8 = undefined;
    if (lang.len > buf.len) return null;
    for (lang, 0..) |c, i| buf[i] = std.ascii.toLower(c);
    const l = buf[0..lang.len];
    if (std.mem.eql(u8, l, "js") or std.mem.eql(u8, l, "javascript") or std.mem.eql(u8, l, "mjs") or std.mem.eql(u8, l, "cjs")) return "js";
    if (std.mem.eql(u8, l, "jsx") or std.mem.eql(u8, l, "javascriptreact")) return "jsx";
    if (std.mem.eql(u8, l, "ts") or std.mem.eql(u8, l, "typescript") or std.mem.eql(u8, l, "mts") or std.mem.eql(u8, l, "cts")) return "ts";
    if (std.mem.eql(u8, l, "tsx") or std.mem.eql(u8, l, "typescriptreact")) return "tsx";
    if (std.mem.eql(u8, l, "json") or std.mem.eql(u8, l, "jsonc") or std.mem.eql(u8, l, "json5")) return "json";
    return null;
}

pub fn isSupported(lang: []const u8) bool {
    return canonicalLang(lang) != null;
}

pub fn inferFromPath(path: []const u8) []const u8 {
    const ext = std.fs.path.extension(path);
    if (std.ascii.eqlIgnoreCase(ext, ".ts") or std.ascii.eqlIgnoreCase(ext, ".mts") or std.ascii.eqlIgnoreCase(ext, ".cts")) return "ts";
    if (std.ascii.eqlIgnoreCase(ext, ".tsx")) return "tsx";
    if (std.ascii.eqlIgnoreCase(ext, ".jsx")) return "jsx";
    if (std.ascii.eqlIgnoreCase(ext, ".js") or std.ascii.eqlIgnoreCase(ext, ".mjs") or std.ascii.eqlIgnoreCase(ext, ".cjs")) return "js";
    if (std.ascii.eqlIgnoreCase(ext, ".json") or std.ascii.eqlIgnoreCase(ext, ".jsonc")) return "json";
    return "text";
}

fn appendEscaped(out: *std.ArrayList(u8), allocator: std.mem.Allocator, text: []const u8) !void {
    for (text) |c| {
        switch (c) {
            '&' => try out.appendSlice(allocator, "&amp;"),
            '<' => try out.appendSlice(allocator, "&lt;"),
            '>' => try out.appendSlice(allocator, "&gt;"),
            '"' => try out.appendSlice(allocator, "&quot;"),
            else => try out.append(allocator, c),
        }
    }
}

fn emitSpan(out: *std.ArrayList(u8), allocator: std.mem.Allocator, class: []const u8, text: []const u8) !void {
    if (text.len == 0) return;
    try out.appendSlice(allocator, "<span class=\"");
    try out.appendSlice(allocator, class);
    try out.appendSlice(allocator, "\">");
    try appendEscaped(out, allocator, text);
    try out.appendSlice(allocator, "</span>");
}

const JsKeyword = struct { word: []const u8 };
const js_keywords = [_][]const u8{
    "abstract", "any", "as", "asserts", "async", "await", "bigint", "boolean", "break", "case", "catch",
    "class", "const", "constructor", "continue", "debugger", "declare", "default", "delete", "do", "else",
    "enum", "export", "extends", "false", "finally", "for", "from", "function", "get", "if", "implements",
    "import", "in", "infer", "instanceof", "interface", "is", "keyof", "let", "module", "namespace", "never",
    "new", "null", "number", "object", "of", "package", "private", "protected", "public", "readonly", "return",
    "satisfies", "set", "static", "string", "super", "switch", "symbol", "this", "throw", "true", "try", "type",
    "typeof", "undefined", "unique", "unknown", "var", "void", "while", "with", "yield",
};

fn isKeyword(word: []const u8) bool {
    for (js_keywords) |kw| {
        if (std.mem.eql(u8, word, kw)) return true;
    }
    return false;
}

fn isLiteral(word: []const u8) bool {
    return std.mem.eql(u8, word, "true") or std.mem.eql(u8, word, "false") or std.mem.eql(u8, word, "null") or std.mem.eql(u8, word, "undefined");
}

fn isTypeWord(word: []const u8) bool {
    if (word.len == 0) return false;
    if (std.mem.eql(u8, word, "string") or std.mem.eql(u8, word, "number") or std.mem.eql(u8, word, "boolean") or
        std.mem.eql(u8, word, "object") or std.mem.eql(u8, word, "unknown") or std.mem.eql(u8, word, "never") or
        std.mem.eql(u8, word, "any") or std.mem.eql(u8, word, "void") or std.mem.eql(u8, word, "bigint") or
        std.mem.eql(u8, word, "symbol") or std.mem.eql(u8, word, "undefined")) return false;
    return std.ascii.isUpper(word[0]);
}

/// Highlight JS/TS/JSX/TSX/JSON into HTML spans. Caller must free the result.
pub fn highlight(allocator: std.mem.Allocator, code: []const u8, lang_in: []const u8) ![]u8 {
    const lang = canonicalLang(lang_in) orelse return error.UnsupportedLanguage;
    const is_json = std.mem.eql(u8, lang, "json");
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var i: usize = 0;
    while (i < code.len) {
        const c = code[i];
        // whitespace
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n') {
            try out.append(allocator, c);
            i += 1;
            continue;
        }
        // comments
        if (i + 1 < code.len and c == '/' and code[i + 1] == '/') {
            const start = i;
            while (i < code.len and code[i] != '\n') : (i += 1) {}
            try emitSpan(&out, allocator, "tok-c", code[start..i]);
            continue;
        }
        if (i + 1 < code.len and c == '/' and code[i + 1] == '*') {
            const start = i;
            i += 2;
            while (i + 1 < code.len and !(code[i] == '*' and code[i + 1] == '/')) : (i += 1) {}
            if (i + 1 < code.len) i += 2 else i = code.len;
            try emitSpan(&out, allocator, "tok-c", code[start..i]);
            continue;
        }
        // strings
        if (c == '"' or c == '\'' or c == '`') {
            const quote = c;
            const start = i;
            i += 1;
            while (i < code.len) {
                if (code[i] == '\\' and i + 1 < code.len) {
                    i += 2;
                    continue;
                }
                if (code[i] == quote) {
                    i += 1;
                    break;
                }
                // Template literals keep going across newlines; regular strings do too here.
                i += 1;
            }
            try emitSpan(&out, allocator, "tok-s", code[start..i]);
            continue;
        }
        // numbers
        if (std.ascii.isDigit(c) or (c == '.' and i + 1 < code.len and std.ascii.isDigit(code[i + 1]))) {
            const start = i;
            i += 1;
            while (i < code.len and (std.ascii.isAlphanumeric(code[i]) or code[i] == '_' or code[i] == '.')) : (i += 1) {}
            try emitSpan(&out, allocator, "tok-n", code[start..i]);
            continue;
        }
        // identifiers / keywords
        if (isIdentStart(c)) {
            const start = i;
            i += 1;
            while (i < code.len and isIdentContinue(code[i])) : (i += 1) {}
            const word = code[start..i];
            var j = i;
            while (j < code.len and (code[j] == ' ' or code[j] == '\t')) : (j += 1) {}
            const next = if (j < code.len) code[j] else 0;
            if (isLiteral(word)) {
                try emitSpan(&out, allocator, "tok-k", word);
            } else if (!is_json and isKeyword(word)) {
                if (isTypeWord(word)) try emitSpan(&out, allocator, "tok-t", word) else try emitSpan(&out, allocator, "tok-k", word);
            } else if (!is_json and isTypeWord(word)) {
                try emitSpan(&out, allocator, "tok-t", word);
            } else if (!is_json and next == '(') {
                try emitSpan(&out, allocator, "tok-f", word);
            } else {
                try appendEscaped(&out, allocator, word);
            }
            continue;
        }
        // JSX tag names (best effort): <Tag, </Tag
        if (!is_json and c == '<' and i + 1 < code.len and (isIdentStart(code[i + 1]) or code[i + 1] == '/')) {
            const start = i;
            i += 1;
            if (i < code.len and code[i] == '/') i += 1;
            const name_start = i;
            while (i < code.len and isIdentContinue(code[i])) : (i += 1) {}
            if (i > name_start and std.ascii.isUpper(code[name_start])) {
                try out.appendSlice(allocator, "&lt;");
                if (start + 1 < code.len and code[start + 1] == '/') try out.append(allocator, '/');
                try emitSpan(&out, allocator, "tok-t", code[name_start..i]);
                continue;
            }
            i = start;
        }
        // punctuation / other
        switch (c) {
            '&' => try out.appendSlice(allocator, "&amp;"),
            '<' => try out.appendSlice(allocator, "&lt;"),
            '>' => try out.appendSlice(allocator, "&gt;"),
            '"' => try out.appendSlice(allocator, "&quot;"),
            else => try out.append(allocator, c),
        }
        i += 1;
    }
    return out.toOwnedSlice(allocator);
}

test "js highlighter marks keywords, strings, comments and functions" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const html = try highlight(arena.allocator(), "const greet = (name: string) => console.log(`hi ${name}`); // ok", "typescript");
    try std.testing.expect(std.mem.indexOf(u8, html, "<span class=\"tok-k\">const</span>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<span class=\"tok-s\">`hi ${name}`</span>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<span class=\"tok-c\">// ok</span>") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<span class=\"tok-f\">log</span>") != null);
}

test "json highlighter escapes markup and keys stay readable" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const html = try highlight(arena.allocator(), "{\"a\": \"<x>\", \"b\": true}", "json");
    try std.testing.expect(std.mem.indexOf(u8, html, "&lt;x&gt;") != null);
    try std.testing.expect(std.mem.indexOf(u8, html, "<span class=\"tok-k\">true</span>") != null);
}
