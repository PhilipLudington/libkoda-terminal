# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

libkoda-terminal is a Zig library providing terminal emulation for the Koda Terminal macOS application. It integrates:
- **libghostty-vt**: Terminal emulation with VT sequence parsing
- **MSDF text rendering**: High-quality scalable font rendering
- **SDL3 GPU API**: Hardware-accelerated rendering (Metal on macOS)

## Build Commands

```bash
zig build                  # Build library (output: zig-out/lib/libkoda-terminal.a)
zig build test             # Run unit tests
zig build generate-atlas   # Build atlas generator tool

# Generate font atlas from TTF
zig build generate-atlas -- /path/to/font.ttf output.koda-atlas
```

## Architecture

### Module Structure

- **lib.zig**: C API exports (44 functions) - the public interface consumed by Koda Terminal
- **terminal.zig**: Wrapper around ghostty-vt for terminal state management
- **renderer.zig**: SDL3 GPU rendering with MSDF text, handles vertex generation and draw calls
- **sdl.zig**: Thin Zig bindings for SDL3 GPU C API
- **generate_atlas.zig**: CLI tool for pre-building font atlases

### Data Flow

```
PTY output → terminal.write() → ghostty VT parser → screen state → getCell() → renderer
```

### Key Types

- `Terminal`: Wraps ghostty.Terminal with VT stream parser
- `Cell`: Terminal cell with codepoint (u32), fg/bg colors (RGBA u32), flags (u8)
- `FontAtlas`: MSDF atlas with 512x512 texture, ASCII 32-126, 48x48 glyph size
- `GpuState`: SDL GPU resources (pipeline, shaders, textures, buffers)

### C API Pattern

All C API functions use opaque pointers (`koda_terminal_t*`, `koda_atlas_t*`, `koda_gpu_state_t*`). Memory is managed internally with paired create/free functions.

## Dependencies

- **ghostty**: Git submodule at `deps/ghostty` (SIMD disabled to avoid simdutf linking issues)
- **zig-msdf**: Downloaded from GitHub for MSDF glyph generation
- **SDL3**: Expected at `../SDL3-koda/` (patched custom build)

## Rendering Pipeline

1. Font atlas: TTF → MSDF generation → 512x512 RGBA texture
2. Frame render: Iterate cells → generate TextVertex mesh → GPU draw call
3. Shaders (`shaders/text.metal`): MSDF sampling with median filter for anti-aliased text

## File Formats

- `.koda-atlas`: Custom binary format (KODA magic + version + metrics + RGBA pixel data)
- Git LFS tracks: `*.ttf`, `*.otf`, `*.koda-atlas`, `*.ppm`, and other binary formats
