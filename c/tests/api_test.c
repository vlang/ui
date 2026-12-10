#include "ui.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct { int builds, mode; } TestState;

static ui_node *build(void *user_data) {
    TestState *state = (TestState *)user_data;
    state->builds++;
    ui_node *root = ui_screen(0x123456);
    if (state->mode == 1) return NULL;
    if (state->mode == 2) {
        ui_add(root, ui_label("duplicate", "one", 0, 0, 80, 24));
        ui_add(root, ui_label("duplicate", "two", 0, 24, 80, 24));
        return root;
    }
    if (state->mode == 3) {
        ui_node *a = ui_create(UI_VIEW, "a", 0, 0, 100, 100);
        ui_node *b = ui_create(UI_VIEW, "b", 0, 0, 100, 100);
        ui_add(a, b);
        ui_add(b, a);
        ui_add(root, a);
        return root;
    }
    if (state->mode == 4) {
        assert(ui_create(9999, "invalid", 0, 0, 1, 1) == NULL);
        return root;
    }
    if (state->mode == 5) {
        ui_node *a = ui_label(NULL, "one", 0, 0, 80, 24);
        ui_node *b = ui_label(NULL, "two", 0, 24, 80, 24);
        ui_set_key(a, "same");
        ui_set_key(b, "same");
        ui_add(root, a);
        ui_add(root, b);
        return root;
    }
    if (state->mode == 6) {
        ui_config nested = {0};
        nested.build = build;
        assert(ui_validate(&nested) == -1);
        return root;
    }
    if (state->mode == 7) {
        ui_node *child = ui_label(NULL, "one", 0, 0, 80, 24);
        ui_add(root, child);
        ui_add(root, child);
        return root;
    }
    if (state->mode == 8) {
        return ui_label("label", "not a screen", 0, 0, 80, 24);
    }
    if (state->mode == 9) {
        ui_set_scroll_mode(root, -1);
        return root;
    }

    for (int kind = UI_VIEW; kind <= UI_OPENGL; kind++) {
        char id[32];
        snprintf(id, sizeof id, "widget-%d", kind);
        ui_node *n = ui_create(kind, id, 0, kind * 30, 180, 24);
        assert(n != NULL);
        ui_set_text(n, "Hello, 世界 👋");
        ui_set_key(n, id);
        ui_set_action(n, id);
        ui_set_tooltip(n, "A tooltip");
        ui_set_placeholder(n, "Type here");
        ui_set_image(n, "image.png");
        ui_set_checked(n, 1);
        ui_set_flags(n, UI_EMIT_CHANGE);
        ui_box_style box = ui_default_box_style();
        box.background = 0x2468ab;
        box.radius = 6;
        box.border_color = 0x121212;
        box.border_left = 2;
        ui_set_box_style(n, &box);
        ui_text_style text = ui_default_text_style();
        text.font_family = "Helvetica";
        text.bold = 1;
        ui_set_text_style(n, &text);
        if (kind == UI_SCROLL) ui_set_scroll_mode(n, UI_SCROLL_BOTH);
        if (kind == UI_SLIDER) ui_set_slider(n, 50, 0, 100, 5, 1);
        if (kind == UI_DROPDOWN) {
            ui_add_option(n, "one");
            ui_add_option(n, "two");
        }
        ui_add(root, n);
    }
    return root;
}

int main(void) {
    assert(ui_abi_version() == 1);
    assert(ui_validate(NULL) == -1);
    assert(strstr(ui_last_error(), "required") != NULL);
    ui_config config = {0};
    assert(ui_run(&config) == -1); /* No callback: no window is opened. */
    TestState state = {0};
    config.build = build;
    config.user_data = &state;
    config.width = -1;
    assert(ui_validate(&config) == -1);
    config.width = 0;
    for (int i = 0; i < 50; i++) assert(ui_validate(&config) == 0);
    assert(state.builds == 50);
    const char *errors[] = {"", "handles", "duplicate element id", "cycle",
        "unknown widget", "duplicate sibling key", "already running",
        "one parent", "screen", "unknown scroll mode"};
    for (int mode = 1; mode <= 9; mode++) {
        state.mode = mode;
        assert(ui_validate(&config) == -1);
        assert(strstr(ui_last_error(), errors[mode]) != NULL);
    }
    state.mode = 0;
    assert(ui_validate(&config) == 0); /* Errors do not poison later builds. */
    assert(ui_last_error()[0] == '\0');

    /* Check mounted-state symbols and caller-owned string output without a UI. */
    char text[8] = "dirty";
    assert(ui_get_text("missing", NULL, 0) == 1);
    assert(ui_get_text("missing", text, sizeof text) == 1);
    assert(text[0] == '\0');
    text[0] = 'x';
    assert(ui_get_text("missing", text, 0) == 1);
    assert(text[0] == 'x');
    ui_update_text("missing", "text");
    ui_update_checked("missing", 1);
    ui_update_value("missing", 42);
    assert(ui_get_checked("missing") == 0);
    assert(ui_get_value("missing") == 0);
    ui_focus("missing");
    double x = -1, y = -1;
    ui_get_scroll("missing", &x, &y);
    assert(x == 0 && y == 0);
    ui_scroll_to("missing", 12, 34);
    ui_bounds(&x, &y);
    assert(x > 0 && y > 0);
    ui_bounds(NULL, NULL);
    ui_refresh();
    ui_quit();
    puts("C ABI tests passed");
    return 0;
}
