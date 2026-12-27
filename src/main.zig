const std = @import("std");
const Io = std.Io;
const builder = @import("builder.zig");
const config = @import("config.zig");
const server = @import("server.zig");

const version = builder.version;

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn printHelp(w: *Io.Writer) !void {
    try w.print(
        \\ducktown {s} · tiny static site generator (Zig)
        \\
        \\USAGE
        \\  ducktown init [path] [--force]
        \\  ducktown build [--root PATH] [--config FILE]
        \\  ducktown serve [--root PATH] [--config FILE] [--host 127.0.0.1] [--port 8000] [--watch]
        \\  ducktown new <title> [--root PATH] [--force]
        \\  ducktown clean [--root PATH]
        \\  ducktown version | help
        \\
        \\FEATURES
        \\  Markdown + front matter, template hooks, pretty URLs, sitemap, legacy Sitefile support
        \\  JS/TS asset bundling via Bun when "js.entries" is set in ducktown.json
        \\  Built-in JS/TS/JSX/TSX/JSON code highlighting
        \\  Custom Markdown: :::note/tip/warning/danger/details callouts, :::code file="..." includes,
        \\  {{variables}}, [[toc]], ==highlight==, task lists, tables
        \\
        \\EXAMPLES
        \\  ducktown init my-site
        \\  ducktown build --root site
        \\  ducktown serve --root site --watch --port 8000
        \\  ducktown new "Release notes"
        \\
    , .{version});
}

const Cli = struct {
    command: ?[]const u8 = null,
    positional: ?[]const u8 = null,
    root: []const u8 = ".",
    config: ?[]const u8 = null,
    host: []const u8 = "127.0.0.1",
    port: u16 = 8000,
    watch: bool = false,
    force: bool = false,
    help: bool = false,
    version: bool = false,
};

fn parseCli(a: std.mem.Allocator, args: []const [:0]const u8, err_w: *Io.Writer) !union(enum) { ok: Cli, exit: u8 } {
    var cli = Cli{};
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg: []const u8 = args[i];
        if (eql(arg, "--help") or eql(arg, "-h")) {
            cli.help = true;
        } else if (eql(arg, "--version") or eql(arg, "-V")) {
            cli.version = true;
        } else if (eql(arg, "--watch")) {
            cli.watch = true;
        } else if (eql(arg, "--force")) {
            cli.force = true;
        } else if (eql(arg, "--root")) {
            i += 1;
            if (i >= args.len) return .{ .exit = try fail(err_w, "--root requires a path", .{}) };
            cli.root = args[i];
        } else if (eql(arg, "--config")) {
            i += 1;
            if (i >= args.len) return .{ .exit = try fail(err_w, "--config requires a file", .{}) };
            cli.config = args[i];
        } else if (eql(arg, "--host")) {
            i += 1;
            if (i >= args.len) return .{ .exit = try fail(err_w, "--host requires a value", .{}) };
            cli.host = args[i];
        } else if (eql(arg, "--port")) {
            i += 1;
            if (i >= args.len) return .{ .exit = try fail(err_w, "--port requires a number", .{}) };
            const parsed = std.fmt.parseInt(u16, args[i], 10) catch return .{ .exit = try fail(err_w, "invalid --port '{s}'", .{args[i]}) };
            cli.port = parsed;
        } else if (std.mem.startsWith(u8, arg, "-")) {
            return .{ .exit = try fail(err_w, "unknown option '{s}'", .{arg}) };
        } else if (cli.command == null) {
            cli.command = arg;
        } else if (cli.positional == null) {
            cli.positional = arg;
        } else {
            return .{ .exit = try fail(err_w, "unexpected argument '{s}'", .{arg}) };
        }
    }
    _ = a;
    return .{ .ok = cli };
}

fn fail(w: *Io.Writer, comptime fmt: []const u8, args: anytype) !u8 {
    try w.print("error: " ++ fmt ++ "\n", args);
    return 2;
}

fn cmdBuild(init: std.process.Init, cli: Cli, out_w: *Io.Writer, err_w: *Io.Writer) !u8 {
    const result = builder.build(init.io, init.gpa, cli.root, cli.config, err_w) catch |e| {
        if (e == error.InvalidConfig or e == error.ConfigNotFound or e == error.ContentDirNotFound or e == error.TemplateNotFound) {
            try err_w.print("error: build failed: {s}\n", .{@errorName(e)});
        }
        return 1;
    };
    try out_w.print("[*] Built {d} page(s) -> {s}\n", .{ result.pages, result.output });
    if (result.drafts > 0) try out_w.print("    skipped drafts: {d}\n", .{result.drafts});
    if (result.static_files > 0) try out_w.print("    copied static files: {d}\n", .{result.static_files});
    if (result.js_entries > 0) try out_w.print("    bundled js/ts entries: {d}\n", .{result.js_entries});
    if (result.config_path) |cp| try out_w.print("    config: {s}\n", .{cp});
    try out_w.flush();
    return 0;
}

