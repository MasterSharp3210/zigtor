const std = @import("std");

const ENABLE_VIRTUAL_TERMINAL_INPUT = 0x0200;

extern "kernel32" fn GetStdHandle(nStdHandle: i32) callconv(.c) ?*anyopaque;
extern "kernel32" fn GetConsoleMode(handle: ?*anyopaque, mode: *u32) callconv(.c) i32;
extern "kernel32" fn SetConsoleMode(handle: ?*anyopaque, mode: u32) callconv(.c) i32;

const COORD = extern struct { x: i16, y: i16 };
const SMALL_RECT = extern struct { left: i16, top: i16, right: i16, bottom: i16 };
const CONSOLE_SCREEN_BUFFER_INFO = extern struct {
    size: COORD,
    cursor_position: COORD,
    attributes: u16,
    window: SMALL_RECT,
    maximum_window_size: COORD,
};
extern "kernel32" fn GetConsoleScreenBufferInfo(handle: ?*anyopaque, info: *CONSOLE_SCREEN_BUFFER_INFO) callconv(.c) i32;

pub const Console = struct {
    input_handle: ?*anyopaque,
    previous_input_mode: u32,
    rows: usize,
    columns: usize,

    pub fn init() !Console {
        const input_handle = GetStdHandle(-10);
        const output_handle = GetStdHandle(-11);

        var previous_input_mode: u32 = 0;
        if (GetConsoleMode(input_handle, &previous_input_mode) == 0) {
            return error.ConsoleUnavailable;
        }
        if (SetConsoleMode(input_handle, ENABLE_VIRTUAL_TERMINAL_INPUT) == 0) {
            return error.ConsoleUnavailable;
        }
        _ = SetConsoleMode(output_handle, 0x0007);

        var console_info: CONSOLE_SCREEN_BUFFER_INFO = undefined;
        var rows: usize = 24;
        var columns: usize = 80;
        if (GetConsoleScreenBufferInfo(output_handle, &console_info) != 0) {
            rows = @intCast(@as(i32, console_info.window.bottom) - @as(i32, console_info.window.top) + 1);
            columns = @intCast(@as(i32, console_info.window.right) - @as(i32, console_info.window.left) + 1);
        }

        return .{
            .input_handle = input_handle,
            .previous_input_mode = previous_input_mode,
            .rows = rows,
            .columns = columns,
        };
    }

    pub fn deinit(self: *Console) void {
        _ = SetConsoleMode(self.input_handle, self.previous_input_mode);
    }
};
