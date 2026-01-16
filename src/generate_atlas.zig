//! Atlas Generation Tool
//!
//! Generates pre-built MSDF font atlases from TTF files.
//! Usage: generate-atlas <input.ttf> <output.koda-atlas>

const std = @import("std");
const renderer = @import("renderer.zig");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Parse arguments
    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    if (args.len < 3) {
        std.debug.print("Usage: {s} <input.ttf> <output.koda-atlas>\n", .{args[0]});
        std.debug.print("\nExample:\n", .{});
        std.debug.print("  {s} /System/Library/Fonts/SFNSMono.ttf assets/sf-mono.koda-atlas\n", .{args[0]});
        std.process.exit(1);
    }

    const input_path = args[1];
    const output_path = args[2];

    std.debug.print("Generating MSDF atlas...\n", .{});
    std.debug.print("  Input:  {s}\n", .{input_path});
    std.debug.print("  Output: {s}\n", .{output_path});

    // Read TTF file
    const ttf_data = std.fs.cwd().readFileAlloc(allocator, input_path, 10 * 1024 * 1024) catch |err| {
        std.debug.print("Error: Failed to read font file '{s}': {}\n", .{ input_path, err });
        std.process.exit(1);
    };
    defer allocator.free(ttf_data);

    std.debug.print("  Font size: {} bytes\n", .{ttf_data.len});

    // Generate atlas
    const atlas = renderer.FontAtlas.initFromTTF(allocator, ttf_data) catch |err| {
        std.debug.print("Error: Failed to generate atlas: {}\n", .{err});
        std.process.exit(1);
    };
    defer atlas.deinit();

    std.debug.print("  Atlas size: {}x{}\n", .{ atlas.width, atlas.height });
    std.debug.print("  Glyphs: {}\n", .{atlas.glyphs.len});
    std.debug.print("  Cell size: {d:.1}x{d:.1}\n", .{ atlas.cell_width, atlas.cell_height });
    std.debug.print("  Line height: {d:.1}\n", .{atlas.line_height});

    // Save to file
    atlas.saveToFile(output_path) catch |err| {
        std.debug.print("Error: Failed to save atlas: {}\n", .{err});
        std.process.exit(1);
    };

    // Also save as PPM for debugging
    const ppm_path = "atlas_debug.ppm";
    {
        const ppm_file = std.fs.cwd().createFile(ppm_path, .{}) catch |err| {
            std.debug.print("Warning: Could not create debug PPM: {}\n", .{err});
            return;
        };
        defer ppm_file.close();

        var buf: [64]u8 = undefined;
        const header = std.fmt.bufPrint(&buf, "P6\n{} {}\n255\n", .{ atlas.width, atlas.height }) catch unreachable;
        ppm_file.writeAll(header) catch {};

        // Write RGB data (skip alpha)
        var y: u32 = 0;
        while (y < atlas.height) : (y += 1) {
            var x: u32 = 0;
            while (x < atlas.width) : (x += 1) {
                const idx = (y * atlas.width + x) * 4;
                const rgb = [3]u8{ atlas.pixels[idx], atlas.pixels[idx + 1], atlas.pixels[idx + 2] };
                ppm_file.writeAll(&rgb) catch {};
            }
        }
        std.debug.print("  Debug PPM: {s}\n", .{ppm_path});
    }

    // Calculate file size
    const file = try std.fs.cwd().openFile(output_path, .{});
    defer file.close();
    const stat = try file.stat();

    std.debug.print("  Output size: {} bytes\n", .{stat.size});
    std.debug.print("Done!\n", .{});
}
