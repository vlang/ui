#include "ui.h"
#include <stdio.h>
#include <string.h>

typedef struct { int count; } Counter;

static ui_node *build(void *user_data) {
    Counter *app = (Counter *)user_data;
    char text[64];
    snprintf(text, sizeof text, "Count: %d", app->count);

    ui_node *screen = ui_screen(0xf4f6f8);
    ui_add(screen, ui_label("count", text, 20, 16, 240, 30));
    ui_add(screen, ui_button("increment", "Increment", 20, 56, 240, 40));
    return screen;
}

static void event(void *user_data, const char *id) {
    Counter *app = (Counter *)user_data;
    if (strcmp(id, "increment") == 0) app->count++;
    /* ui rebuilds automatically after events. */
}

int main(void) {
    Counter app = {0};
    ui_config config = {0};
    config.title = "Counter from C";
    config.width = 280;
    config.height = 120;
    config.build = build;
    config.event = event;
    config.user_data = &app;
    if (ui_run(&config) != 0) {
        fprintf(stderr, "%s\n", ui_last_error());
        return 1;
    }
    return 0;
}
