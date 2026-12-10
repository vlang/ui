#ifndef UI_H
#define UI_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ui_node ui_node;

typedef enum {
    UI_SCREEN, UI_VIEW, UI_LABEL, UI_IMAGE, UI_BUTTON, UI_CHECKBOX,
    UI_DROPDOWN, UI_TEXT_FIELD, UI_TEXT_AREA, UI_SCROLL, UI_SLIDER,
    UI_SWITCH, UI_TOGGLE_BUTTON, UI_OPENGL
} ui_kind;

typedef enum {
    UI_SCROLL_VERTICAL, UI_SCROLL_HORIZONTAL, UI_SCROLL_BOTH
} ui_scroll_mode;

typedef enum { UI_ALIGN_LEFT, UI_ALIGN_CENTER, UI_ALIGN_RIGHT } ui_align;
typedef enum { UI_VALIGN_TOP, UI_VALIGN_MIDDLE, UI_VALIGN_BOTTOM } ui_valign;

/* Flags are replaced as a group by ui_set_flags. */
enum {
    UI_NATIVE = 1u << 0,
    UI_DISABLED = 1u << 1,
    UI_HIDDEN = 1u << 2,
    UI_READONLY = 1u << 3,
    UI_SECURE = 1u << 4,
    UI_EMIT_CHANGE = 1u << 5,
    UI_BUTTON_BEHAVIOR = 1u << 6,
    UI_CLICKABLE = 1u << 7,
    UI_DRAGGABLE = 1u << 8,
    UI_PERSISTENT_SCROLLBARS = 1u << 9
};

/* Colors are 0xRRGGBB. Dimensions use logical pixels. */
typedef struct ui_box_style {
    uint32_t background;
    double radius;
    int transparent;
    uint32_t border_color;
    double border_left, border_top, border_right, border_bottom;
} ui_box_style;

typedef struct ui_text_style {
    uint32_t color;
    double size;
    const char *font_family;
    int bold, italic, underline, strikethrough;
    int align, valign;
    int lines; /* 0 means unlimited lines. */
} ui_text_style;

/* Build a fresh tree on each call. Handles live only during this callback.
 * All input strings are copied immediately; NULL means an empty string.
 * Event/key/scroll strings are borrowed for the duration of their callback. */
typedef ui_node *(*ui_build_fn)(void *user_data);
typedef void (*ui_event_fn)(void *user_data, const char *id);

typedef struct ui_config {
    const char *title;
    int width, height; /* 0 selects 800 x 600. */
    ui_build_fn build;
    ui_event_fn event; /* Optional. */
    void *user_data;
    ui_event_fn key; /* Optional normalized keyboard shortcuts. */
    ui_event_fn scroll; /* Optional scroll element ID. */
} ui_config;

#ifndef UI_IMPLEMENTATION

/* Call on the main thread. One window may run at a time. Returns 0 on
 * success, -1 on error; inspect ui_last_error. Runtime initialization is
 * automatic when the shared library loads. No V headers are needed. */
int ui_run(const ui_config *config);
/* Build and validate without opening a window; also useful for binding tests. */
int ui_validate(const ui_config *config);
const char *ui_last_error(void); /* Borrowed until the next API call/build. */
unsigned int ui_abi_version(void);

/* Tree construction: call only inside build. No manual allocation or free.
 * IDs identify mounted controls; keys identify children across rebuilds. */
ui_node *ui_create(int kind, const char *id, double x, double y,
                     double width, double height);
void ui_add(ui_node *parent, ui_node *child);
void ui_set_text(ui_node *node, const char *text);
void ui_set_key(ui_node *node, const char *key);
void ui_set_action(ui_node *node, const char *action);
void ui_set_tooltip(ui_node *node, const char *tooltip);
void ui_set_placeholder(ui_node *node, const char *placeholder);
void ui_set_image(ui_node *node, const char *path);
void ui_set_box_style(ui_node *node, const ui_box_style *style);
void ui_set_text_style(ui_node *node, const ui_text_style *style);
void ui_set_flags(ui_node *node, uint32_t flags);
void ui_set_checked(ui_node *node, int checked);
void ui_set_scroll_mode(ui_node *node, int mode);
void ui_set_slider(ui_node *node, double value, double min, double max,
                     double step, int vertical);
void ui_add_option(ui_node *node, const char *text);

/* Mounted controls: call on the UI thread, usually from event. Rebuilds
 * preserve local edits when their declared value has not changed. */
void ui_refresh(void);
void ui_quit(void);
void ui_bounds(double *width, double *height);
/* Copies UTF-8 into caller-owned memory, always NUL-terminating if capacity
 * > 0. Returns the required byte count INCLUDING NUL. Query with NULL, 0. */
size_t ui_get_text(const char *id, char *buffer, size_t capacity);
void ui_update_text(const char *id, const char *text);
void ui_focus(const char *id);
double ui_get_value(const char *id); /* Slider. */
void ui_update_value(const char *id, double value);
int ui_get_checked(const char *id); /* Checkbox, switch, toggle button. */
void ui_update_checked(const char *id, int checked);
void ui_scroll_to(const char *id, double x, double y);
void ui_get_scroll(const char *id, double *x, double *y);

/* Convenience constructors use the same exported ABI as ui_create. */
#ifdef __cplusplus
#define UI_ZERO_INIT {}
#else
#define UI_ZERO_INIT {0}
#endif

static inline ui_node *ui_screen(uint32_t background) {
    ui_node *n = ui_create(UI_SCREEN, NULL, 0, 0, 0, 0);
    ui_box_style s = UI_ZERO_INIT;
    s.background = background;
    ui_set_box_style(n, &s);
    return n;
}

static inline ui_node *ui_label(const char *id, const char *text,
                                 double x, double y, double w, double h) {
    ui_node *n = ui_create(UI_LABEL, id, x, y, w, h);
    ui_set_text(n, text);
    return n;
}

static inline ui_node *ui_button(const char *id, const char *text,
                                  double x, double y, double w, double h) {
    ui_node *n = ui_create(UI_BUTTON, id, x, y, w, h);
    ui_set_text(n, text);
    ui_set_flags(n, UI_NATIVE);
    return n;
}

static inline ui_node *ui_scroll(const char *id, int mode,
                                  double x, double y, double w, double h) {
    ui_node *n = ui_create(UI_SCROLL, id, x, y, w, h);
    ui_set_scroll_mode(n, mode);
    return n;
}

static inline ui_text_style ui_default_text_style(void) {
    ui_text_style s = UI_ZERO_INIT;
    s.color = 0x111111;
    s.size = 15;
    s.valign = UI_VALIGN_MIDDLE;
    s.lines = 1;
    return s;
}

static inline ui_box_style ui_default_box_style(void) {
    ui_box_style s = UI_ZERO_INIT;
    s.background = 0xffffff;
    return s;
}

#undef UI_ZERO_INIT

#endif /* UI_IMPLEMENTATION */

#ifdef __cplusplus
}
#endif
#endif
