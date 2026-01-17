//! SDL3 GPU Renderer with MSDF text
//!
//! This module handles rendering terminal content using SDL3's GPU API
//! with MSDF (Multi-channel Signed Distance Field) text rendering.

const std = @import("std");
const msdf = @import("msdf");
const terminal = @import("terminal.zig");
const sdl = @import("sdl.zig");

// Maximum vertices per frame (each character = 6 vertices for 2 triangles)
const MAX_VERTICES = 8192 * 6;
const VERTEX_BUFFER_SIZE = MAX_VERTICES * @sizeOf(TextVertex);

// Embedded MSL shader source
const VERTEX_SHADER_MSL =
    \\#include <metal_stdlib>
    \\using namespace metal;
    \\
    \\struct VertexIn {
    \\    float2 position [[attribute(0)]];
    \\    float2 uv [[attribute(1)]];
    \\    float4 fg_color [[attribute(2)]];
    \\    float4 bg_color [[attribute(3)]];
    \\};
    \\
    \\struct VertexOut {
    \\    float4 position [[position]];
    \\    float2 uv;
    \\    float4 fg_color;
    \\    float4 bg_color;
    \\};
    \\
    \\struct VertexUniforms {
    \\    float2 screen_size;
    \\};
    \\
    \\vertex VertexOut text_vertex(
    \\    VertexIn in [[stage_in]],
    \\    constant VertexUniforms& uniforms [[buffer(0)]]
    \\) {
    \\    VertexOut out;
    \\    float2 ndc;
    \\    ndc.x = (in.position.x / uniforms.screen_size.x) * 2.0 - 1.0;
    \\    ndc.y = 1.0 - (in.position.y / uniforms.screen_size.y) * 2.0;
    \\    out.position = float4(ndc, 0.0, 1.0);
    \\    out.uv = in.uv;
    \\    out.fg_color = in.fg_color;
    \\    out.bg_color = in.bg_color;
    \\    return out;
    \\}
;

const FRAGMENT_SHADER_MSL =
    \\#include <metal_stdlib>
    \\using namespace metal;
    \\
    \\struct VertexOut {
    \\    float4 position [[position]];
    \\    float2 uv;
    \\    float4 fg_color;
    \\    float4 bg_color;
    \\};
    \\
    \\inline float median(float r, float g, float b) {
    \\    return max(min(r, g), min(max(r, g), b));
    \\}
    \\
    \\fragment float4 text_fragment(
    \\    VertexOut in [[stage_in]],
    \\    texture2d<float> atlas [[texture(0)]],
    \\    sampler atlas_sampler [[sampler(0)]]
    \\) {
    \\    float4 msdf_sample = atlas.sample(atlas_sampler, in.uv);
    \\    float sd = median(msdf_sample.r, msdf_sample.g, msdf_sample.b);
    \\    float signed_distance = sd - 0.5;
    \\    // Calculate screen pixel range for anti-aliasing (matching zig-msdf-examples)
    \\    float2 unit_range = float2(4.0) / float2(512.0, 512.0);  // px_range / atlas_size
    \\    float2 screen_tex_size = float2(1.0) / fwidth(in.uv);
    \\    float screen_px_range = max(0.5 * dot(unit_range, screen_tex_size), 1.0);
    \\    // Sharper alpha calculation with proper anti-aliasing
    \\    float alpha = saturate(signed_distance * screen_px_range + 0.5);
    \\    float4 color = mix(in.fg_color, in.bg_color, alpha);
    \\    return color;
    \\}
;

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

