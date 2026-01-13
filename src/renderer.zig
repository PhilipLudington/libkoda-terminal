//! SDL3 GPU Renderer with MSDF text
//!
//! This module handles rendering terminal content using SDL3's GPU API
//! with MSDF (Multi-channel Signed Distance Field) text rendering.

const std = @import("std");
const msdf = @import("msdf.zig");
const terminal = @import("terminal.zig");

/// Glyph information for rendering
pub const Glyph = struct {
    /// UV coordinates in atlas (normalized 0-1)
    uv_x0: f32,
    uv_y0: f32,
    uv_x1: f32,
    uv_y1: f32,

    /// Offset from baseline
    offset_x: f32,
    offset_y: f32,

    /// Rendered size
    width: f32,
    height: f32,

    /// Horizontal advance
    advance: f32,
};

/// Font atlas with MSDF texture
pub const FontAtlas = struct {
    allocator: std.mem.Allocator,

    /// Atlas texture dimensions
    width: u32,
    height: u32,

    /// MSDF pixel data (RGBA)
    pixels: []u8,

    /// Glyph information (indexed by codepoint - 32)
    glyphs: []Glyph,

    /// Font metrics
    line_height: f32,
    ascender: f32,
    descender: f32,

    /// Cell size for monospace rendering
    cell_width: f32,
    cell_height: f32,

    // TODO: SDL GPU texture handle
    // gpu_texture: ?*SDL_GPUTexture = null,

    pub fn initFromTTF(allocator: std.mem.Allocator, ttf_data: []const u8) !*FontAtlas {
        const self = try allocator.create(FontAtlas);
        errdefer allocator.destroy(self);

        // TODO: Generate MSDF atlas using msdf module
        // For now, create placeholder
        const atlas_size: u32 = 512;
        const pixels = try allocator.alloc(u8, atlas_size * atlas_size * 4);
        @memset(pixels, 0);

        // Create placeholder glyphs for ASCII printable range (32-126)
        const glyph_count = 95;
        const glyphs = try allocator.alloc(Glyph, glyph_count);

        const glyph_size: f32 = 32.0;
        const glyphs_per_row: u32 = atlas_size / 32;

        for (0..glyph_count) |i| {
            const row = i / glyphs_per_row;
            const col = i % glyphs_per_row;

            glyphs[i] = .{
                .uv_x0 = @as(f32, @floatFromInt(col)) * glyph_size / @as(f32, @floatFromInt(atlas_size)),
                .uv_y0 = @as(f32, @floatFromInt(row)) * glyph_size / @as(f32, @floatFromInt(atlas_size)),
                .uv_x1 = @as(f32, @floatFromInt(col + 1)) * glyph_size / @as(f32, @floatFromInt(atlas_size)),
                .uv_y1 = @as(f32, @floatFromInt(row + 1)) * glyph_size / @as(f32, @floatFromInt(atlas_size)),
                .offset_x = 0,
                .offset_y = 0,
                .width = glyph_size,
                .height = glyph_size,
                .advance = glyph_size * 0.6, // Approximate monospace advance
            };
        }

        self.* = .{
            .allocator = allocator,
            .width = atlas_size,
            .height = atlas_size,
            .pixels = pixels,
            .glyphs = glyphs,
            .line_height = glyph_size,
            .ascender = glyph_size * 0.8,
            .descender = glyph_size * 0.2,
            .cell_width = glyph_size * 0.6,
            .cell_height = glyph_size,
        };

        _ = ttf_data; // TODO: Use for actual MSDF generation

        return self;
    }

    pub fn loadFromFile(allocator: std.mem.Allocator, path: []const u8) !*FontAtlas {
        // TODO: Load pre-generated atlas from file
        _ = path;

        // For now, create empty atlas
        return initFromTTF(allocator, &[_]u8{});
    }

    pub fn deinit(self: *FontAtlas) void {
        self.allocator.free(self.pixels);
        self.allocator.free(self.glyphs);
        self.allocator.destroy(self);
    }

    /// Get glyph for codepoint
    pub fn getGlyph(self: *const FontAtlas, codepoint: u32) ?Glyph {
        if (codepoint < 32 or codepoint > 126) return null;
        const index = codepoint - 32;
        if (index >= self.glyphs.len) return null;
        return self.glyphs[index];
    }
};

