const std = @import("std");
const Io = std.Io;
const builder = @import("builder.zig");

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn contentType(path: []const u8) []const u8 {
    const ext = std.fs.path.extension(path);
    if (std.ascii.eqlIgnoreCase(ext, ".html") or std.ascii.eqlIgnoreCase(ext, ".htm")) return "text/html; charset=utf-8";
    if (std.ascii.eqlIgnoreCase(ext, ".css")) return "text/css; charset=utf-8";
    if (std.ascii.eqlIgnoreCase(ext, ".js") or std.ascii.eqlIgnoreCase(ext, ".mjs") or std.ascii.eqlIgnoreCase(ext, ".cjs")) return "text/javascript; charset=utf-8";
    if (std.ascii.eqlIgnoreCase(ext, ".json") or std.ascii.eqlIgnoreCase(ext, ".map")) return "application/json; charset=utf-8";
    if (std.ascii.eqlIgnoreCase(ext, ".svg")) return "image/svg+xml";
    if (std.ascii.eqlIgnoreCase(ext, ".png")) return "image/png";
    if (std.ascii.eqlIgnoreCase(ext, ".jpg") or std.ascii.eqlIgnoreCase(ext, ".jpeg")) return "image/jpeg";
    if (std.ascii.eqlIgnoreCase(ext, ".webp")) return "image/webp";
    if (std.ascii.eqlIgnoreCase(ext, ".woff2")) return "font/woff2";
    if (std.ascii.eqlIgnoreCase(ext, ".woff")) return "font/woff";
    if (std.ascii.eqlIgnoreCase(ext, ".ico")) return "image/x-icon";
    if (std.ascii.eqlIgnoreCase(ext, ".xml")) return "application/xml; charset=utf-8";
    if (std.ascii.eqlIgnoreCase(ext, ".txt") or std.ascii.eqlIgnoreCase(ext, ".md")) return "text/plain; charset=utf-8";
    return "application/octet-stream";
}

fn sendResponse(w: *Io.Writer, status: []const u8, ctype: []const u8, body: []const u8, head_only: bool) !void {
    try w.print("HTTP/1.1 {s}\r\nContent-Type: {s}\r\nContent-Length: {d}\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n", .{ status, ctype, body.len });
    if (!head_only) try w.writeAll(body);
    try w.flush();
}

fn percentDecode(a: std.mem.Allocator, input: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < input.len) {
        if (input[i] == '%' and i + 2 < input.len) {
            const hi = std.fmt.charToDigit(input[i + 1], 16) catch {
                try out.append(a, input[i]);
                i += 1;
                continue;
            };
            const lo = std.fmt.charToDigit(input[i + 2], 16) catch {
                try out.append(a, input[i]);
                i += 1;
                continue;
            };
            try out.append(a, hi * 16 + lo);
            i += 3;
        } else {
            try out.append(a, input[i]);
            i += 1;
        }
    }
    return out.toOwnedSlice(a);
}

fn safeRelPath(a: std.mem.Allocator, raw_path: []const u8) !?[]const u8 {
    const decoded = try percentDecode(a, raw_path);
    if (decoded.len == 0 or decoded[0] != '/') return null;
    var path = decoded;
    while (path.len > 0 and path[0] == '/') path = path[1..];
    if (path.len == 0) return try a.dupe(u8, "index.html");
    if (path[path.len - 1] == '/') {
        if (std.mem.indexOf(u8, path, "..") != null) return null;
        return try std.fmt.allocPrint(a, "{s}index.html", .{path});
    }
    var it = std.mem.splitScalar(u8, path, '/');
    while (it.next()) |seg| {
        if (seg.len == 0 or eql(seg, ".") or eql(seg, "..")) return null;
        if (std.mem.indexOfScalar(u8, seg, '\\') != null) return null;
    }
    return try a.dupe(u8, path);
}

