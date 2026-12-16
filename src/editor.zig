const std = @import("std");
pub const clipboard = @import("clipboard.zig");

pub const Mode = enum { normal, find, confirm_quit, save_as };

pub const Editor = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    path: []const u8,
    owned_path: ?[]u8,
    text: []u8,
    cursor: usize,
    anchor: ?usize,
    undo: std.ArrayList([]u8),
    redo: std.ArrayList([]u8),
    mode: Mode,
    find_text: std.ArrayList(u8),
    save_as_text: std.ArrayList(u8),
    status: []const u8,
    modified: bool,
    is_new_file: bool,
    scroll_top: usize,
    viewport_height: usize,

    pub fn init(allocator: std.mem.Allocator, io: std.Io, path: []const u8, text: []u8, is_new_file: bool) Editor {
        return .{
            .allocator = allocator,
            .io = io,
            .path = path,
            .owned_path = null,
            .text = text,
            .cursor = 0,
            .anchor = null,
            .undo = .empty,
            .redo = .empty,
            .mode = .normal,
            .find_text = .empty,
            .save_as_text = .empty,
            .status = "",
            .modified = false,
            .is_new_file = is_new_file,
            .scroll_top = 0,
            .viewport_height = 20,
        };
    }

    pub fn deinit(self: *Editor) void {
        for (self.undo.items) |item| self.allocator.free(item);
        for (self.redo.items) |item| self.allocator.free(item);
        self.undo.deinit(self.allocator);
        self.redo.deinit(self.allocator);
        self.find_text.deinit(self.allocator);
        self.save_as_text.deinit(self.allocator);
        if (self.owned_path) |path| self.allocator.free(path);
        self.allocator.free(self.text);
    }

    pub fn save(self: *Editor) bool {
        std.Io.Dir.cwd().writeFile(self.io, .{
            .sub_path = self.path,
            .data = self.text,
        }) catch |err| {
            self.status = @errorName(err);
            return false;
        };
        self.status = "Saved";
        self.modified = false;
        self.is_new_file = false;
        return true;
    }

    fn setPath(self: *Editor, path: []const u8) !void {
        const copy = try self.allocator.dupe(u8, path);
        if (self.owned_path) |old_path| self.allocator.free(old_path);
        self.owned_path = copy;
        self.path = copy;
    }

    fn snapshot(self: *Editor) void {
        const copy = self.allocator.dupe(u8, self.text) catch return;
        self.undo.append(self.allocator, copy) catch {
            self.allocator.free(copy);
            return;
        };
        for (self.redo.items) |item| self.allocator.free(item);
        self.redo.clearRetainingCapacity();
        self.modified = true;
    }

    fn undoOnce(self: *Editor) void {
        if (self.undo.items.len == 0) {
            self.status = "Nothing to undo";
            return;
        }
        const redo_copy = self.allocator.dupe(u8, self.text) catch return;
        self.redo.append(self.allocator, redo_copy) catch {
            self.allocator.free(redo_copy);
            return;
        };
        const old = self.undo.pop().?;
        self.replaceText(old);
        self.status = "Undone";
    }

    fn redoOnce(self: *Editor) void {
        if (self.redo.items.len == 0) {
            self.status = "Nothing to redo";
            return;
        }
        const undo_copy = self.allocator.dupe(u8, self.text) catch return;
        self.undo.append(self.allocator, undo_copy) catch {
            self.allocator.free(undo_copy);
            return;
        };
        const next = self.redo.pop().?;
        self.replaceText(next);
        self.status = "Redone";
    }

    fn replaceText(self: *Editor, text: []u8) void {
        self.allocator.free(self.text);
        self.text = text;
        if (self.cursor > self.text.len) self.cursor = self.text.len;
        self.anchor = null;
    }

    fn selectionBounds(self: *Editor) ?struct { start: usize, end: usize } {
        const anchor = self.anchor orelse return null;
        if (anchor == self.cursor) return null;
        return .{
            .start = @min(anchor, self.cursor),
            .end = @max(anchor, self.cursor),
        };
    }

    fn clearSelection(self: *Editor) void {
        if (self.selectionBounds()) |bounds| {
            self.snapshot();
            const replacement = self.allocator.alloc(u8, self.text.len - (bounds.end - bounds.start)) catch return;
            std.mem.copyForwards(u8, replacement[0..bounds.start], self.text[0..bounds.start]);
            std.mem.copyForwards(u8, replacement[bounds.start..], self.text[bounds.end..]);
            self.allocator.free(self.text);
            self.text = replacement;
            self.cursor = bounds.start;
            self.anchor = null;
        }
    }

    pub fn insert(self: *Editor, byte: u8) void {
        self.clearSelection();
        self.snapshot();
        const replacement = self.allocator.alloc(u8, self.text.len + 1) catch return;
        std.mem.copyForwards(u8, replacement[0..self.cursor], self.text[0..self.cursor]);
        replacement[self.cursor] = byte;
        std.mem.copyForwards(u8, replacement[self.cursor + 1 ..], self.text[self.cursor..]);
        self.allocator.free(self.text);
        self.text = replacement;
        self.cursor += 1;
    }

    pub fn insertText(self: *Editor, text: []const u8) void {
        if (text.len == 0) return;
        self.clearSelection();
        self.snapshot();
        const replacement = self.allocator.alloc(u8, self.text.len + text.len) catch return;
        std.mem.copyForwards(u8, replacement[0..self.cursor], self.text[0..self.cursor]);
        std.mem.copyForwards(u8, replacement[self.cursor..][0..text.len], text);
        std.mem.copyForwards(u8, replacement[self.cursor + text.len ..], self.text[self.cursor..]);
        self.allocator.free(self.text);
        self.text = replacement;
        self.cursor += text.len;
    }

    pub fn backspace(self: *Editor) void {
        if (self.selectionBounds() != null) {
            self.clearSelection();
            return;
        }
        if (self.cursor == 0) return;
        self.snapshot();
        const replacement = self.allocator.alloc(u8, self.text.len - 1) catch return;
        std.mem.copyForwards(u8, replacement[0 .. self.cursor - 1], self.text[0 .. self.cursor - 1]);
        std.mem.copyForwards(u8, replacement[self.cursor - 1 ..], self.text[self.cursor..]);
        self.allocator.free(self.text);
        self.text = replacement;
        self.cursor -= 1;
    }

    pub fn deleteChar(self: *Editor) void {
        if (self.selectionBounds() != null) {
            self.clearSelection();
            return;
        }
        if (self.cursor >= self.text.len) return;
        self.snapshot();
        const replacement = self.allocator.alloc(u8, self.text.len - 1) catch return;
        std.mem.copyForwards(u8, replacement[0..self.cursor], self.text[0..self.cursor]);
        std.mem.copyForwards(u8, replacement[self.cursor..], self.text[self.cursor + 1 ..]);
        self.allocator.free(self.text);
        self.text = replacement;
    }

    pub fn moveHorizontal(self: *Editor, delta: isize, select: bool) void {
        if (!select) self.anchor = null;
        if (select and self.anchor == null) self.anchor = self.cursor;
        if (delta < 0) {
            if (self.cursor > 0) self.cursor -= 1;
        } else if (self.cursor < self.text.len) {
            self.cursor += 1;
        }
    }

    pub fn moveVertical(self: *Editor, delta: isize, select: bool) void {
        if (!select) self.anchor = null;
        if (select and self.anchor == null) self.anchor = self.cursor;

        var column: usize = 0;
        var line_start: usize = 0;
        for (self.text[0..self.cursor], 0..) |byte, index| {
            if (byte == '\n') {
                line_start = index + 1;
                column = 0;
            } else {
                column += 1;
            }
        }

        if (delta < 0) {
            if (line_start == 0) return;
            var previous_start: usize = 0;
            var i: usize = 0;
            while (i < line_start - 1) : (i += 1) {
                if (self.text[i] == '\n') previous_start = i + 1;
            }
            self.cursor = previous_start + @min(column, lineLength(self.text, previous_start));
        } else {
            var next_newline = self.cursor;
            while (next_newline < self.text.len and self.text[next_newline] != '\n') : (next_newline += 1) {}
            if (next_newline >= self.text.len) return;
            const next_start = next_newline + 1;
            self.cursor = next_start + @min(column, lineLength(self.text, next_start));
        }
    }

    pub fn movePage(self: *Editor, delta: isize, select: bool) void {
        if (!select) self.anchor = null;
        if (select and self.anchor == null) self.anchor = self.cursor;

        var remaining = self.viewport_height;
        while (remaining > 0) : (remaining -= 1) {
            self.moveVertical(delta, select);
        }
    }

    pub fn moveWord(self: *Editor, left: bool) void {
        self.anchor = null;
        if (left) {
            if (self.cursor == 0) return;
            var index = self.cursor - 1;
            while (index > 0 and self.text[index - 1] != ' ') : (index -= 1) {}
            self.cursor = index;
        } else {
            var index = self.cursor;
            while (index < self.text.len and self.text[index] != ' ' and self.text[index] != '\n') : (index += 1) {}
            while (index < self.text.len and (self.text[index] == ' ' or self.text[index] == '\n')) : (index += 1) {}
            self.cursor = index;
        }
    }

    pub fn selectAll(self: *Editor) void {
        self.anchor = 0;
        self.cursor = self.text.len;
    }

    pub fn copySelection(self: *Editor) void {
        const bounds = self.selectionBounds() orelse {
            self.status = "Select text with Shift + arrows";
            return;
        };
        clipboard.setText(self.text[bounds.start..bounds.end]) catch {
            self.status = "Clipboard unavailable";
            return;
        };
        self.status = "Copied";
    }

    pub fn cutSelection(self: *Editor) void {
        if (self.selectionBounds() == null) {
            self.status = "Select text with Shift + arrows";
            return;
        }
        self.copySelection();
        self.clearSelection();
    }

    pub fn pasteClipboard(self: *Editor) void {
        const text = clipboard.getText(self.allocator) catch {
            self.status = "Clipboard unavailable";
            return;
        };
        defer self.allocator.free(text);
        self.insertText(text);
        self.status = "Pasted";
    }

    pub fn findNext(self: *Editor) void {
        if (self.find_text.items.len == 0) return;
        const start = self.cursor;
        if (std.mem.indexOf(u8, self.text[start..], self.find_text.items)) |offset| {
            const match_start = start + offset;
            self.anchor = match_start;
            self.cursor = match_start + self.find_text.items.len;
            self.status = "Found";
        } else {
            if (std.mem.indexOf(u8, self.text, self.find_text.items)) |offset| {
                self.anchor = offset;
                self.cursor = offset + self.find_text.items.len;
                self.status = "Wrapped to start";
            } else {
                self.status = "No results";
            }
        }
    }

    pub fn handleInput(self: *Editor, input: *std.Io.Reader, byte: u8) !bool {
        if (self.mode == .find) {
            if (byte == 27) {
                self.mode = .normal;
            } else if (byte == '\r' or byte == '\n') {
                self.findNext();
                self.mode = .normal;
            } else if (byte == 127 or byte == 8) {
                if (self.find_text.items.len > 0) _ = self.find_text.pop();
            } else {
                try self.find_text.append(self.allocator, byte);
            }
            return false;
        }

        if (self.mode == .confirm_quit) {
            switch (byte) {
                'y', 'Y' => {
                    if (self.is_new_file) {
                        self.save_as_text.clearRetainingCapacity();
                        self.save_as_text.appendSlice(self.allocator, self.path) catch {
                            self.status = "Out of memory";
                            return false;
                        };
                        self.mode = .save_as;
                    } else if (self.save()) {
                        return true;
                    } else {
                        self.mode = .normal;
                    }
                },
                'n', 'N' => return true,
                27 => self.mode = .normal,
                else => {},
            }
            return false;
        }

        if (self.mode == .save_as) {
            switch (byte) {
                27 => {
                    self.mode = .normal;
                    self.status = "Save cancelled";
                },
                8, 127 => {
                    if (self.save_as_text.items.len > 0) _ = self.save_as_text.pop();
                },
                10, 13 => {
                    if (self.save_as_text.items.len == 0) {
                        self.status = "Enter a file name";
                        return false;
                    }
                    self.setPath(self.save_as_text.items) catch {
                        self.status = "Out of memory";
                        return false;
                    };
                    if (self.save()) return true;
                },
                else => {
                    if (byte >= 32 and byte != 127) {
                        self.save_as_text.append(self.allocator, byte) catch {
                            self.status = "Out of memory";
                        };
                    }
                },
            }
            return false;
        }

        if (byte == 27) {
            const second = input.takeByte() catch return false;
            if (second != '[') return false;
            const third = input.takeByte() catch return false;
            var final_byte = third;
            var is_shift = false;
            var is_control = false;

            if (third >= '0' and third <= '9') {
                var next = input.takeByte() catch return false;
                while (next < 0x40 or next > 0x7e) {
                    if (next == '2') is_shift = true;
                    if (next == '5') is_control = true;
                    next = input.takeByte() catch return false;
                }
                final_byte = next;
            }

            if (final_byte == 'A') self.moveVertical(-1, is_shift);
            if (final_byte == 'B') self.moveVertical(1, is_shift);
            if (final_byte == 'C') {
                if (is_control) self.moveWord(false) else self.moveHorizontal(1, is_shift);
            }
            if (final_byte == 'D') {
                if (is_control) self.moveWord(true) else self.moveHorizontal(-1, is_shift);
            }
            if (final_byte == 'H') {
                if (!is_shift) self.anchor = null;
                self.cursor = 0;
            }
            if (final_byte == 'F') {
                if (!is_shift) self.anchor = null;
                self.cursor = self.text.len;
            }
            if (final_byte == '~' and third == '5') self.movePage(-1, is_shift);
            if (final_byte == '~' and third == '6') self.movePage(1, is_shift);
            if (third == '3') self.deleteChar();
        } else if (byte >= 32 and byte != 127) {
            self.insert(byte);
        } else {
            switch (byte) {
                1 => self.selectAll(),
                3 => self.copySelection(),
                6 => {
                    self.find_text.clearRetainingCapacity();
                    self.status = "";
                    self.mode = .find;
                },
                8, 127 => self.backspace(),
                13, 10 => self.insert('\n'),
                9 => self.insertText("    "),
                19 => _ = self.save(),
                24 => self.cutSelection(),
                22 => self.pasteClipboard(),
                25 => self.redoOnce(),
                26 => self.undoOnce(),
                17 => {
                    if (self.modified or self.is_new_file) {
                        self.status = "";
                        self.mode = .confirm_quit;
                    } else {
                        return true;
                    }
                },
                else => {},
            }
        }
        return false;
    }

    pub fn quit(_: *Editor) void {
        std.debug.print("\x1b[0m\x1b[?1049l", .{});
    }

    pub fn setViewportSize(self: *Editor, rows: usize) void {
        self.viewport_height = if (rows > 4) rows - 4 else 1;
    }

    fn ensureCursorVisible(self: *Editor) void {
        const cursor_line = countBefore(self.text, self.cursor, '\n');
        if (cursor_line < self.scroll_top) {
            self.scroll_top = cursor_line;
        } else if (cursor_line >= self.scroll_top + self.viewport_height) {
            self.scroll_top = cursor_line - self.viewport_height + 1;
        }
    }

    pub fn render(self: *Editor) void {
        self.ensureCursorVisible();
        std.debug.print("\x1b[?1049h\x1b[H\x1b[48;2;48;48;48m\x1b[2J\x1b[38;2;230;230;230m", .{});
        std.debug.print(" Zigtor  {s}{s}\x1b[K\n", .{ self.path, if (self.modified) "  [modified]" else "" });
        std.debug.print("\x1b[48;2;70;70;70m\x1b[38;2;220;220;220m {c:-<78}\x1b[0m\x1b[48;2;48;48;48m\n", .{'-'});

        var line_number: usize = 1;
        var line_start: usize = 0;
        var rendered_lines: usize = 0;
        while (line_number <= self.scroll_top) {
            if (line_start >= self.text.len) break;
            const line_end = lineStartAfter(self.text, line_start);
            line_start = if (line_end < self.text.len) line_end else self.text.len;
            line_number += 1;
        }

        line_number = self.scroll_top + 1;
        while (rendered_lines < self.viewport_height and line_start <= self.text.len) {
            var line_end = lineStartAfter(self.text, line_start);
            if (line_end > line_start and self.text[line_end - 1] == '\n') line_end -= 1;
            std.debug.print("\x1b[38;2;150;150;150m{d:>4}\x1b[38;2;230;230;230m ", .{line_number});
            std.debug.print("{s}\x1b[K\n", .{self.text[line_start..line_end]});
            rendered_lines += 1;
            line_number += 1;
            if (line_end >= self.text.len) break;
            line_start = line_end + 1;
        }

        std.debug.print("\x1b[48;2;70;70;70m\x1b[38;2;255;255;255m", .{});
        switch (self.mode) {
            .find => std.debug.print(" Find: {s}\x1b[K", .{self.find_text.items}),
            .confirm_quit => std.debug.print(" Save changes? (y)es / (n)o / Esc cancel\x1b[K", .{}),
            .save_as => std.debug.print(" Save as: {s}  Enter save / Esc cancel\x1b[K", .{self.save_as_text.items}),
            .normal => std.debug.print(" Ctrl+S save  Ctrl+F find  Ctrl+Z undo  Ctrl+Y redo  Ctrl+C copy  Ctrl+X cut  Ctrl+V paste  Ctrl+Q quit", .{}),
        }
        std.debug.print("\x1b[0m\x1b[48;2;48;48;48m", .{});
        if (self.status.len != 0) std.debug.print("\n {s}\x1b[K", .{self.status});

        const cursor_line = countBefore(self.text, self.cursor, '\n');
        const cursor_row = cursor_line - self.scroll_top + 3;
        var cursor_column: usize = 1;
        var i = self.cursor;
        while (i > 0 and self.text[i - 1] != '\n') : (i -= 1) cursor_column += 1;
        if (self.mode == .save_as) {
            std.debug.print("\x1b[{d};{d}H", .{ self.viewport_height + 3, 11 + self.save_as_text.items.len });
        } else {
            std.debug.print("\x1b[{d};{d}H", .{cursor_row, cursor_column + 5});
        }
    }
};