/// Vertex for text rendering
pub const TextVertex = extern struct {
    pos: [2]f32,
    uv: [2]f32,
    fg_color: [4]f32,
    bg_color: [4]f32,
};

/// Render terminal content to SDL GPU
pub fn renderFrame(
    term: *const terminal.Terminal,
    atlas: *const FontAtlas,
    gpu_device: ?*anyopaque,
) void {
    _ = gpu_device; // TODO: Use SDL GPU device

    // Build vertex buffer
    var vertices: [8192]TextVertex = undefined;
    var vertex_count: usize = 0;

    for (0..term.rows) |row| {
        for (0..term.cols) |col| {
            const cell = term.getCell(col, row);

            // Skip empty cells
            if (cell.codepoint == ' ' or cell.codepoint == 0) continue;

            // Get glyph from atlas
            const glyph = atlas.getGlyph(cell.codepoint) orelse continue;

            // Calculate screen position
            const x = @as(f32, @floatFromInt(col)) * atlas.cell_width;
            const y = @as(f32, @floatFromInt(row)) * atlas.cell_height;

            // Convert colors to floats
            const fg = unpackColor(cell.fg_color);
            const bg = unpackColor(cell.bg_color);

            // Add quad (2 triangles = 6 vertices)
            if (vertex_count + 6 > vertices.len) break;

            // Triangle 1
            vertices[vertex_count + 0] = .{
                .pos = .{ x, y },
                .uv = .{ glyph.uv_x0, glyph.uv_y0 },
                .fg_color = fg,
                .bg_color = bg,
            };
            vertices[vertex_count + 1] = .{
                .pos = .{ x + glyph.width, y },
                .uv = .{ glyph.uv_x1, glyph.uv_y0 },
                .fg_color = fg,
                .bg_color = bg,
            };
            vertices[vertex_count + 2] = .{
                .pos = .{ x + glyph.width, y + glyph.height },
                .uv = .{ glyph.uv_x1, glyph.uv_y1 },
                .fg_color = fg,
                .bg_color = bg,
            };

            // Triangle 2
            vertices[vertex_count + 3] = vertices[vertex_count + 0];
            vertices[vertex_count + 4] = vertices[vertex_count + 2];
            vertices[vertex_count + 5] = .{
                .pos = .{ x, y + glyph.height },
                .uv = .{ glyph.uv_x0, glyph.uv_y1 },
                .fg_color = fg,
                .bg_color = bg,
            };

            vertex_count += 6;
        }
    }

    // TODO: Upload vertices to GPU and draw
    // SDL_BindGPUVertexBuffers(...)
    // SDL_DrawGPUPrimitives(...)

    // Placeholder: log vertex count for debugging
    if (vertex_count > 0) {
        std.log.debug("Rendered {} vertices", .{vertex_count});
        // vertices buffer is ready for GPU upload
        _ = &vertices;
    }
}

/// Unpack RGBA u32 to float array
fn unpackColor(color: u32) [4]f32 {
    return .{
        @as(f32, @floatFromInt((color >> 24) & 0xFF)) / 255.0,
        @as(f32, @floatFromInt((color >> 16) & 0xFF)) / 255.0,
        @as(f32, @floatFromInt((color >> 8) & 0xFF)) / 255.0,
        @as(f32, @floatFromInt(color & 0xFF)) / 255.0,
    };
}

// ============================================================================
// Tests
// ============================================================================

test "font atlas init" {
    const atlas = try FontAtlas.initFromTTF(std.testing.allocator, &[_]u8{});
    defer atlas.deinit();

    try std.testing.expect(atlas.width > 0);
    try std.testing.expect(atlas.glyphs.len > 0);
}

test "glyph lookup" {
    const atlas = try FontAtlas.initFromTTF(std.testing.allocator, &[_]u8{});
    defer atlas.deinit();

    // ASCII 'A' should have a glyph
    const glyph = atlas.getGlyph('A');
    try std.testing.expect(glyph != null);

    // Non-printable should return null
    const no_glyph = atlas.getGlyph(0);
    try std.testing.expect(no_glyph == null);
}

test "color unpacking" {
    const color: u32 = 0xFF8040C0; // RGBA
    const unpacked = unpackColor(color);

    try std.testing.expectApproxEqAbs(@as(f32, 1.0), unpacked[0], 0.01); // R
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), unpacked[1], 0.01); // G
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), unpacked[2], 0.01); // B
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), unpacked[3], 0.01); // A
}
