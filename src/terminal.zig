//! Terminal emulation wrapper
//!
//! This module wraps libghostty-vt for terminal emulation.

const std = @import("std");
const ghostty = @import("ghostty-vt");

/// Cursor style enum (matches koda_cursor_style_t in header)
pub const CursorStyle = enum(u8) {
    block = 0,
    underline = 1,
    bar = 2,
    block_hollow = 3,
};

/// C-compatible cell (matches koda_cell_t in header)
pub const Cell = extern struct {
    codepoint: u32 = ' ',
    fg_color: u32 = 0xFFFFFFFF, // White RGBA
    bg_color: u32 = 0x000000FF, // Black RGBA
    flags: u8 = 0,

    // Flag bit positions (matching C header)
    pub const FLAG_BOLD: u8 = 1 << 0;
    pub const FLAG_ITALIC: u8 = 1 << 1;
    pub const FLAG_UNDERLINE: u8 = 1 << 2;
    pub const FLAG_STRIKETHROUGH: u8 = 1 << 3;
    pub const FLAG_BLINK: u8 = 1 << 4;
    pub const FLAG_INVERSE: u8 = 1 << 5;
    pub const FLAG_INVISIBLE: u8 = 1 << 6;
};

/// Terminal state wrapping ghostty-vt
pub const Terminal = struct {
    allocator: std.mem.Allocator,
    vt: ghostty.Terminal,
    /// VT stream for parsing escape sequences. Stored as field to maintain
    /// parser state across write() calls (important for partial sequences).
    vt_stream: VtStream,

    /// Type alias for the VT stream - extracted from Terminal.vtStream() return type
    const VtStream = @typeInfo(@TypeOf(ghostty.Terminal.vtStream)).@"fn".return_type.?;

    pub fn init(allocator: std.mem.Allocator, cols: usize, rows: usize) !*Terminal {
        const self = try allocator.create(Terminal);
        errdefer allocator.destroy(self);

        self.* = .{
            .allocator = allocator,
            .vt = try ghostty.Terminal.init(allocator, .{
                .cols = @intCast(cols),
                .rows = @intCast(rows),
            }),
            .vt_stream = undefined, // initialized below
        };

        // Create the VT stream for parsing escape sequences
        self.vt_stream = self.vt.vtStream();

        return self;
    }

    pub fn deinit(self: *Terminal) void {
        self.vt_stream.deinit();
        self.vt.deinit(self.allocator);
        self.allocator.destroy(self);
    }

    /// Write data from PTY to terminal (VT sequence parsing)
    pub fn write(self: *Terminal, data: []const u8) void {
        // Use the VT stream parser for proper escape sequence handling
        self.vt_stream.nextSlice(data) catch {};
    }

    /// Resize terminal
    pub fn resize(self: *Terminal, cols: usize, rows: usize) void {
        self.vt.resize(self.allocator, @intCast(cols), @intCast(rows)) catch {};
    }

    /// Get cell at position (respects viewport scrollback position)
    pub fn getCell(self: *const Terminal, x: usize, y: usize) Cell {
        const screen = self.vt.screens.active;

        // Get the pin for this position using viewport coordinates
        // This respects the current scroll position
        const pin = screen.pages.pin(.{ .viewport = .{
            .x = @intCast(x),
            .y = @intCast(y),
        } }) orelse return Cell{};

        // Get cells for this row
        const cells = pin.cells(.all);
        if (x >= cells.len) return Cell{};
        const page_cell = &cells[x];

        // Get style using pin's style method
        const style = pin.style(page_cell);

        return convertCell(page_cell, &style);
    }

    /// Get cursor X position
    pub fn getCursorX(self: *const Terminal) usize {
        return self.vt.screens.active.cursor.x;
    }

    /// Get cursor Y position
    pub fn getCursorY(self: *const Terminal) usize {
        return self.vt.screens.active.cursor.y;
    }

    /// Get number of columns
    pub fn getCols(self: *const Terminal) usize {
        return self.vt.cols;
    }

    /// Get number of rows
    pub fn getRows(self: *const Terminal) usize {
        return self.vt.rows;
    }

    /// Get cursor style
    pub fn getCursorStyle(self: *const Terminal) CursorStyle {
        const ghostty_style = self.vt.screens.active.cursor.cursor_style;
        return switch (ghostty_style) {
            .block => .block,
            .underline => .underline,
            .bar => .bar,
            .block_hollow => .block_hollow,
        };
    }

    /// Scroll the viewport by delta rows (positive = scroll up into history)
    pub fn scroll(self: *Terminal, delta: isize) void {
        self.vt.screens.active.scroll(.{ .delta_row = delta });
    }

    /// Scroll to top of scrollback history
    pub fn scrollToTop(self: *Terminal) void {
        self.vt.screens.active.scroll(.top);
    }

    /// Scroll to bottom (active area)
    pub fn scrollToBottom(self: *Terminal) void {
        self.vt.screens.active.scroll(.active);
    }

    /// Check if viewport is at the bottom (active area)
    pub fn isScrolledToBottom(self: *const Terminal) bool {
        return self.vt.screens.active.viewportIsBottom();
    }

    /// Start a selection at the given viewport coordinates
    pub fn startSelection(self: *Terminal, x: usize, y: usize) void {
        // Clear any existing selection
        self.vt.screens.active.clearSelection();

        // Get pin for this viewport position
        const pin = self.vt.screens.active.pages.pin(.{ .viewport = .{
            .x = @intCast(x),
            .y = @intCast(y),
        } }) orelse return;

        // Create selection starting and ending at same point
        const sel = ghostty.Selection.init(pin, pin, false);
        self.vt.screens.active.select(sel) catch {};
    }

    /// Update selection end point (for drag)
    pub fn updateSelection(self: *Terminal, x: usize, y: usize) void {
        // Need existing selection to update
        if (self.vt.screens.active.selection == null) return;

        // Get pin for new end position
        const end_pin = self.vt.screens.active.pages.pin(.{ .viewport = .{
            .x = @intCast(x),
            .y = @intCast(y),
        } }) orelse return;

        // Update selection end
        self.vt.screens.active.selection.?.endPtr().* = end_pin;
        self.vt.screens.active.dirty.selection = true;
    }

    /// Clear any active selection
    pub fn clearSelection(self: *Terminal) void {
        self.vt.screens.active.clearSelection();
    }

    /// Check if a cell at viewport coordinates is selected
    pub fn isCellSelected(self: *const Terminal, x: usize, y: usize) bool {
        const sel = self.vt.screens.active.selection orelse return false;

        // Get pin for this position
        const pin = self.vt.screens.active.pages.pin(.{ .viewport = .{
            .x = @intCast(x),
            .y = @intCast(y),
        } }) orelse return false;

        // Check if pin is within selection bounds
        return sel.contains(self.vt.screens.active, pin);
    }

    /// Get selected text (caller must free returned slice)
    pub fn getSelectedText(self: *Terminal) ?[]u8 {
        const sel = self.vt.screens.active.selection orelse return null;

        const text = self.vt.screens.active.selectionString(self.allocator, .{
            .sel = sel,
            .trim = true,
        }) catch return null;

        // Convert sentinel-terminated slice to regular slice for C API
        return @constCast(text[0..text.len]);
    }

    /// Check if there is an active selection
    pub fn hasSelection(self: *const Terminal) bool {
        return self.vt.screens.active.selection != null;
    }
};

