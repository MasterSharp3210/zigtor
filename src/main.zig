const std = @import("std");
const editor = @import("editor.zig");
const terminal = @import("terminal.zig");

const EditorError = error{MissingFileName};

fn readFile(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .unlimited);
}

pub fn main(init: std.process.Init) !void {
    var debug_allocator: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_allocator.deinit();
    const allocator = debug_allocator.allocator();

    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 2) {
        std.debug.print("Usage: zigtor <file-name>\n", .{});
        return;
    }

    const path = args[1];
    var is_new_file = false;
    const text = readFile(init.io, allocator, path) catch |err| switch (err) {
        error.FileNotFound => blk: {
            is_new_file = true;
            break :blk try allocator.dupe(u8, "");
        },
        else => return err,
    };

    var zigtor = editor.Editor.init(allocator, init.io, path, text, is_new_file);
    defer zigtor.deinit();

    var console = try terminal.Console.init();
    defer console.deinit();

    zigtor.setViewportSize(console.rows);
    zigtor.render();

    var stdin_buffer: [4096]u8 = undefined;
    var reader = std.Io.File.stdin().reader(init.io, &stdin_buffer);

    while (true) {
        const byte = reader.interface.takeByte() catch break;
        if (zigtor.handleInput(&reader.interface, byte) catch break) break;
        zigtor.render();
    }

    zigtor.quit();
}

test "missing file name is represented by an error" {
    try std.testing.expectError(EditorError.MissingFileName, failWithoutFileName());
}

fn failWithoutFileName() !void {
    return EditorError.MissingFileName;
}