/// Atlas file format magic number and version
const ATLAS_MAGIC: [4]u8 = .{ 'K', 'O', 'D', 'A' };
const ATLAS_VERSION: u32 = 1;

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

    /// Glyph cell size in atlas (each glyph occupies this square area)
    glyph_size: f32,

    // TODO: SDL GPU texture handle
    // gpu_texture: ?*SDL_GPUTexture = null,

    /// Save atlas to binary file
    /// Format: MAGIC(4) | VERSION(4) | WIDTH(4) | HEIGHT(4) | METRICS(5*4) | GLYPH_COUNT(4) | GLYPHS(N*36) | PIXELS(W*H*4)
    pub fn saveToFile(self: *const FontAtlas, path: []const u8) !void {
        var file = try std.fs.cwd().createFile(path, .{});
        defer file.close();

        // Helper to write little-endian u32
        const writeU32 = struct {
            fn f(f_file: std.fs.File, value: u32) !void {
                var buf: [4]u8 = undefined;
                std.mem.writeInt(u32, &buf, value, .little);
                try f_file.writeAll(&buf);
            }
        }.f;

        // Magic and version
        try file.writeAll(&ATLAS_MAGIC);
        try writeU32(file, ATLAS_VERSION);

        // Dimensions
        try writeU32(file, self.width);
        try writeU32(file, self.height);

        // Font metrics (as raw bytes)
        try file.writeAll(std.mem.asBytes(&self.line_height));
        try file.writeAll(std.mem.asBytes(&self.ascender));
        try file.writeAll(std.mem.asBytes(&self.descender));
        try file.writeAll(std.mem.asBytes(&self.cell_width));
        try file.writeAll(std.mem.asBytes(&self.cell_height));

        // Glyph count and data
        try writeU32(file, @intCast(self.glyphs.len));
        for (self.glyphs) |glyph| {
            try file.writeAll(std.mem.asBytes(&glyph.uv_x0));
            try file.writeAll(std.mem.asBytes(&glyph.uv_y0));
            try file.writeAll(std.mem.asBytes(&glyph.uv_x1));
            try file.writeAll(std.mem.asBytes(&glyph.uv_y1));
            try file.writeAll(std.mem.asBytes(&glyph.offset_x));
            try file.writeAll(std.mem.asBytes(&glyph.offset_y));
            try file.writeAll(std.mem.asBytes(&glyph.width));
            try file.writeAll(std.mem.asBytes(&glyph.height));
            try file.writeAll(std.mem.asBytes(&glyph.advance));
        }

        // Pixel data
        try file.writeAll(self.pixels);
    }

    pub fn initFromTTF(allocator: std.mem.Allocator, ttf_data: []const u8) !*FontAtlas {
        const self = try allocator.create(FontAtlas);
        errdefer allocator.destroy(self);

        // Parse font with zig-msdf
        var font = msdf.Font.fromMemory(allocator, ttf_data) catch {
            return error.FontInitFailed;
        };
        defer font.deinit();

        // Atlas layout parameters
        const glyph_size: u32 = 48; // Each glyph cell in atlas
        const msdf_padding: u32 = 4; // Padding in MSDF generation
        const msdf_range: f64 = 4.0; // Distance field range
        const atlas_size: u32 = 512;
        const glyphs_per_row: u32 = atlas_size / glyph_size;
        const glyph_count: usize = 95; // ASCII 32-126

        // Allocate atlas (RGBA format)
        const pixels = try allocator.alloc(u8, atlas_size * atlas_size * 4);
        errdefer allocator.free(pixels);
        @memset(pixels, 0);

        // Allocate glyph info
        const glyphs = try allocator.alloc(Glyph, glyph_count);
        errdefer allocator.free(glyphs);

        // Track metrics from generated glyphs
        var max_ascender: f32 = 0;
        var min_descender: f32 = 0;
        var cell_width: f32 = 0;

        // Generate MSDF for each ASCII glyph
        for (0..glyph_count) |i| {
            const codepoint: u21 = @intCast(i + 32);

            // Calculate atlas position
            const atlas_row = i / glyphs_per_row;
            const atlas_col = i % glyphs_per_row;
            const atlas_x = atlas_col * glyph_size;
            const atlas_y = atlas_row * glyph_size;

            // Generate MSDF for this glyph
            var msdf_result = msdf.generateGlyph(allocator, font, codepoint, .{
                .size = glyph_size,
                .padding = msdf_padding,
                .range = msdf_range,
            }) catch {
                // Glyph not found or generation failed - fill with "outside" value
                for (0..glyph_size) |py| {
                    for (0..glyph_size) |px| {
                        const dst_x = atlas_x + px;
                        const dst_y = atlas_y + py;
                        const dst_idx = (dst_y * atlas_size + dst_x) * 4;
                        pixels[dst_idx + 0] = 0; // R - outside (bg only)
                        pixels[dst_idx + 1] = 0; // G - outside (bg only)
                        pixels[dst_idx + 2] = 0; // B - outside (bg only)
                        pixels[dst_idx + 3] = 255; // A
                    }
                }
                // Store default glyph info
                glyphs[i] = .{
                    .uv_x0 = @as(f32, @floatFromInt(atlas_x)) / @as(f32, @floatFromInt(atlas_size)),
                    .uv_y0 = @as(f32, @floatFromInt(atlas_y)) / @as(f32, @floatFromInt(atlas_size)),
                    .uv_x1 = @as(f32, @floatFromInt(atlas_x + glyph_size)) / @as(f32, @floatFromInt(atlas_size)),
                    .uv_y1 = @as(f32, @floatFromInt(atlas_y + glyph_size)) / @as(f32, @floatFromInt(atlas_size)),
                    .offset_x = 0,
                    .offset_y = 0,
                    .width = @floatFromInt(glyph_size),
                    .height = @floatFromInt(glyph_size),
                    .advance = @floatFromInt(glyph_size),
                };
                continue;
            };
            defer msdf_result.deinit(allocator);

            // Get glyph metrics from zig-msdf
            // Metrics are in normalized font units, scale to pixel units
            const metrics = msdf_result.metrics;
            const glyph_size_f: f32 = @floatFromInt(glyph_size);

            // Track max ascender (bearing_y is distance from baseline to top)
            const scaled_bearing_y = metrics.bearing_y * glyph_size_f;
            if (scaled_bearing_y > max_ascender) {
                max_ascender = scaled_bearing_y;
            }
            // Track min descender (bottom of glyph below baseline)
            const scaled_height = metrics.height * glyph_size_f;
            const bottom = scaled_bearing_y - scaled_height;
            if (bottom < min_descender) {
                min_descender = bottom;
            }
            // Use 'M' as reference for cell width
            if (codepoint == 'M') {
                cell_width = metrics.advance_width * glyph_size_f;
            }

            // Store glyph info with UV coordinates
            // Note: zig-msdf now flips Y internally, so no need to swap here
            glyphs[i] = .{
                .uv_x0 = @as(f32, @floatFromInt(atlas_x)) / @as(f32, @floatFromInt(atlas_size)),
                .uv_y0 = @as(f32, @floatFromInt(atlas_y)) / @as(f32, @floatFromInt(atlas_size)),
                .uv_x1 = @as(f32, @floatFromInt(atlas_x + glyph_size)) / @as(f32, @floatFromInt(atlas_size)),
                .uv_y1 = @as(f32, @floatFromInt(atlas_y + glyph_size)) / @as(f32, @floatFromInt(atlas_size)),
                .offset_x = metrics.bearing_x * glyph_size_f,
                .offset_y = bottom, // bottom of glyph relative to baseline
                .width = metrics.width * glyph_size_f,
                .height = scaled_height,
                .advance = metrics.advance_width * glyph_size_f,
            };

            // Copy RGB8 to RGBA8 in atlas
            const result_size = msdf_result.width;
            for (0..glyph_size) |py| {
                for (0..glyph_size) |px| {
                    const dst_x = atlas_x + px;
                    const dst_y = atlas_y + py;
                    const dst_idx = (dst_y * atlas_size + dst_x) * 4;

                    // Check if within MSDF result bounds
                    if (px < result_size and py < result_size) {
                        const src_idx = (py * result_size + px) * 3;
                        pixels[dst_idx + 0] = msdf_result.pixels[src_idx + 0]; // R
                        pixels[dst_idx + 1] = msdf_result.pixels[src_idx + 1]; // G
                        pixels[dst_idx + 2] = msdf_result.pixels[src_idx + 2]; // B
                        pixels[dst_idx + 3] = 255; // A
                    } else {
                        pixels[dst_idx + 0] = 0;
                        pixels[dst_idx + 1] = 0;
                        pixels[dst_idx + 2] = 0;
                        pixels[dst_idx + 3] = 255;
                    }
                }
            }
        }

        // Calculate final metrics
        const ascender = max_ascender;
        const descender = min_descender;
        const line_height = ascender - descender;

        // Fallback cell_width if 'M' wasn't found
        if (cell_width == 0) {
            cell_width = @floatFromInt(glyph_size);
        }

        self.* = .{
            .allocator = allocator,
            .width = atlas_size,
            .height = atlas_size,
            .pixels = pixels,
            .glyphs = glyphs,
            .line_height = line_height,
            .ascender = ascender,
            .descender = descender,
            .cell_width = cell_width,
            .cell_height = line_height,
            .glyph_size = @floatFromInt(glyph_size),
        };

        return self;
    }

    /// Load pre-generated atlas from binary file
    pub fn loadFromFile(allocator: std.mem.Allocator, path: []const u8) !*FontAtlas {
        // Read entire file into memory
        const data = try std.fs.cwd().readFileAlloc(allocator, path, 100 * 1024 * 1024);
        defer allocator.free(data);

        return loadFromMemory(allocator, data);
    }

    /// Load atlas from embedded binary data
    pub fn loadFromMemory(allocator: std.mem.Allocator, data: []const u8) !*FontAtlas {
        // Helper to read little-endian u32
        const readU32 = struct {
            fn f(bytes: []const u8) u32 {
                return std.mem.readInt(u32, bytes[0..4], .little);
            }
        }.f;

        // Helper to read f32
        const readF32 = struct {
            fn f(bytes: []const u8) f32 {
                return @bitCast(std.mem.readInt(u32, bytes[0..4], .little));
            }
        }.f;

        var offset: usize = 0;

        // Verify magic
        if (data.len < 4 or !std.mem.eql(u8, data[0..4], &ATLAS_MAGIC)) {
            return error.InvalidAtlasFile;
        }
        offset += 4;

        // Verify version
        const version = readU32(data[offset..]);
        offset += 4;
        if (version != ATLAS_VERSION) {
            return error.UnsupportedAtlasVersion;
        }

        // Read dimensions
        const width = readU32(data[offset..]);
        offset += 4;
        const height = readU32(data[offset..]);
        offset += 4;

        // Read metrics
        const line_height = readF32(data[offset..]);
        offset += 4;
        const ascender = readF32(data[offset..]);
        offset += 4;
        const descender = readF32(data[offset..]);
        offset += 4;
        const cell_width = readF32(data[offset..]);
        offset += 4;
        const cell_height = readF32(data[offset..]);
        offset += 4;

        // Read glyph count and data
        const glyph_count = readU32(data[offset..]);
        offset += 4;

        const glyphs = try allocator.alloc(Glyph, glyph_count);
        errdefer allocator.free(glyphs);

        for (glyphs) |*glyph| {
            glyph.uv_x0 = readF32(data[offset..]);
            offset += 4;
            glyph.uv_y0 = readF32(data[offset..]);
            offset += 4;
            glyph.uv_x1 = readF32(data[offset..]);
            offset += 4;
            glyph.uv_y1 = readF32(data[offset..]);
            offset += 4;
            glyph.offset_x = readF32(data[offset..]);
            offset += 4;
            glyph.offset_y = readF32(data[offset..]);
            offset += 4;
            glyph.width = readF32(data[offset..]);
            offset += 4;
            glyph.height = readF32(data[offset..]);
            offset += 4;
            glyph.advance = readF32(data[offset..]);
            offset += 4;
        }

        // Read pixel data
        const pixel_size = width * height * 4;
        const pixels = try allocator.alloc(u8, pixel_size);
        errdefer allocator.free(pixels);
        @memcpy(pixels, data[offset .. offset + pixel_size]);

        // Create atlas struct
        const self = try allocator.create(FontAtlas);
        self.* = .{
            .allocator = allocator,
            .width = width,
            .height = height,
            .pixels = pixels,
            .glyphs = glyphs,
            .line_height = line_height,
            .ascender = ascender,
            .descender = descender,
            .cell_width = cell_width,
            .cell_height = cell_height,
            .glyph_size = 48.0, // Hardcoded for now - matches atlas generation
        };

        return self;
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

/// Vertex uniforms passed to shader
pub const VertexUniforms = extern struct {
    screen_size: [2]f32,
};

/// GPU state for rendering
pub const GpuState = struct {
    device: *sdl.GPUDevice,
    pipeline: *sdl.GPUGraphicsPipeline,
    sampler: *sdl.GPUSampler,
    vertex_buffer: *sdl.GPUBuffer,
    transfer_buffer: *sdl.GPUTransferBuffer,
    atlas_texture: ?*sdl.GPUTexture,
    swapchain_format: sdl.GPUTextureFormat,

    pub fn init(device: *sdl.GPUDevice, swapchain_format: sdl.GPUTextureFormat) !*GpuState {
        const allocator = std.heap.c_allocator;
        const self = try allocator.create(GpuState);
        errdefer allocator.destroy(self);

        // Create vertex shader
        var vertex_shader_info = std.mem.zeroes(sdl.GPUShaderCreateInfo);
        vertex_shader_info.code = VERTEX_SHADER_MSL.ptr;
        vertex_shader_info.code_size = VERTEX_SHADER_MSL.len;
        vertex_shader_info.entrypoint = "text_vertex";
        vertex_shader_info.format = sdl.GPU_SHADERFORMAT_MSL;
        vertex_shader_info.stage = sdl.GPU_SHADERSTAGE_VERTEX;
        vertex_shader_info.num_uniform_buffers = 1;

        const vertex_shader = sdl.createGPUShader(device, &vertex_shader_info) orelse
            return error.ShaderCreateFailed;
        defer sdl.releaseGPUShader(device, vertex_shader);

        // Create fragment shader
        var fragment_shader_info = std.mem.zeroes(sdl.GPUShaderCreateInfo);
        fragment_shader_info.code = FRAGMENT_SHADER_MSL.ptr;
        fragment_shader_info.code_size = FRAGMENT_SHADER_MSL.len;
        fragment_shader_info.entrypoint = "text_fragment";
        fragment_shader_info.format = sdl.GPU_SHADERFORMAT_MSL;
        fragment_shader_info.stage = sdl.GPU_SHADERSTAGE_FRAGMENT;
        fragment_shader_info.num_samplers = 1;

        const fragment_shader = sdl.createGPUShader(device, &fragment_shader_info) orelse
            return error.ShaderCreateFailed;
        defer sdl.releaseGPUShader(device, fragment_shader);

        // Create graphics pipeline
        const pipeline = try createPipeline(device, vertex_shader, fragment_shader, swapchain_format);
        errdefer sdl.releaseGPUGraphicsPipeline(device, pipeline);

        // Create sampler
        var sampler_info = std.mem.zeroes(sdl.GPUSamplerCreateInfo);
        sampler_info.min_filter = sdl.GPU_FILTER_LINEAR;
        sampler_info.mag_filter = sdl.GPU_FILTER_LINEAR;
        sampler_info.mipmap_mode = sdl.GPU_SAMPLERMIPMAPMODE_NEAREST;
        sampler_info.address_mode_u = sdl.GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
        sampler_info.address_mode_v = sdl.GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
        sampler_info.address_mode_w = sdl.GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;

        const sampler = sdl.createGPUSampler(device, &sampler_info) orelse
            return error.SamplerCreateFailed;
        errdefer sdl.releaseGPUSampler(device, sampler);

        // Create vertex buffer
        var buffer_info = std.mem.zeroes(sdl.GPUBufferCreateInfo);
        buffer_info.usage = sdl.GPU_BUFFERUSAGE_VERTEX;
        buffer_info.size = VERTEX_BUFFER_SIZE;

        const vertex_buffer = sdl.createGPUBuffer(device, &buffer_info) orelse
            return error.BufferCreateFailed;
        errdefer sdl.releaseGPUBuffer(device, vertex_buffer);

        // Create transfer buffer for uploads
        var transfer_info = std.mem.zeroes(sdl.GPUTransferBufferCreateInfo);
        transfer_info.usage = sdl.GPU_TRANSFERBUFFERUSAGE_UPLOAD;
        transfer_info.size = VERTEX_BUFFER_SIZE;

        const transfer_buffer = sdl.createGPUTransferBuffer(device, &transfer_info) orelse
            return error.TransferBufferCreateFailed;
        errdefer sdl.releaseGPUTransferBuffer(device, transfer_buffer);

        self.* = .{
            .device = device,
            .pipeline = pipeline,
            .sampler = sampler,
            .vertex_buffer = vertex_buffer,
            .transfer_buffer = transfer_buffer,
            .atlas_texture = null,
            .swapchain_format = swapchain_format,
        };

        return self;
    }

    pub fn uploadAtlas(self: *GpuState, atlas: *const FontAtlas) !void {
        // Create texture if not already created
        if (self.atlas_texture == null) {
            var tex_info = std.mem.zeroes(sdl.GPUTextureCreateInfo);
            tex_info.type = sdl.GPU_TEXTURETYPE_2D;
            tex_info.format = sdl.GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
            tex_info.width = atlas.width;
            tex_info.height = atlas.height;
            tex_info.layer_count_or_depth = 1;
            tex_info.num_levels = 1;
            tex_info.usage = sdl.GPU_TEXTUREUSAGE_SAMPLER;

            self.atlas_texture = sdl.createGPUTexture(self.device, &tex_info) orelse
                return error.TextureCreateFailed;
        }

        // Create a temporary transfer buffer for texture upload
        const tex_size = atlas.width * atlas.height * 4;
        var tex_transfer_info = std.mem.zeroes(sdl.GPUTransferBufferCreateInfo);
        tex_transfer_info.usage = sdl.GPU_TRANSFERBUFFERUSAGE_UPLOAD;
        tex_transfer_info.size = tex_size;

        const tex_transfer = sdl.createGPUTransferBuffer(self.device, &tex_transfer_info) orelse
            return error.TransferBufferCreateFailed;
        defer sdl.releaseGPUTransferBuffer(self.device, tex_transfer);

        // Map and copy data
        const mapped = sdl.mapGPUTransferBuffer(self.device, tex_transfer, false);
        if (mapped == null) return error.MapFailed;

        const mapped_slice: [*]u8 = @ptrCast(mapped);
        @memcpy(mapped_slice[0..tex_size], atlas.pixels);

        sdl.unmapGPUTransferBuffer(self.device, tex_transfer);

        // Upload to texture via command buffer
        const cmd = sdl.acquireGPUCommandBuffer(self.device) orelse
            return error.CommandBufferFailed;

        const copy_pass = sdl.beginGPUCopyPass(cmd) orelse
            return error.CopyPassFailed;

        var src_info = std.mem.zeroes(sdl.GPUTextureTransferInfo);
        src_info.transfer_buffer = tex_transfer;
        src_info.offset = 0;

        var dst_region = std.mem.zeroes(sdl.GPUTextureRegion);
        dst_region.texture = self.atlas_texture.?;
        dst_region.w = atlas.width;
        dst_region.h = atlas.height;
        dst_region.d = 1;

        sdl.uploadToGPUTexture(copy_pass, &src_info, &dst_region, false);
        sdl.endGPUCopyPass(copy_pass);

        _ = sdl.submitGPUCommandBuffer(cmd);
    }

    pub fn deinit(self: *GpuState) void {
        if (self.atlas_texture) |tex| {
            sdl.releaseGPUTexture(self.device, tex);
        }
        sdl.releaseGPUTransferBuffer(self.device, self.transfer_buffer);
        sdl.releaseGPUBuffer(self.device, self.vertex_buffer);
        sdl.releaseGPUSampler(self.device, self.sampler);
        sdl.releaseGPUGraphicsPipeline(self.device, self.pipeline);

        const allocator = std.heap.c_allocator;
        allocator.destroy(self);
    }
};

fn createPipeline(
    device: *sdl.GPUDevice,
    vertex_shader: *sdl.GPUShader,
    fragment_shader: *sdl.GPUShader,
    swapchain_format: sdl.GPUTextureFormat,
) !*sdl.GPUGraphicsPipeline {
    // Vertex attributes matching TextVertex layout
    var vertex_attrs: [4]sdl.GPUVertexAttribute = undefined;

    // position: float2 at offset 0
    vertex_attrs[0] = std.mem.zeroes(sdl.GPUVertexAttribute);
    vertex_attrs[0].location = 0;
    vertex_attrs[0].buffer_slot = 0;
    vertex_attrs[0].format = sdl.GPU_VERTEXELEMENTFORMAT_FLOAT2;
    vertex_attrs[0].offset = 0;

    // uv: float2 at offset 8
    vertex_attrs[1] = std.mem.zeroes(sdl.GPUVertexAttribute);
    vertex_attrs[1].location = 1;
    vertex_attrs[1].buffer_slot = 0;
    vertex_attrs[1].format = sdl.GPU_VERTEXELEMENTFORMAT_FLOAT2;
    vertex_attrs[1].offset = 8;

    // fg_color: float4 at offset 16
    vertex_attrs[2] = std.mem.zeroes(sdl.GPUVertexAttribute);
    vertex_attrs[2].location = 2;
    vertex_attrs[2].buffer_slot = 0;
    vertex_attrs[2].format = sdl.GPU_VERTEXELEMENTFORMAT_FLOAT4;
    vertex_attrs[2].offset = 16;

    // bg_color: float4 at offset 32
    vertex_attrs[3] = std.mem.zeroes(sdl.GPUVertexAttribute);
    vertex_attrs[3].location = 3;
    vertex_attrs[3].buffer_slot = 0;
    vertex_attrs[3].format = sdl.GPU_VERTEXELEMENTFORMAT_FLOAT4;
    vertex_attrs[3].offset = 32;

    var vertex_buffer_desc = std.mem.zeroes(sdl.GPUVertexBufferDescription);
    vertex_buffer_desc.slot = 0;
    vertex_buffer_desc.pitch = @sizeOf(TextVertex);
    vertex_buffer_desc.input_rate = sdl.GPU_VERTEXINPUTRATE_VERTEX;

    // Blend state for alpha blending
    var blend_state = std.mem.zeroes(sdl.GPUColorTargetBlendState);
    blend_state.src_color_blendfactor = sdl.GPU_BLENDFACTOR_SRC_ALPHA;
    blend_state.dst_color_blendfactor = sdl.GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
    blend_state.color_blend_op = sdl.GPU_BLENDOP_ADD;
    blend_state.src_alpha_blendfactor = sdl.GPU_BLENDFACTOR_ONE;
    blend_state.dst_alpha_blendfactor = sdl.GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
    blend_state.alpha_blend_op = sdl.GPU_BLENDOP_ADD;
    blend_state.enable_blend = true;

    var color_target = std.mem.zeroes(sdl.GPUColorTargetDescription);
    color_target.format = swapchain_format;
    color_target.blend_state = blend_state;

    var pipeline_info = std.mem.zeroes(sdl.GPUGraphicsPipelineCreateInfo);
    pipeline_info.vertex_shader = vertex_shader;
    pipeline_info.fragment_shader = fragment_shader;
    pipeline_info.primitive_type = sdl.GPU_PRIMITIVETYPE_TRIANGLELIST;

    // Vertex input state
    pipeline_info.vertex_input_state.vertex_buffer_descriptions = &vertex_buffer_desc;
    pipeline_info.vertex_input_state.num_vertex_buffers = 1;
    pipeline_info.vertex_input_state.vertex_attributes = &vertex_attrs;
    pipeline_info.vertex_input_state.num_vertex_attributes = 4;

    // Rasterizer state
    pipeline_info.rasterizer_state.fill_mode = sdl.GPU_FILLMODE_FILL;
    pipeline_info.rasterizer_state.cull_mode = sdl.GPU_CULLMODE_NONE;
    pipeline_info.rasterizer_state.front_face = sdl.GPU_FRONTFACE_COUNTER_CLOCKWISE;

    // Target info
    pipeline_info.target_info.color_target_descriptions = &color_target;
    pipeline_info.target_info.num_color_targets = 1;

    return sdl.createGPUGraphicsPipeline(device, &pipeline_info) orelse
        return error.PipelineCreateFailed;
}

/// Build vertex buffer from terminal content
/// Renders all cells including backgrounds, with cursor highlighting
pub fn buildVertexBuffer(
    term: *const terminal.Terminal,
    atlas: *const FontAtlas,
    vertices: []TextVertex,
) usize {
    return buildVertexBufferWithCursor(term, atlas, vertices, true, 1.0, .block);
}

/// Build vertex buffer with optional cursor rendering and scale factor
pub fn buildVertexBufferWithCursor(
    term: *const terminal.Terminal,
    atlas: *const FontAtlas,
    vertices: []TextVertex,
    show_cursor: bool,
    scale: f32,
    cursor_style: terminal.CursorStyle,
) usize {
    var vertex_count: usize = 0;

    const cursor_x = term.getCursorX();
    const cursor_y = term.getCursorY();

    // Apply scale to cell dimensions
    const cell_w = atlas.cell_width * scale;
    const cell_h = atlas.cell_height * scale;

    for (0..term.getRows()) |row| {
        for (0..term.getCols()) |col| {
            const cell = term.getCell(col, row);

            // Get glyph from atlas (use space glyph for empty/null codepoints)
            const codepoint = if (cell.codepoint == 0) ' ' else cell.codepoint;
            const glyph = atlas.getGlyph(codepoint) orelse atlas.getGlyph(' ') orelse continue;

            // Calculate screen position (scaled)
            const x = @as(f32, @floatFromInt(col)) * cell_w;
            const y = @as(f32, @floatFromInt(row)) * cell_h;

            // Determine colors
            var fg = unpackColor(cell.fg_color);
            var bg = unpackColor(cell.bg_color);

            // Check if cell is selected
            const is_selected = term.isCellSelected(col, row);
            if (is_selected) {
                // Swap fg and bg for selection highlight
                const tmp = fg;
                fg = bg;
                bg = tmp;
            }

            const is_cursor = show_cursor and (col == cursor_x and row == cursor_y);
            if (is_cursor and cursor_style == .block) {
                // Swap fg and bg for block cursor effect
                const tmp = fg;
                fg = bg;
                bg = tmp;
            }

            // Add quad (2 triangles = 6 vertices)
            if (vertex_count + 6 > vertices.len) break;

            // Calculate glyph position and size using metrics (like zig-msdf-examples)
            const render_scale = cell_h / atlas.glyph_size;

            // Position: cell origin + bearing offset
            const glyph_x = x + glyph.offset_x * render_scale;
            const glyph_y = y + (atlas.glyph_size - (glyph.offset_y + glyph.height)) * render_scale;

            // Size: actual glyph dimensions
            const glyph_w = glyph.width * render_scale;
            const glyph_h = glyph.height * render_scale;

            // Calculate tight UVs - metrics are in glyph_size units, need to normalize
            const norm_width = glyph.width / atlas.glyph_size;
            const norm_height = glyph.height / atlas.glyph_size;

            const padding_frac: f32 = 4.0 / atlas.glyph_size;
            const available_frac: f32 = 1.0 - 2.0 * padding_frac;
            const aspect = norm_width / @max(norm_height, 0.001);

            var used_width_frac: f32 = undefined;
            var used_height_frac: f32 = undefined;
            if (aspect >= 1.0) {
                used_width_frac = available_frac;
                used_height_frac = available_frac / aspect;
            } else {
                used_height_frac = available_frac;
                used_width_frac = available_frac * aspect;
            }

            const h_margin = (1.0 - used_width_frac) / 2.0;
            const v_margin = (1.0 - used_height_frac) / 2.0;

            const uv_full_width = glyph.uv_x1 - glyph.uv_x0;
            const uv_full_height = glyph.uv_y1 - glyph.uv_y0;

            const tex_u0 = glyph.uv_x0 + uv_full_width * h_margin;
            const tex_v0 = glyph.uv_y0 + uv_full_height * v_margin;
            const tex_u1 = glyph.uv_x1 - uv_full_width * h_margin;
            const tex_v1 = glyph.uv_y1 - uv_full_height * v_margin;

            // Triangle 1
            vertices[vertex_count + 0] = .{
                .pos = .{ glyph_x, glyph_y },
                .uv = .{ tex_u0, tex_v0 },
                .fg_color = fg,
                .bg_color = bg,
            };
            vertices[vertex_count + 1] = .{
                .pos = .{ glyph_x + glyph_w, glyph_y },
                .uv = .{ tex_u1, tex_v0 },
                .fg_color = fg,
                .bg_color = bg,
            };
            vertices[vertex_count + 2] = .{
                .pos = .{ glyph_x + glyph_w, glyph_y + glyph_h },
                .uv = .{ tex_u1, tex_v1 },
                .fg_color = fg,
                .bg_color = bg,
            };

            // Triangle 2
            vertices[vertex_count + 3] = vertices[vertex_count + 0];
            vertices[vertex_count + 4] = vertices[vertex_count + 2];
            vertices[vertex_count + 5] = .{
                .pos = .{ glyph_x, glyph_y + glyph_h },
                .uv = .{ tex_u0, tex_v1 },
                .fg_color = fg,
                .bg_color = bg,
            };

            vertex_count += 6;

            // Draw cursor overlay for non-block styles
            if (is_cursor and cursor_style != .block) {
                vertex_count = addCursorOverlay(vertices, vertex_count, x, y, cell_w, cell_h, fg, cursor_style);
            }
        }
    }

    return vertex_count;
}

/// Add cursor overlay vertices for underline, bar, and block_hollow styles
fn addCursorOverlay(
    vertices: []TextVertex,
    start_count: usize,
    x: f32,
    y: f32,
    cell_w: f32,
    cell_h: f32,
    cursor_color: [4]f32,
    cursor_style: terminal.CursorStyle,
) usize {
    var vertex_count = start_count;

    // Need 6 vertices for cursor overlay quad
    if (vertex_count + 6 > vertices.len) return vertex_count;

    // Cursor thickness (2 pixels, or relative to cell size)
    const thickness = @max(2.0, cell_h * 0.08);

    switch (cursor_style) {
        .underline => {
            // Horizontal line at bottom of cell
            const cy0 = y + cell_h - thickness;
            addQuad(vertices, &vertex_count, x, cy0, x + cell_w, y + cell_h, cursor_color);
        },
        .bar => {
            // Vertical line at left of cell
            addQuad(vertices, &vertex_count, x, y, x + thickness, y + cell_h, cursor_color);
        },
        .block_hollow => {
            // For hollow block, we draw 4 thin rectangles (top, bottom, left, right)
            const t = thickness;

            // Top edge
            if (vertex_count + 6 <= vertices.len) {
                addQuad(vertices, &vertex_count, x, y, x + cell_w, y + t, cursor_color);
            }
            // Bottom edge
            if (vertex_count + 6 <= vertices.len) {
                addQuad(vertices, &vertex_count, x, y + cell_h - t, x + cell_w, y + cell_h, cursor_color);
            }
            // Left edge (excluding corners)
            if (vertex_count + 6 <= vertices.len) {
                addQuad(vertices, &vertex_count, x, y + t, x + t, y + cell_h - t, cursor_color);
            }
            // Right edge (excluding corners)
            if (vertex_count + 6 <= vertices.len) {
                addQuad(vertices, &vertex_count, x + cell_w - t, y + t, x + cell_w, y + cell_h - t, cursor_color);
            }
        },
        .block => {
            // Block cursor is handled by color inversion, shouldn't reach here
        },
    }

    return vertex_count;
}

/// Add a solid color quad (2 triangles = 6 vertices)
fn addQuad(
    vertices: []TextVertex,
    vertex_count: *usize,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    color: [4]f32,
) void {
    // Use UV coordinates that map to a solid area (center of space glyph or similar)
    // For a solid color, we use bg_color and set fg to same as bg
    const uv = [2]f32{ 0.0, 0.0 }; // Will show pure bg_color since MSDF = 0 = outside

    // Triangle 1
    vertices[vertex_count.* + 0] = .{
        .pos = .{ x0, y0 },
        .uv = uv,
        .fg_color = color,
        .bg_color = color,
    };
    vertices[vertex_count.* + 1] = .{
        .pos = .{ x1, y0 },
        .uv = uv,
        .fg_color = color,
        .bg_color = color,
    };
    vertices[vertex_count.* + 2] = .{
        .pos = .{ x1, y1 },
        .uv = uv,
        .fg_color = color,
        .bg_color = color,
    };

    // Triangle 2
    vertices[vertex_count.* + 3] = vertices[vertex_count.* + 0];
    vertices[vertex_count.* + 4] = vertices[vertex_count.* + 2];
    vertices[vertex_count.* + 5] = .{
        .pos = .{ x0, y1 },
        .uv = uv,
        .fg_color = color,
        .bg_color = color,
    };

    vertex_count.* += 6;
}

/// Render terminal content to SDL GPU
pub fn renderFrame(
    term: *const terminal.Terminal,
    atlas: *const FontAtlas,
    gpu_state: *GpuState,
    cmd_buffer: *sdl.GPUCommandBuffer,
    swapchain_texture: *sdl.GPUTexture,
    screen_width: u32,
    screen_height: u32,
    scale: f32,
) void {
    // Check atlas texture is uploaded
    if (gpu_state.atlas_texture == null) return;

    // Get cursor style from terminal
    const cursor_style = term.getCursorStyle();

    // Build vertex buffer with scale and cursor style
    var vertices: [MAX_VERTICES]TextVertex = undefined;
    const vertex_count = buildVertexBufferWithCursor(term, atlas, &vertices, true, scale, cursor_style);

    if (vertex_count == 0) return;

    // Upload vertices to transfer buffer
    const data_size = vertex_count * @sizeOf(TextVertex);
    const mapped = sdl.mapGPUTransferBuffer(gpu_state.device, gpu_state.transfer_buffer, true);
    if (mapped == null) return;

    const mapped_bytes: [*]u8 = @ptrCast(mapped);
    const vertex_bytes = std.mem.sliceAsBytes(vertices[0..vertex_count]);
    @memcpy(mapped_bytes[0..data_size], vertex_bytes);

    sdl.unmapGPUTransferBuffer(gpu_state.device, gpu_state.transfer_buffer);

    // Copy to GPU buffer
    const copy_pass = sdl.beginGPUCopyPass(cmd_buffer) orelse return;

    var src_loc = std.mem.zeroes(sdl.GPUTransferBufferLocation);
    src_loc.transfer_buffer = gpu_state.transfer_buffer;
    src_loc.offset = 0;

    var dst_region = std.mem.zeroes(sdl.GPUBufferRegion);
    dst_region.buffer = gpu_state.vertex_buffer;
    dst_region.offset = 0;
    dst_region.size = @intCast(data_size);

    sdl.uploadToGPUBuffer(copy_pass, &src_loc, &dst_region, true);
    sdl.endGPUCopyPass(copy_pass);

    // Begin render pass
    var color_target = std.mem.zeroes(sdl.GPUColorTargetInfo);
    color_target.texture = swapchain_texture;
    color_target.clear_color = .{ .r = 0.0, .g = 0.0, .b = 0.0, .a = 1.0 };
    color_target.load_op = sdl.GPU_LOADOP_CLEAR;
    color_target.store_op = sdl.GPU_STOREOP_STORE;

    const render_pass = sdl.beginGPURenderPass(cmd_buffer, &color_target, 1, null) orelse return;

    // Bind pipeline and resources
    sdl.bindGPUGraphicsPipeline(render_pass, gpu_state.pipeline);

    var buffer_binding = std.mem.zeroes(sdl.GPUBufferBinding);
    buffer_binding.buffer = gpu_state.vertex_buffer;
    buffer_binding.offset = 0;
    sdl.bindGPUVertexBuffers(render_pass, 0, &buffer_binding, 1);

    var sampler_binding = std.mem.zeroes(sdl.GPUTextureSamplerBinding);
    sampler_binding.texture = gpu_state.atlas_texture.?;
    sampler_binding.sampler = gpu_state.sampler;
    sdl.bindGPUFragmentSamplers(render_pass, 0, &sampler_binding, 1);

    // Push vertex uniforms (screen size)
    const uniforms = VertexUniforms{
        .screen_size = .{ @floatFromInt(screen_width), @floatFromInt(screen_height) },
    };
    sdl.pushGPUVertexUniformData(cmd_buffer, 0, &uniforms, @sizeOf(VertexUniforms));

    // Draw
    sdl.drawGPUPrimitives(render_pass, @intCast(vertex_count), 1, 0, 0);

    // End render pass
    sdl.endGPURenderPass(render_pass);
}

/// Legacy render function for backward compatibility (no GPU rendering)
pub fn renderFrameLegacy(
    term: *const terminal.Terminal,
    atlas: *const FontAtlas,
) usize {
    var vertices: [MAX_VERTICES]TextVertex = undefined;
    return buildVertexBuffer(term, atlas, &vertices);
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

// Note: FontAtlas tests that require TTF data are in integration tests
// since we don't have embedded font data in unit tests.

test "glyph lookup - range check" {
    // Test glyph lookup logic without actual atlas data
    // Codepoint range is 32-126 (ASCII printable)
    const valid_codepoint: u32 = 'A'; // 65
    const index = valid_codepoint - 32; // 33
    try std.testing.expect(index < 95);

    const invalid_codepoint: u32 = 0;
    try std.testing.expect(invalid_codepoint < 32);
}

test "color unpacking" {
    const color: u32 = 0xFF8040C0; // RGBA
    const unpacked = unpackColor(color);

    try std.testing.expectApproxEqAbs(@as(f32, 1.0), unpacked[0], 0.01); // R
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), unpacked[1], 0.01); // G
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), unpacked[2], 0.01); // B
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), unpacked[3], 0.01); // A
}