fn cmdServe(init: std.process.Init, cli: Cli, out_w: *Io.Writer, err_w: *Io.Writer) !u8 {
    server.run(init, cli.root, cli.config, cli.host, cli.port, cli.watch, out_w, err_w) catch |e| {
        if (e == error.InvalidConfig or e == error.ConfigNotFound or e == error.ContentDirNotFound) {
            try err_w.print("error: serve failed: {s}\n", .{@errorName(e)});
        }
        return 1;
    };
    return 0;
}

fn cmdClean(init: std.process.Init, cli: Cli, out_w: *Io.Writer, err_w: *Io.Writer) !u8 {
    const removed = builder.cleanSite(init.io, init.gpa, cli.root) catch |e| {
        try err_w.print("error: clean failed: {s}\n", .{@errorName(e)});
        return 1;
    };
    if (removed) {
        try out_w.print("[*] Removed output directory under {s}\n", .{cli.root});
    } else {
        try out_w.writeAll("[*] Nothing to clean\n");
    }
    try out_w.flush();
    return 0;
}

fn cmdInit(init: std.process.Init, cli: Cli, out_w: *Io.Writer, err_w: *Io.Writer) !u8 {
    const path = cli.positional orelse ".";
    builder.initSite(init.io, init.gpa, .{ .path = path, .force = cli.force }) catch |e| {
        if (e == error.TargetNotEmpty) {
            try err_w.print("error: '{s}' is not empty. Use --force to scaffold anyway.\n", .{path});
        } else {
            try err_w.print("error: init failed: {s}\n", .{@errorName(e)});
        }
        return 1;
    };
    try out_w.print("[*] Initialized Ducktown site in {s}\n", .{path});
    try out_w.writeAll("    next: cd into the folder, then run `ducktown build` or `ducktown serve`\n");
    try out_w.flush();
    return 0;
}

fn cmdNew(init: std.process.Init, cli: Cli, out_w: *Io.Writer, err_w: *Io.Writer) !u8 {
    const name = cli.positional orelse return fail(err_w, "new requires a page title", .{});
    const rel = builder.newPage(init.io, init.gpa, cli.root, name, cli.force, cli.config) catch |e| {
        if (e == error.PageExists) {
            try err_w.print("error: page already exists (use --force to overwrite)\n", .{});
        } else {
            try err_w.print("error: new failed: {s}\n", .{@errorName(e)});
        }
        return 1;
    };
    try out_w.print("[*] Created {s}\n", .{rel});
    try out_w.flush();
    return 0;
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const io = init.io;
    var out_buf: [8192]u8 = undefined;
    var out_writer: Io.File.Writer = .init(.stdout(), io, &out_buf);
    var err_buf: [4096]u8 = undefined;
    var err_writer: Io.File.Writer = .init(.stderr(), io, &err_buf);
    const out = &out_writer.interface;
    const err_w = &err_writer.interface;

    var code: u8 = 0;
    const args = init.minimal.args.toSlice(allocator) catch |e| {
        try err_w.print("error: {s}\n", .{@errorName(e)});
        err_w.flush() catch {};
        std.process.exit(1);
    };
    const parsed = parseCli(allocator, args, err_w) catch |e| {
        try err_w.print("error: {s}\n", .{@errorName(e)});
        err_w.flush() catch {};
        std.process.exit(1);
    };
    switch (parsed) {
        .exit => |c| {
            out.flush() catch {};
            err_w.flush() catch {};
            std.process.exit(c);
        },
        .ok => |cli| {
            if (cli.help or cli.command == null) {
                try printHelp(out);
            } else if (cli.version or eql(cli.command.?, "version")) {
                try out.print("ducktown {s} (zig)\n", .{version});
            } else if (eql(cli.command.?, "build")) {
                code = cmdBuild(init, cli, out, err_w) catch |e| blk: {
                    try err_w.print("error: {s}\n", .{@errorName(e)});
                    break :blk 1;
                };
            } else if (eql(cli.command.?, "serve")) {
                code = cmdServe(init, cli, out, err_w) catch |e| blk: {
                    try err_w.print("error: {s}\n", .{@errorName(e)});
                    break :blk 1;
                };
            } else if (eql(cli.command.?, "clean")) {
                code = cmdClean(init, cli, out, err_w) catch |e| blk: {
                    try err_w.print("error: {s}\n", .{@errorName(e)});
                    break :blk 1;
                };
            } else if (eql(cli.command.?, "init")) {
                code = cmdInit(init, cli, out, err_w) catch |e| blk: {
                    try err_w.print("error: {s}\n", .{@errorName(e)});
                    break :blk 1;
                };
            } else if (eql(cli.command.?, "new")) {
                code = cmdNew(init, cli, out, err_w) catch |e| blk: {
                    try err_w.print("error: {s}\n", .{@errorName(e)});
                    break :blk 1;
                };
            } else if (eql(cli.command.?, "help") or eql(cli.command.?, "--help")) {
                try printHelp(out);
            } else {
                try err_w.print("error: unknown command '{s}' (try: ducktown help)\n", .{cli.command.?});
                code = 2;
            }
        },
    }
    out.flush() catch {};
    err_w.flush() catch {};
    if (code != 0) std.process.exit(code);
}
