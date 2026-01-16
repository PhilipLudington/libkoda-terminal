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
typedef struct koda_gpu_state koda_gpu_state_t;

/* Cursor style */
typedef enum koda_cursor_style {
    KODA_CURSOR_BLOCK = 0,
    KODA_CURSOR_UNDERLINE = 1,
    KODA_CURSOR_BAR = 2,
    KODA_CURSOR_BLOCK_HOLLOW = 3
} koda_cursor_style_t;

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

/* Get cursor style */
koda_cursor_style_t koda_terminal_get_cursor_style(koda_terminal_t* t);

/* Scrollback support */
void koda_terminal_scroll(koda_terminal_t* t, int delta);  /* positive = scroll up into history */
void koda_terminal_scroll_to_top(koda_terminal_t* t);
void koda_terminal_scroll_to_bottom(koda_terminal_t* t);
bool koda_terminal_is_scrolled_to_bottom(koda_terminal_t* t);

/* Selection support */
void koda_terminal_start_selection(koda_terminal_t* t, int col, int row);
void koda_terminal_update_selection(koda_terminal_t* t, int col, int row);
void koda_terminal_clear_selection(koda_terminal_t* t);
bool koda_terminal_has_selection(koda_terminal_t* t);
bool koda_terminal_is_cell_selected(koda_terminal_t* t, int col, int row);
uint8_t* koda_terminal_get_selected_text(koda_terminal_t* t, size_t* out_len);
void koda_terminal_free_text(koda_terminal_t* t, uint8_t* ptr, size_t len);

/* Font atlas creation/destruction */
koda_atlas_t* koda_atlas_create(const uint8_t* ttf_data, size_t len);
koda_atlas_t* koda_atlas_load(const char* path);
koda_atlas_t* koda_atlas_load_memory(const uint8_t* data, size_t len);
void koda_atlas_free(koda_atlas_t* a);

/* Font atlas metrics */
float koda_atlas_get_cell_width(koda_atlas_t* a);
float koda_atlas_get_cell_height(koda_atlas_t* a);
float koda_atlas_get_line_height(koda_atlas_t* a);

/* GPU state creation/destruction */
koda_gpu_state_t* koda_gpu_init(void* device, unsigned int swapchain_format);
void koda_gpu_free(koda_gpu_state_t* state);
bool koda_gpu_upload_atlas(koda_gpu_state_t* state, koda_atlas_t* atlas);

/* Rendering (pass SDL GPU handles) */
void koda_render_frame(
    koda_terminal_t* t,
    koda_atlas_t* a,
    koda_gpu_state_t* gpu_state,
    void* cmd_buffer,
    void* swapchain_texture,
    int screen_width,
    int screen_height,
    float scale  /* render scale factor (1.0 = atlas size, 0.5 = half size) */
);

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
