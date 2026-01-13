//! Terminal emulation wrapper
//!
//! This module wraps libghostty-vt for terminal emulation.
//! Currently a stub - will be replaced with actual ghostty-vt integration.

const std = @import("std");

/// Terminal cell with character and attributes
pub const Cell = struct {
    codepoint: u32 = ' ',
    fg_color: u32 = 0xFFFFFFFF, // White
    bg_color: u32 = 0x000000FF, // Black
    flags: CellFlags = .{},

    pub const CellFlags = packed struct {
        bold: bool = false,
        italic: bool = false,
        underline: bool = false,
        strikethrough: bool = false,
        blink: bool = false,
        inverse: bool = false,
        invisible: bool = false,
        _padding: u1 = 0,
    };
};

/// Terminal state
pub const Terminal = struct {
    allocator: std.mem.Allocator,
    cols: usize,
    rows: usize,
    cursor_x: usize = 0,
    cursor_y: usize = 0,
    cells: []Cell,

    // TODO: Replace with libghostty-vt Terminal
    // ghostty_terminal: ?*ghostty.Terminal = null,

    pub fn init(allocator: std.mem.Allocator, cols: usize, rows: usize) !*Terminal {
        const self = try allocator.create(Terminal);
        errdefer allocator.destroy(self);

        const cells = try allocator.alloc(Cell, cols * rows);
        @memset(cells, Cell{});

        self.* = .{
            .allocator = allocator,
            .cols = cols,
            .rows = rows,
            .cells = cells,
        };

        return self;
    }

    pub fn deinit(self: *Terminal) void {
        self.allocator.free(self.cells);
        self.allocator.destroy(self);
    }

    /// Write data from PTY to terminal (VT sequence parsing)
    pub fn write(self: *Terminal, data: []const u8) void {
        // TODO: Replace with libghostty-vt write
        // For now, simple echo for testing
        for (data) |byte| {
            if (byte == '\n') {
                self.cursor_x = 0;
                self.cursor_y += 1;
                if (self.cursor_y >= self.rows) {
                    self.scroll();
                    self.cursor_y = self.rows - 1;
                }
            } else if (byte == '\r') {
                self.cursor_x = 0;
            } else if (byte >= 0x20 and byte < 0x7F) {
                self.setCell(self.cursor_x, self.cursor_y, .{ .codepoint = byte });
                self.cursor_x += 1;
                if (self.cursor_x >= self.cols) {
                    self.cursor_x = 0;
                    self.cursor_y += 1;
                    if (self.cursor_y >= self.rows) {
                        self.scroll();
                        self.cursor_y = self.rows - 1;
                    }
                }
            }
            // TODO: Handle escape sequences via libghostty-vt
        }
    }

    /// Resize terminal
    pub fn resize(self: *Terminal, cols: usize, rows: usize) void {
        // TODO: Implement proper resize with content preservation
        const new_cells = self.allocator.alloc(Cell, cols * rows) catch return;
        @memset(new_cells, Cell{});

        // Copy existing content
        const min_cols = @min(self.cols, cols);
        const min_rows = @min(self.rows, rows);
        for (0..min_rows) |y| {
            for (0..min_cols) |x| {
                new_cells[y * cols + x] = self.cells[y * self.cols + x];
            }
        }

        self.allocator.free(self.cells);
        self.cells = new_cells;
        self.cols = cols;
        self.rows = rows;

        // Clamp cursor
        if (self.cursor_x >= cols) self.cursor_x = cols - 1;
        if (self.cursor_y >= rows) self.cursor_y = rows - 1;
    }

    /// Get cell at position
    pub fn getCell(self: *const Terminal, x: usize, y: usize) Cell {
        if (x >= self.cols or y >= self.rows) return Cell{};
        return self.cells[y * self.cols + x];
    }

    /// Set cell at position
    pub fn setCell(self: *Terminal, x: usize, y: usize, cell: Cell) void {
        if (x >= self.cols or y >= self.rows) return;
        self.cells[y * self.cols + x] = cell;
    }

    /// Scroll content up by one line
    fn scroll(self: *Terminal) void {
        // Move all lines up
        const line_size = self.cols;
        for (1..self.rows) |y| {
            const dst_start = (y - 1) * line_size;
            const src_start = y * line_size;
            @memcpy(
                self.cells[dst_start..][0..line_size],
                self.cells[src_start..][0..line_size],
            );
        }
        // Clear last line
        const last_line_start = (self.rows - 1) * line_size;
        @memset(self.cells[last_line_start..][0..line_size], Cell{});
    }
};

// ============================================================================
// Tests
// ============================================================================

test "terminal init" {
    const term = try Terminal.init(std.testing.allocator, 80, 24);
    defer term.deinit();

    try std.testing.expectEqual(@as(usize, 80), term.cols);
    try std.testing.expectEqual(@as(usize, 24), term.rows);
    try std.testing.expectEqual(@as(usize, 0), term.cursor_x);
    try std.testing.expectEqual(@as(usize, 0), term.cursor_y);
}

test "terminal write" {
    const term = try Terminal.init(std.testing.allocator, 80, 24);
    defer term.deinit();

    term.write("Hello");

    try std.testing.expectEqual(@as(u32, 'H'), term.getCell(0, 0).codepoint);
    try std.testing.expectEqual(@as(u32, 'e'), term.getCell(1, 0).codepoint);
    try std.testing.expectEqual(@as(u32, 'l'), term.getCell(2, 0).codepoint);
    try std.testing.expectEqual(@as(u32, 'l'), term.getCell(3, 0).codepoint);
    try std.testing.expectEqual(@as(u32, 'o'), term.getCell(4, 0).codepoint);
    try std.testing.expectEqual(@as(usize, 5), term.cursor_x);
}

test "terminal newline" {
    const term = try Terminal.init(std.testing.allocator, 80, 24);
    defer term.deinit();

    term.write("Line1\nLine2");

    try std.testing.expectEqual(@as(u32, 'L'), term.getCell(0, 0).codepoint);
    try std.testing.expectEqual(@as(u32, 'L'), term.getCell(0, 1).codepoint);
    try std.testing.expectEqual(@as(usize, 1), term.cursor_y);
}