/// Convert ghostty cell to our C-compatible Cell
fn convertCell(page_cell: *const ghostty.page.Cell, style: *const ghostty.Style) Cell {
    var cell = Cell{};

    // Extract codepoint based on content tag
    cell.codepoint = switch (page_cell.content_tag) {
        .codepoint, .codepoint_grapheme => page_cell.content.codepoint,
        .bg_color_palette, .bg_color_rgb => ' ',
    };

    // Convert foreground color
    cell.fg_color = switch (style.fg_color) {
        .none => 0xFFFFFFFF, // Default white
        .palette => |idx| paletteToRgba(idx),
        .rgb => |rgb| packRgba(rgb.r, rgb.g, rgb.b, 255),
    };

    // Convert background color
    cell.bg_color = switch (style.bg_color) {
        .none => 0x000000FF, // Default black
        .palette => |idx| paletteToRgba(idx),
        .rgb => |rgb| packRgba(rgb.r, rgb.g, rgb.b, 255),
    };

    // Convert flags
    if (style.flags.bold) cell.flags |= Cell.FLAG_BOLD;
    if (style.flags.italic) cell.flags |= Cell.FLAG_ITALIC;
    if (style.flags.underline != .none) cell.flags |= Cell.FLAG_UNDERLINE;
    if (style.flags.strikethrough) cell.flags |= Cell.FLAG_STRIKETHROUGH;
    if (style.flags.blink) cell.flags |= Cell.FLAG_BLINK;
    if (style.flags.inverse) cell.flags |= Cell.FLAG_INVERSE;
    if (style.flags.invisible) cell.flags |= Cell.FLAG_INVISIBLE;

    // Handle background-only cells (override style bg)
    if (page_cell.content_tag == .bg_color_palette) {
        cell.bg_color = paletteToRgba(page_cell.content.color_palette);
    } else if (page_cell.content_tag == .bg_color_rgb) {
        const rgb = page_cell.content.color_rgb;
        cell.bg_color = packRgba(rgb.r, rgb.g, rgb.b, 255);
    }

    return cell;
}

