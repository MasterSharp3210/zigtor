const std = @import("std");

const ENABLE_VIRTUAL_TERMINAL_INPUT = 0x0200;

extern "kernel32" fn GetStdHandle(nStdHandle: i32) callconv(.c) ?*anyopaque;
extern "kernel32" fn GetConsoleMode(handle: ?*anyopaque, mode: *u32) callconv(.c) i32;
extern "kernel32" fn SetConsoleMode(handle: ?*anyopaque, mode: u32) callconv(.c) i32;

pub const Console = struct {
    input_handle: ?*anyopaque,
    previous_input_mode: u32,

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

        return .{
            .input_handle = input_handle,
            .previous_input_mode = previous_input_mode,
        };
    }

    pub fn deinit(self: *Console) void {
        _ = SetConsoleMode(self.input_handle, self.previous_input_mode);
    }
};