fn lineLength(text: []const u8, start: usize) usize {
    var end = start;
    while (end < text.len and text[end] != '\n') : (end += 1) {}
    return end - start;
}

fn lineStartAfter(text: []const u8, start: usize) usize {
    if (start >= text.len) return text.len;
    var end = start;
    while (end < text.len and text[end] != '\n') : (end += 1) {}
    if (end < text.len) end += 1;
    return end;
}

fn countBefore(text: []const u8, end: usize, target: u8) usize {
    var count: usize = 0;
    var i: usize = 0;
    while (i < end and i < text.len) : (i += 1) {
        if (text[i] == target) count += 1;
    }
    return count;
}

test "undo and redo transfer snapshot ownership" {
    const allocator = std.testing.allocator;
    var editor = Editor.init(allocator, undefined, "", try allocator.dupe(u8, "a"), false);
    defer editor.deinit();
    editor.cursor = editor.text.len;

    editor.insertText("b");
    editor.undoOnce();
    try std.testing.expectEqualStrings("a", editor.text);

    editor.redoOnce();
    try std.testing.expectEqualStrings("ab", editor.text);
}

test "quitting a new file asks for a save title" {
    const allocator = std.testing.allocator;
    var editor = Editor.init(allocator, undefined, "draft.txt", try allocator.dupe(u8, ""), true);
    defer editor.deinit();

    try std.testing.expect(!(try editor.handleInput(undefined, 17)));
    try std.testing.expectEqual(Mode.confirm_quit, editor.mode);

    try std.testing.expect(!(try editor.handleInput(undefined, 'y')));
    try std.testing.expectEqual(Mode.save_as, editor.mode);
    try std.testing.expectEqualStrings("draft.txt", editor.save_as_text.items);

    try std.testing.expect(!(try editor.handleInput(undefined, 27)));
    try std.testing.expectEqual(Mode.normal, editor.mode);
    try std.testing.expect(editor.is_new_file);
}

test "quitting modified content can discard changes" {
    const allocator = std.testing.allocator;
    var editor = Editor.init(allocator, undefined, "existing.txt", try allocator.dupe(u8, "text"), false);
    defer editor.deinit();
    editor.modified = true;

    try std.testing.expect(!(try editor.handleInput(undefined, 17)));
    try std.testing.expectEqual(Mode.confirm_quit, editor.mode);
    try std.testing.expect(try editor.handleInput(undefined, 'n'));
}
