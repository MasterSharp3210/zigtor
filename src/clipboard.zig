const std = @import("std");

extern "user32" fn OpenClipboard(window: ?*anyopaque) callconv(.c) i32;
extern "user32" fn CloseClipboard() callconv(.c) i32;
extern "user32" fn EmptyClipboard() callconv(.c) i32;
extern "user32" fn GetClipboardData(format: u32) callconv(.c) ?*anyopaque;
extern "user32" fn SetClipboardData(format: u32, data: ?*anyopaque) callconv(.c) ?*anyopaque;
extern "kernel32" fn GlobalAlloc(flags: u32, bytes: usize) callconv(.c) ?*anyopaque;
extern "kernel32" fn GlobalLock(memory: ?*anyopaque) callconv(.c) ?*anyopaque;
extern "kernel32" fn GlobalUnlock(memory: ?*anyopaque) callconv(.c) i32;

pub fn setText(text: []const u8) !void {
    if (OpenClipboard(null) == 0) return error.ClipboardUnavailable;
    defer _ = CloseClipboard();
    if (EmptyClipboard() == 0) return error.ClipboardUnavailable;

    const bytes = (text.len + 1) * 2;
    const memory = GlobalAlloc(0x0002, bytes) orelse return error.ClipboardUnavailable;
    const locked = GlobalLock(memory) orelse return error.ClipboardUnavailable;
    const utf16: [*]u16 = @ptrCast(@alignCast(locked));

    var i: usize = 0;
    while (i < text.len) : (i += 1) utf16[i] = text[i];
    utf16[text.len] = 0;
    _ = GlobalUnlock(memory);

    if (SetClipboardData(13, memory) == null) return error.ClipboardUnavailable;
}

pub fn getText(allocator: std.mem.Allocator) ![]u8 {
    if (OpenClipboard(null) == 0) return error.ClipboardUnavailable;
    defer _ = CloseClipboard();
    const memory = GetClipboardData(13) orelse return error.ClipboardUnavailable;
    const locked = GlobalLock(memory) orelse return error.ClipboardUnavailable;
    defer _ = GlobalUnlock(memory);
    const utf16: [*:0]const u16 = @ptrCast(@alignCast(locked));

    var length: usize = 0;
    while (utf16[length] != 0) : (length += 1) {}
    const text = try allocator.alloc(u8, length);
    for (utf16[0..length], 0..) |char, index| {
        text[index] = if (char < 128) @intCast(char) else '?';
    }
    return text;
}
