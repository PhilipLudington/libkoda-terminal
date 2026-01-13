//! libkoda-terminal - Terminal emulation with MSDF text rendering
//!
//! This library combines:
//! - libghostty-vt for terminal emulation (VT parsing, screen state)
//! - MSDF text rendering (from AgentiteZ)
//! - SDL3 GPU integration for rendering

const std = @import("std");

// Internal modules
pub const msdf = @import("msdf.zig");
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
        return @intCast(term.cols);
    }
    return 0;
}

export fn koda_terminal_get_rows(t: ?*Terminal) c_int {
    if (t) |term| {
        return @intCast(term.rows);
    }
    return 0;
}

export fn koda_terminal_get_cursor_x(t: ?*Terminal) c_int {
    if (t) |term| {
        return @intCast(term.cursor_x);
    }
    return 0;
}

export fn koda_terminal_get_cursor_y(t: ?*Terminal) c_int {
    if (t) |term| {
        return @intCast(term.cursor_y);
    }
    return 0;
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

export fn koda_atlas_free(a: ?*FontAtlas) void {
    if (a) |atlas| {
        atlas.deinit();
    }
}

// ============================================================================
// C API - Rendering
// ============================================================================

export fn koda_render_frame(t: ?*Terminal, a: ?*FontAtlas, gpu_device: ?*anyopaque) void {
    if (t) |term| {
        if (a) |atlas| {
            renderer.renderFrame(term, atlas, gpu_device);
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

    try std.testing.expectEqual(@as(usize, 80), term.cols);
    try std.testing.expectEqual(@as(usize, 24), term.rows);
}

test "msdf module loads" {
    // Just verify the module compiles
    _ = msdf.generateMsdf;
    _ = msdf.Shape;
}
