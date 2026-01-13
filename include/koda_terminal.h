/**
 * libkoda-terminal - Terminal emulation library for Koda
 *
 * Combines libghostty-vt for terminal emulation with MSDF text rendering.
 * Designed to be embedded in Swift/SwiftUI macOS applications via SDL3.
 */

#ifndef KODA_TERMINAL_H
#define KODA_TERMINAL_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Opaque types */
typedef struct koda_terminal koda_terminal_t;
typedef struct koda_atlas koda_atlas_t;

/* Terminal cell with character and attributes */
typedef struct koda_cell {
    uint32_t codepoint;
    uint32_t fg_color;  /* RGBA */
    uint32_t bg_color;  /* RGBA */
    uint8_t flags;      /* bold, italic, underline, etc. */
} koda_cell_t;

/* Terminal creation/destruction */
koda_terminal_t* koda_terminal_new(int cols, int rows);
void koda_terminal_free(koda_terminal_t* t);

/* Terminal input (from PTY stdout) */
void koda_terminal_write(koda_terminal_t* t, const uint8_t* data, size_t len);

/* Terminal resize */
void koda_terminal_resize(koda_terminal_t* t, int cols, int rows);

/* Terminal state queries */
int koda_terminal_get_cols(koda_terminal_t* t);
int koda_terminal_get_rows(koda_terminal_t* t);
int koda_terminal_get_cursor_x(koda_terminal_t* t);
int koda_terminal_get_cursor_y(koda_terminal_t* t);

/* Get cell at position (for rendering) */
koda_cell_t koda_terminal_get_cell(koda_terminal_t* t, int col, int row);

/* Font atlas creation/destruction */
koda_atlas_t* koda_atlas_create(const uint8_t* ttf_data, size_t len);
koda_atlas_t* koda_atlas_load(const char* path);
void koda_atlas_free(koda_atlas_t* a);

/* Rendering (pass SDL GPU device handle) */
void koda_render_frame(koda_terminal_t* t, koda_atlas_t* a, void* gpu_device);

/* Key encoding for input (returns bytes to send to PTY stdin) */
size_t koda_encode_key(
    uint32_t keycode,
    uint32_t modifiers,
    uint8_t* out_buffer,
    size_t out_buffer_size
);

#ifdef __cplusplus
}
#endif

#endif /* KODA_TERMINAL_H */