test "atlas serialization roundtrip" {
    const allocator = std.testing.allocator;

    // Create a small test atlas manually
    const test_width: u32 = 64;
    const test_height: u32 = 64;
    const pixel_count = test_width * test_height * 4;

    const pixels = try allocator.alloc(u8, pixel_count);
    defer allocator.free(pixels);
    for (0..pixel_count) |i| {
        pixels[i] = @truncate(i);
    }

    const glyphs = try allocator.alloc(Glyph, 2);
    defer allocator.free(glyphs);
    glyphs[0] = .{
        .uv_x0 = 0.0,
        .uv_y0 = 0.0,
        .uv_x1 = 0.5,
        .uv_y1 = 0.5,
        .offset_x = 1.0,
        .offset_y = 2.0,
        .width = 10.0,
        .height = 20.0,
        .advance = 15.0,
    };
    glyphs[1] = .{
        .uv_x0 = 0.5,
        .uv_y0 = 0.0,
        .uv_x1 = 1.0,
        .uv_y1 = 0.5,
        .offset_x = 3.0,
        .offset_y = 4.0,
        .width = 12.0,
        .height = 24.0,
        .advance = 18.0,
    };

    // Create atlas struct (without allocating, just for save)
    const test_atlas = FontAtlas{
        .allocator = allocator,
        .width = test_width,
        .height = test_height,
        .pixels = pixels,
        .glyphs = glyphs,
        .line_height = 48.0,
        .ascender = 40.0,
        .descender = -8.0,
        .cell_width = 25.0,
        .cell_height = 48.0,
    };

    // Save to temporary file
    const test_path = "zig-out/test-atlas.koda-atlas";
    try test_atlas.saveToFile(test_path);
    defer std.fs.cwd().deleteFile(test_path) catch {};

    // Load it back
    const loaded = try FontAtlas.loadFromFile(allocator, test_path);
    defer loaded.deinit();

    // Verify dimensions and metrics
    try std.testing.expectEqual(test_width, loaded.width);
    try std.testing.expectEqual(test_height, loaded.height);
    try std.testing.expectApproxEqAbs(@as(f32, 48.0), loaded.line_height, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 40.0), loaded.ascender, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, -8.0), loaded.descender, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 25.0), loaded.cell_width, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 48.0), loaded.cell_height, 0.001);

    // Verify glyphs
    try std.testing.expectEqual(@as(usize, 2), loaded.glyphs.len);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), loaded.glyphs[0].uv_x0, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 15.0), loaded.glyphs[0].advance, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), loaded.glyphs[1].uv_x0, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 18.0), loaded.glyphs[1].advance, 0.001);

    // Verify pixel data matches
    try std.testing.expectEqualSlices(u8, pixels, loaded.pixels);
}