/// Pack RGBA values into u32
fn packRgba(r: u8, g: u8, b: u8, a: u8) u32 {
    return (@as(u32, r) << 24) | (@as(u32, g) << 16) | (@as(u32, b) << 8) | a;
}

/// Convert 256-color palette index to RGBA
fn paletteToRgba(idx: u8) u32 {
    // Standard 16 colors
    const colors16 = [16]u32{
        0x000000FF, // 0: Black
        0xCD0000FF, // 1: Red
        0x00CD00FF, // 2: Green
        0xCDCD00FF, // 3: Yellow
        0x0000EEFF, // 4: Blue
        0xCD00CDFF, // 5: Magenta
        0x00CDCDFF, // 6: Cyan
        0xE5E5E5FF, // 7: White
        0x7F7F7FFF, // 8: Bright Black
        0xFF0000FF, // 9: Bright Red
        0x00FF00FF, // 10: Bright Green
        0xFFFF00FF, // 11: Bright Yellow
        0x5C5CFFFF, // 12: Bright Blue
        0xFF00FFFF, // 13: Bright Magenta
        0x00FFFFFF, // 14: Bright Cyan
        0xFFFFFFFF, // 15: Bright White
    };

    if (idx < 16) {
        return colors16[idx];
    } else if (idx < 232) {
        // 216 color cube (6x6x6)
        const n = idx - 16;
        const r: u8 = @intCast((n / 36) * 51);
        const g: u8 = @intCast(((n / 6) % 6) * 51);
        const b: u8 = @intCast((n % 6) * 51);
        return packRgba(r, g, b, 255);
    } else {
        // 24 grayscale colors
        const gray: u8 = @intCast((idx - 232) * 10 + 8);
        return packRgba(gray, gray, gray, 255);
    }
}

// ============================================================================
// Tests
// ============================================================================

test "terminal init" {
    const term = try Terminal.init(std.testing.allocator, 80, 24);
    defer term.deinit();

    try std.testing.expectEqual(@as(usize, 80), term.getCols());
    try std.testing.expectEqual(@as(usize, 24), term.getRows());
    try std.testing.expectEqual(@as(usize, 0), term.getCursorX());
    try std.testing.expectEqual(@as(usize, 0), term.getCursorY());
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
    try std.testing.expectEqual(@as(usize, 5), term.getCursorX());
}

test "terminal newline" {
    const term = try Terminal.init(std.testing.allocator, 80, 24);
    defer term.deinit();

    term.write("Line1\r\nLine2");

    try std.testing.expectEqual(@as(u32, 'L'), term.getCell(0, 0).codepoint);
    try std.testing.expectEqual(@as(u32, 'L'), term.getCell(0, 1).codepoint);
    try std.testing.expectEqual(@as(usize, 1), term.getCursorY());
}

test "palette to rgba" {
    // Test black
    try std.testing.expectEqual(@as(u32, 0x000000FF), paletteToRgba(0));
    // Test white
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), paletteToRgba(15));
    // Test a color cube value
    const cube_color = paletteToRgba(196); // Should be a red-ish color
    try std.testing.expect(cube_color != 0);
}
