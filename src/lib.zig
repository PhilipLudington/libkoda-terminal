//! libkoda-terminal - Terminal emulation with MSDF text rendering
//!
//! This library combines:
//! - libghostty-vt for terminal emulation (VT parsing, screen state)
//! - MSDF text rendering (from AgentiteZ)
//! - SDL3 GPU integration for rendering

const std = @import("std");

// Internal modules
pub const terminal = @import("terminal.zig");
pub const renderer = @import("renderer.zig");

// Allocator for C API (uses libc)
var gpa = std.heap.GeneralPurposeAllocator(.{}){};
const allocator = gpa.allocator();

// ============================================================================
// C API - Terminal
// ============================================================================

pub const Terminal = terminal.Terminal;

export fn koda_terminal_new(cols: c_int, rows: c_int) ?*Terminal {
    return Terminal.init(allocator, @intCast(cols), @intCast(rows)) catch null;
}

export fn koda_terminal_free(t: ?*Terminal) void {
    if (t) |term| {
        term.deinit();
    }
}

export fn koda_terminal_write(t: ?*Terminal, data: [*]const u8, len: usize) void {
    if (t) |term| {
        term.write(data[0..len]);
    }
}

export fn koda_terminal_resize(t: ?*Terminal, cols: c_int, rows: c_int) void {
    if (t) |term| {
        term.resize(@intCast(cols), @intCast(rows));
    }
}

export fn koda_terminal_get_cols(t: ?*Terminal) c_int {
    if (t) |term| {
        return @intCast(term.getCols());
    }
    return 0;
}

export fn koda_terminal_get_rows(t: ?*Terminal) c_int {
    if (t) |term| {
        return @intCast(term.getRows());
    }
    return 0;
}

export fn koda_terminal_get_cursor_x(t: ?*Terminal) c_int {
    if (t) |term| {
        return @intCast(term.getCursorX());
    }
    return 0;
}

export fn koda_terminal_get_cursor_y(t: ?*Terminal) c_int {
    if (t) |term| {
        return @intCast(term.getCursorY());
    }
    return 0;
}

export fn koda_terminal_get_cell(t: ?*Terminal, col: c_int, row: c_int) terminal.Cell {
    if (t) |term| {
        return term.getCell(@intCast(col), @intCast(row));
    }
    return terminal.Cell{};
}

export fn koda_terminal_get_cursor_style(t: ?*Terminal) terminal.CursorStyle {
    if (t) |term| {
        return term.getCursorStyle();
    }
    return .block;
}

export fn koda_terminal_scroll(t: ?*Terminal, delta: c_int) void {
    if (t) |term| {
        term.scroll(@intCast(delta));
    }
}

export fn koda_terminal_scroll_to_top(t: ?*Terminal) void {
    if (t) |term| {
        term.scrollToTop();
    }
}

export fn koda_terminal_scroll_to_bottom(t: ?*Terminal) void {
    if (t) |term| {
        term.scrollToBottom();
    }
}

export fn koda_terminal_is_scrolled_to_bottom(t: ?*Terminal) bool {
    if (t) |term| {
        return term.isScrolledToBottom();
    }
    return true;
}

export fn koda_terminal_start_selection(t: ?*Terminal, col: c_int, row: c_int) void {
    if (t) |term| {
        term.startSelection(@intCast(col), @intCast(row));
    }
}

export fn koda_terminal_update_selection(t: ?*Terminal, col: c_int, row: c_int) void {
    if (t) |term| {
        term.updateSelection(@intCast(col), @intCast(row));
    }
}

export fn koda_terminal_clear_selection(t: ?*Terminal) void {
    if (t) |term| {
        term.clearSelection();
    }
}

export fn koda_terminal_has_selection(t: ?*Terminal) bool {
    if (t) |term| {
        return term.hasSelection();
    }
    return false;
}

export fn koda_terminal_is_cell_selected(t: ?*Terminal, col: c_int, row: c_int) bool {
    if (t) |term| {
        return term.isCellSelected(@intCast(col), @intCast(row));
    }
    return false;
}

