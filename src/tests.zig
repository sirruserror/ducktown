const std = @import("std");

test {
    _ = @import("frontmatter.zig");
    _ = @import("highlight.zig");
    _ = @import("config.zig");
    _ = @import("markdown.zig");
    _ = @import("template.zig");
    _ = @import("builder.zig");
}
