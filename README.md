# libkoda-terminal

A Zig library providing terminal emulation with hardware-accelerated MSDF text rendering for the [Koda Terminal](https://github.com/PhilipLudington/KodaTerminal) macOS application.

## Overview

libkoda-terminal combines three core components:

- **[libghostty-vt](https://github.com/ghostty-org/ghostty)**: VT terminal emulation with full escape sequence parsing
- **[zig-msdf](https://github.com/PhilipLudington/zig-msdf)**: Multi-channel signed distance field font rendering for crisp, scalable text
- **SDL3 GPU API**: Hardware-accelerated rendering via Metal on macOS

The library exposes a C API for integration with Swift/SwiftUI applications.

## Building

Requires Zig 0.14.0 or later.

```bash
# Build the static library
zig build

# Run tests
zig build test

# Build the atlas generator tool
zig build generate-atlas
```

Output: `zig-out/lib/libkoda-terminal.a`

### Generating Font Atlases

Pre-build MSDF font atlases from TTF files:

```bash
zig build generate-atlas -- /path/to/font.ttf output.koda-atlas
```

## C API

The library provides opaque pointer types with paired create/free functions:

```c
#include "koda_terminal.h"

// Create terminal (80x24)
koda_terminal_t* term = koda_terminal_new(80, 24);

// Feed PTY output to terminal
koda_terminal_write(term, data, len);

// Query terminal state
int cols = koda_terminal_get_cols(term);
koda_cell_t cell = koda_terminal_get_cell(term, col, row);

// Load font atlas
koda_atlas_t* atlas = koda_atlas_load("font.koda-atlas");

// Initialize GPU state (pass SDL GPU device)
koda_gpu_state_t* gpu = koda_gpu_init(sdl_device, swapchain_format);
koda_gpu_upload_atlas(gpu, atlas);

// Render frame
koda_render_frame(term, atlas, gpu, cmd_buffer, texture, width, height, scale);

// Cleanup
koda_terminal_free(term);
koda_atlas_free(atlas);
koda_gpu_free(gpu);
```

### Key Features

- Terminal state: cursor position, cell content, colors, text attributes
- Scrollback buffer with history navigation
- Text selection with clipboard support
- Keyboard input encoding for PTY
- Multiple cursor styles (block, underline, bar, hollow)

## Architecture

```
PTY output -> koda_terminal_write() -> ghostty VT parser -> screen state
                                                                 |
                                                                 v
SDL GPU <- koda_render_frame() <- vertex generation <- koda_terminal_get_cell()
```

### File Structure

```
src/
  lib.zig           # C API exports
  terminal.zig      # ghostty-vt wrapper
  renderer.zig      # SDL3 GPU rendering with MSDF
  sdl.zig           # SDL3 GPU Zig bindings
  generate_atlas.zig # Font atlas CLI tool
shaders/
  text.metal        # MSDF text rendering shader
include/
  koda_terminal.h   # C header
```

## Dependencies

- **ghostty**: Git submodule at `deps/ghostty`
- **zig-msdf**: Fetched from GitHub via build.zig.zon
- **SDL3**: Expected at `../SDL3-koda/` (custom build)

## License

MIT