export fn koda_terminal_get_selected_text(t: ?*Terminal, out_len: *usize) ?[*]u8 {
    if (t) |term| {
        if (term.getSelectedText()) |text| {
            out_len.* = text.len;
            return text.ptr;
        }
    }
    out_len.* = 0;
    return null;
}

export fn koda_terminal_free_text(t: ?*Terminal, ptr: [*]u8, len: usize) void {
    if (t) |term| {
        term.allocator.free(ptr[0..len]);
    }
}

// ============================================================================
// C API - Font Atlas
// ============================================================================

pub const FontAtlas = renderer.FontAtlas;

export fn koda_atlas_create(ttf_data: [*]const u8, len: usize) ?*FontAtlas {
    return FontAtlas.initFromTTF(allocator, ttf_data[0..len]) catch null;
}

export fn koda_atlas_load(path: [*:0]const u8) ?*FontAtlas {
    return FontAtlas.loadFromFile(allocator, std.mem.span(path)) catch null;
}

export fn koda_atlas_load_memory(data: [*]const u8, len: usize) ?*FontAtlas {
    return FontAtlas.loadFromMemory(allocator, data[0..len]) catch null;
}

export fn koda_atlas_free(a: ?*FontAtlas) void {
    if (a) |atlas| {
        atlas.deinit();
    }
}

export fn koda_atlas_get_cell_width(a: ?*FontAtlas) f32 {
    if (a) |atlas| {
        return atlas.cell_width;
    }
    return 0;
}

export fn koda_atlas_get_cell_height(a: ?*FontAtlas) f32 {
    if (a) |atlas| {
        return atlas.cell_height;
    }
    return 0;
}

export fn koda_atlas_get_line_height(a: ?*FontAtlas) f32 {
    if (a) |atlas| {
        return atlas.line_height;
    }
    return 0;
}

// ============================================================================
// C API - GPU State
// ============================================================================

pub const GpuState = renderer.GpuState;
const sdl = @import("sdl.zig");

export fn koda_gpu_init(device: ?*anyopaque, swapchain_format: sdl.GPUTextureFormat) ?*GpuState {
    if (device == null) return null;
    return GpuState.init(@ptrCast(device), swapchain_format) catch null;
}

export fn koda_gpu_free(state: ?*GpuState) void {
    if (state) |s| {
        s.deinit();
    }
}

export fn koda_gpu_upload_atlas(state: ?*GpuState, atlas: ?*FontAtlas) bool {
    if (state) |s| {
        if (atlas) |a| {
            s.uploadAtlas(a) catch return false;
            return true;
        }
    }
    return false;
}

// ============================================================================
// C API - Rendering
// ============================================================================

export fn koda_render_frame(
    t: ?*Terminal,
    a: ?*FontAtlas,
    gpu_state: ?*GpuState,
    cmd_buffer: ?*anyopaque,
    swapchain_texture: ?*anyopaque,
    screen_width: c_int,
    screen_height: c_int,
    scale: f32,
) void {
    if (t) |term| {
        if (a) |atlas| {
            if (gpu_state) |gs| {
                if (cmd_buffer) |cmd| {
                    if (swapchain_texture) |tex| {
                        renderer.renderFrame(
                            term,
                            atlas,
                            gs,
                            @ptrCast(cmd),
                            @ptrCast(tex),
                            @intCast(screen_width),
                            @intCast(screen_height),
                            scale,
                        );
                    }
                }
            }
        }
    }
}

// ============================================================================
// C API - Key Encoding
// ============================================================================

export fn koda_encode_key(
    keycode: u32,
    modifiers: u32,
    out_buffer: [*]u8,
    out_buffer_size: usize,
) usize {
    // TODO: Integrate with libghostty-vt key encoder
    _ = keycode;
    _ = modifiers;
    _ = out_buffer;
    _ = out_buffer_size;
    return 0;
}

// ============================================================================
// Tests
// ============================================================================

test "terminal create and destroy" {
    const term = Terminal.init(std.testing.allocator, 80, 24) catch unreachable;
    defer term.deinit();

    try std.testing.expectEqual(@as(usize, 80), term.getCols());
    try std.testing.expectEqual(@as(usize, 24), term.getRows());
}