fn serveRequest(init: std.process.Init, out_path: []const u8, stream: Io.net.Stream, out_w: *Io.Writer) void {
    const io = init.io;
    var reader_buf: [16_384]u8 = undefined;
    var writer_buf: [32_768]u8 = undefined;
    var sr = stream.reader(io, &reader_buf);
    const reader = &sr.interface;
    var sw = stream.writer(io, &writer_buf);
    const writer = &sw.interface;

    var arena = std.heap.ArenaAllocator.init(init.gpa);
    defer arena.deinit();
    const a = arena.allocator();

    var method_buf: [16]u8 = undefined;
    var target_buf: [4096]u8 = undefined;

    const raw_req = reader.takeDelimiter('\n') catch return;
    const req_line = raw_req orelse return;
    const req = std.mem.trim(u8, req_line, " \t\r");
    if (req.len == 0) return;
    const first_space = std.mem.indexOfScalar(u8, req, ' ') orelse return;
    const method_raw = req[0..first_space];
    if (method_raw.len > method_buf.len) return;
    @memcpy(method_buf[0..method_raw.len], method_raw);
    const method = method_buf[0..method_raw.len];
    const after = req[first_space + 1 ..];
    const second_space = std.mem.indexOfScalar(u8, after, ' ') orelse after.len;
    const target_raw = after[0..second_space];
    if (target_raw.len > target_buf.len) return;
    @memcpy(target_buf[0..target_raw.len], target_raw);
    const target = target_buf[0..target_raw.len];

    // drain headers
    var header_count: usize = 0;
    while (header_count < 128) : (header_count += 1) {
        const raw_header = reader.takeDelimiter('\n') catch return;
        const hl = raw_header orelse break;
        if (std.mem.trim(u8, hl, " \t\r").len == 0) break;
    }

    const head_only = eql(method, "HEAD");
    if (!eql(method, "GET") and !head_only) {
        sendResponse(writer, "405 Method Not Allowed", "text/plain; charset=utf-8", "Method Not Allowed\n", false) catch return;
        return;
    }
    const qpos = std.mem.indexOfScalar(u8, target, '?');
    const raw_path = if (qpos) |q| target[0..q] else target;
    const rel = safeRelPath(a, raw_path) catch return orelse {
        sendResponse(writer, "400 Bad Request", "text/plain; charset=utf-8", "Bad Request\n", head_only) catch return;
        return;
    };

    var dir = builder.openRoot(io, out_path) catch {
        sendResponse(writer, "500 Internal Server Error", "text/plain; charset=utf-8", "Output directory missing\n", head_only) catch return;
        return;
    };
    defer dir.close(io);
    const body = dir.readFileAlloc(io, rel, a, .unlimited) catch {
        sendResponse(writer, "404 Not Found", "text/plain; charset=utf-8", "Not Found\n", head_only) catch return;
        return;
    };
    sendResponse(writer, "200 OK", contentType(rel), body, head_only) catch return;
    _ = out_w;
}

pub fn run(init: std.process.Init, root_path: []const u8, config_arg: ?[]const u8, host: []const u8, port: u16, watch: bool, out_w: *Io.Writer, err_w: *Io.Writer) !void {
    const io = init.io;
    var address: Io.net.IpAddress = undefined;
    if (eql(host, "localhost")) {
        address = .{ .ip4 = Io.net.Ip4Address.loopback(port) };
    } else {
        address = Io.net.IpAddress.parse(host, port) catch Io.net.IpAddress.resolve(io, host, port) catch |e| {
            try err_w.print("error: cannot resolve host '{s}': {s}\n", .{ host, @errorName(e) });
            return e;
        };
    }
    var server = address.listen(io, .{ .reuse_address = true }) catch |e| {
        try err_w.print("error: cannot listen on {s}:{d}: {s}\n", .{ host, port, @errorName(e) });
        return e;
    };
    defer server.deinit(io);

    const initial = try builder.build(io, init.gpa, root_path, config_arg, err_w);
    try out_w.print("[*] Serving {s} at http://{s}:{d}\n", .{ initial.output, host, port });
    if (watch) try out_w.writeAll("[*] Watching content, templates, static files, and config; rebuilds on request\n");
    try out_w.writeAll("    press Ctrl+C to stop\n");
    try out_w.flush();

    var last_fp = builder.fingerprint(io, init.gpa, root_path, config_arg) catch 0;
    while (true) {
        const stream = server.accept(io) catch |e| {
            if (e == error.SocketNotListening) break;
            continue;
        };
        if (watch) {
            const fp = builder.fingerprint(io, init.gpa, root_path, config_arg) catch last_fp;
            if (fp != last_fp) {
                last_fp = fp;
                var arena = std.heap.ArenaAllocator.init(init.gpa);
                defer arena.deinit();
                const result = builder.build(io, arena.allocator(), root_path, config_arg, err_w) catch |e| {
                    out_w.print("[X] Rebuild failed: {s}\n", .{@errorName(e)}) catch {};
                    out_w.flush() catch {};
                    serveRequest(init, initial.output, stream, out_w);
                    stream.close(io);
                    continue;
                };
                out_w.print("[*] Rebuilt {d} page(s) -> {s}\n", .{ result.pages, result.output }) catch {};
                out_w.flush() catch {};
            }
        }
        serveRequest(init, initial.output, stream, out_w);
        stream.close(io);
    }
}
