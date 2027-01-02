# ui

<img width="1508" height="1043" alt="image" src="https://github.com/user-attachments/assets/fb335b0a-ea55-4c66-8e69-b700f0a402d9" />


<img height="280" alt="image" src="https://github.com/user-attachments/assets/0fb17bf1-ba64-4d70-bba9-76e08069e009" />


`ui` is a compact declarative UI module for V. It uses retained native controls
on macOS, iOS, and Windows and a custom immediate-mode `gg` renderer on Linux,
the BSDs, and Android.

The Linux and BSD backends draw and handle widgets directly through
`gg`/Sokol; they have no GTK dependency.

The V API includes responsive Flex and Grid placement with intrinsic text
measurement. See the [layout guide](docs/modern-layout.md) and
[responsive example](examples/responsive_layout/main.v).

You can also build desktop ui apps in C or any language with a C FFI. Build
the shared library and the C counter with `make c-example`; the standalone
header is [`c/ui.h`](c/ui.h). See the [C API guide](c/README.md) for the build
callback, widget constructors, state access, ownership rules, and a Python
`ctypes` example. Application code needs no V compiler once the library is built.

macOS and Windows use native widgets by default. Pass the compile-time define
`-d ui_custom_rendering` to use the same custom `gg` renderer there instead:

```sh
v -d ui_custom_rendering run examples/users/main.v
```

## Requirements

`ui` needs V 0.5.2 or newer. The module is split across `core/`, `appkit/`,
`uikit/`, `windows/`, and `linux/` through the `subdirs` field of `v.mod`, and
older compilers ignore that field. Run `v up` if `import ui` fails.

The custom renderer (Linux, the BSDs, Android and `-d ui_custom_rendering`) uses
the `text.shape` fonts of the current `gg` and needs a V build from 2026-12-16 or
later (commit `3f1f4038da`), which is newer than the 0.5.3 release.

`v.mod` also declares `value_semantics: true`: ui is written for V's value
semantics, so programs built with `-ownership` can import it like the standard
library, without move checks inside ui. Compilers older than V commit
`e83d5a08` (2026-12-09) cannot read that field; update V if `import ui` fails.

FreeBSD, OpenBSD, NetBSD, and DragonFlyBSD share the custom `gg` renderer with
Linux, drawing through X11: the X11 client libraries (`libX11`, `libXcursor`,
`libXi`, `libXrandr`) and OpenGL have to be installed, and stock V's sokol
module already supplies each BSD's include and library paths.

To use `ui` from a project outside this repository, install it with
`v install ui`, or link a clone into `~/.vmodules`:

```sh
ln -s "$(pwd)" ~/.vmodules/ui
```

`ui` was developed as `vlang/ui2` before it replaced the original `vlang/ui`,
which is kept in the
[`ui-old`](https://github.com/vlang/ui/tree/ui-old) branch. To port code
written against `ui2`, replace `import ui2` with `import ui` and `ui2.` with
`ui.`; the `-d ui2_custom_rendering` and `-d ui2_headless` defines are now
`-d ui_custom_rendering` and `-d ui_headless`, the `UI2_*` environment
variables are now `UI_*`, and the C API in `c/ui.h` uses the `ui_`/`UI_`
prefix and builds `libui`.

## State and identity

- `Element.id` identifies a mounted control for `text`, `set_text`, `focus`, and
  other lookup APIs.
- `Element.key` identifies a child during reconciliation. Keys must be unique
  among siblings; IDs must be unique in the tree. Renderers validate both before
  changing native state.
- `Element.action_id` identifies the emitted action and falls back to `id`.
  VML `on_tap` and `on_change` populate `action_id` without replacing `id`.

Text inputs use controlled-on-change semantics: changing the declared `text`
applies that value, while a refresh with the same declaration preserves the
current native/local edit, selection, focus, and (on native controls) input
method composition. Use `set_text` for an explicit imperative replacement.

The custom renderer is demand driven: it builds on demand and reuses its tree
while idle, `ui.WindowOptions{refresh: .continuous}` restores the historical
per-vsync rebuild loop, and `refresh: .manual` suppresses all drawing between
explicit asks. See
[render scheduling](docs/render-scheduling.md) for invalidation, worker
delivery, window lifecycle and the acceptance fixture.

On Linux, ui links against EGL and OpenGL. The default
`gl_load: .prefer_llvm_free` checks installed EGL vendors in subprocesses
when several are available. It pins the first vendor that can create a window
context without loading libLLVM. If none qualifies, glvnd selects the driver
as usual. A driver such as Mesa's LLVMpipe still loads LLVM when it renders.

`gl_load: .auto` uses standard glvnd probing. `gl_load: .mesa_only` and
`gl_load: .gpu_only` try to pin a working Mesa or non-Mesa driver respectively.
`UI_GL_VENDOR` overrides the window option at runtime. Explicit
`__EGL_VENDOR_LIBRARY_FILENAMES` and `__EGL_VENDOR_LIBRARY_DIRS` take precedence.

## Widget animations

Animations target a mounted element by `id` and are applied after each
declarative build, so they work with both V-built and VML-built trees. The
native and custom backends schedule frames while the animation is active. The
custom renderer returns to idle when the animation completes.

```v
move := ui.animation(
	duration: 0.75
	transition: .in_out_cubic
	x: 320
	y: 180
	rotation: 90
)
move.start('tile')
```

The original shorthand targets are `x`, `y`, `width`, `height`, `rotation`,
`background`, `corner_radius`, `text_color`, `text_background`, `font_size`,
and `padding_left`. For any other numeric or color property on `Element` or
its visual styles, use typed property targets. They accept concise names where
unambiguous and dotted paths for nested styles:

```v
ui.animation(
	duration: 0.3
	properties: [
		ui.animation_number_property('value', 75),
		ui.animation_number_property('slider_style.thumb_size', 28),
		ui.animation_color_property('slider_style.thumb_color', 0xf97316),
		ui.animation_color_property('box.border_color', 0x0ea5e9),
	]
).start('volume')
```

This covers numeric geometry, text metrics, slider state and chrome, switch
colors, borders, and toggle-button selected styles. Use
`is_animatable_property(name, kind)` to validate a property name before
constructing an animation. Strings, booleans, enums, child lists, and callback
fields are deliberately not interpolated. `duration` and `step` use seconds.
All of Kivy's named linear, sine, quadratic, cubic, quartic, quintic,
exponential, circular, back, elastic, and bounce transitions are available;
`transition_fn` accepts a custom `fn (f64) f64` curve.

Use `+` or `sequence(...)` to run definitions in order and `parallel(...)` to
run them together:

```v
there_and_back := ui.animation(duration: 0.4, x: 320) +
	ui.animation(duration: 0.4, x: 20)
pulse := ui.parallel(
	ui.animation(duration: 0.25, width: 140, height: 140),
	ui.animation(duration: 0.25, background: u32(0x60a5fa)),
)

there_and_back.repeating().start('tile')
pulse.start('badge')
```

`stop_animation` emits a `.complete` callback while `cancel_animation` does
not; their property-specific and all-widget variants follow the same rule.
Both retain the values currently on screen, as does natural completion.
`clear_animation(id)` releases those retained values and returns the element to
its declaration. Query `animation_info(id)` for status and progress, or attach
one callback for `.start`, `.progress`, and `.complete` with `on_event` or
`with_event_handler`.

## Typed VML models

`run_vml[T]` parses the document once, owns a model for the window, and exposes
its public fields as `app`:

```v
ui.run_vml[App](
    source: $embed_file('app.vml').to_string()
    model: App{}
    title: 'My app'
    width: 780
    height: 420
)!
```

For VML that ships with the application, the v3 compiler can lower the document
straight to V expressions that construct `ui.Element` values. Name the model
parameter `app`, use `$vml` in a build function, and pass it to
`run_compiled_vml`:

```v
fn build(app &App) ui.Element {
    return $vml('app.vml')
}

fn main() {
    ui.run_compiled_vml[App](
        model: App{}
        build: build
        title: 'My app'
        width: 780
        height: 420
    )!
}
```

`$vml` reads and validates the document during compilation, then emits direct
element constructors and V loops for repeaters. Refreshes evaluate model
expressions and build the element tree without parsing VML or interpreting an
expression AST. Typed actions and `bind.text`/`bind.checked`/`bind.active`/
`bind.value` are handled by the compiled runner. Keep using `run_vml` when the
VML source must be loaded or edited at runtime.

The compile-time form currently requires the v3 compiler. The included benchmark
caches parsing for the runtime-VML baseline, so it compares steady-state tree
building rather than charging runtime VML for repeatedly parsing the file:

```sh
/path/to/vnew -nocache -prod \
    -path "$(dirname "$PWD")|@vlib|@vmodules" \
    -o /tmp/ui-vml-build-bench benchmarks/vml_build/main.v
/tmp/ui-vml-build-bench
```

Ordinary properties are one-way expressions. `bind.text` and `bind.checked`
write control edits back to a public mutable model field, including nested struct
paths such as `bind.text: app.profile.name`. Every field along the path must be
public and mutable. Boolean and numeric bindings validate the leaf field type.
Public model methods with no arguments, one `int`, or one `string` argument can be used as
actions:

```vml
TextField { bind.text: app.name }
Button {
    text: "Add"
    enabled: app.users.len < app.max_users
    on_tap: app.add_user()
}
```

On macOS, set `native: true` on a `Button` (or wrap a V-built button with
`with_native_style`) to let AppKit own its bezel, font, hover, and pressed
appearance. Its declared colors remain the fallback for the custom renderer.

Runtime VML event handlers (`run_vml` and `VmlApp`) can also assign an ordinary
VML expression to a public mutable top-level model field, which is useful for
simple state transitions that do not need a dedicated model method:

```vml
Button { text: "Home" on_tap: app.screen_name = "home" }
```

Action arguments and assignment values are evaluated when the event is
dispatched, after any two-way binding on that event has written the control
value into the model.

Expressions support property paths, arithmetic, comparisons, boolean operators,
conditionals, parentheses, and string interpolation. They are side-effect-free
outside event handlers; calls and assignments are restricted to event handlers.
Unknown model paths, non-writable binding targets, and invalid action signatures
fail document loading.

Compile-time `$vml` supports typed method actions and two-way bindings, but not
event assignments; use a public model method for those transitions.
Validation traverses every expression branch and repeater item schema without
executing expressions against the model's initial values.

Use a keyed `Repeater` for model collections. `item` and `index` are scoped to
each instance, and the evaluated key becomes `Element.key` for reconciliation:

```vml
Repeater {
    model: app.users
    key: item.id

    Label { text: "${item.name}" }
}
```

## Custom buttons

A `Button` can be styled directly in VML. Leave `native` unset when the
application should own its colors and shape; `native: true` requests the
standard native-style appearance instead. For one shared look across many
buttons, prefer a sheet rule (`Button.primary { ... }` in a `Style` block
or the global sheet, matched with `class: primary`) over repeating props —
see [Styling](#styling).

```vml
Button {
    id: save
    text: "Save"
    on_tap: app.save()
    x: 20
    y: 20
    width: 120
    height: 40
    background: #2563EB
    border_color: #1D4ED8
    border_width: 1
    corner_radius: 8
    color: #FFFFFF
    bold: true
}
```

When the button needs arbitrary content rather than a single caption, compose
it from a `Rectangle` (or `View`) and opt the container into button activation
with `button_behavior: true`. The whole rectangle is the activation target;
noninteractive children such as its `Label` do not block the tap:

```vml
Rectangle {
    id: save_card
    button_behavior: true
    on_tap: app.save()
    x: 20
    y: 20
    width: 180
    height: 56
    background: #2563EB
    corner_radius: 8
    cursor: "pointing_hand"

    Label {
        text: "Save changes"
        x: 16
        y: 16
        width: 148
        height: 24
        align: center
        color: #FFFFFF
        bold: true
    }
}
```

`button_behavior` emits the ordinary `on_tap` action once when a press starts
on the element and is released inside without becoming a drag or scroll
gesture. It also gives the composite the default accessibility role `button`
and derives its accessibility label from the first visible, noninteractive
descendant with a label or text; set `accessibility_role` or
`accessibility_label` explicitly to override those defaults.

This adds activation semantics without requesting a native bezel or pressed
visuals—the rectangle and its children remain application-drawn. The native
Windows backend exposes the composite as a focusable button to accessibility
tools and supports Enter/Space activation; the other renderers do not add
native keyboard focus treatment. Use `Button` when a platform-drawn bezel and
pressed state are required.

This is deliberately separate from `clickable: true`. A clickable view is a
low-level pointer surface that reports `pointer:down:...` and `pointer:up:...`
events (and can be combined with `draggable`) for code that needs coordinates
or gesture phases. Use `button_behavior` for a normal action-bearing composite
control. If both flags are set, the surface emits the raw pointer phases and
then its ordinary action after a successful tap.

### Hover

`hoverable: true` (or `ui.with_hover(el)`) makes any element report
`pointer:enter:<action>:<x>:<y>` when the pointer comes over it and
`pointer:leave:...` when it goes, so a hover card can open or a row can
highlight. `ui.parse_pointer_event(event)` decodes these and the other
pointer phases, including actions that contain colons.

Hover follows the CSS `:hover` rule on AppKit, Windows and the custom renderer
alike: an element is hovered while the topmost element under the pointer is it
or one of its descendants. Moving onto a child keeps its hoverable ancestors
hovered, an element covered by another one is not hovered, and hover is checked
again after every render, so content moving under a still pointer is reported
too. Leaves are reported innermost first and enters outermost first. Touch
platforms (iOS, Android) have no hover.

To reuse that style, put the defaults in a sibling VML module. `PrimaryButton`
can live in `PrimaryButton.vml` or the conventional snake-case
`primary_button.vml`:

```vml
module PrimaryButton

Button {
    height: 40
    background: #2563EB
    border_color: #1D4ED8
    border_width: 1
    corner_radius: 8
    color: #FFFFFF
    bold: true
}
```

Import the module from `app.vml` and set the instance-specific properties.
Properties on an instance override the module defaults:

```vml
import PrimaryButton

Screen {
    PrimaryButton {
        id: save
        text: "Save"
        on_tap: app.save()
        x: 20
        y: 20
        width: 120
    }
}
```

A reusable composite can put only the interactive surface in its module and
accept its visible content as instance children. For example,
`action_surface.vml` can contain:

```vml
module ActionSurface

Rectangle {
    button_behavior: true
    height: 56
    background: #2563EB
    corner_radius: 8
}
```

The importing document supplies the action and any combination of labels,
images, or decorative rectangles:

```vml
import ActionSurface

Screen {
    ActionSurface {
        id: save_card
        on_tap: app.save()
        x: 20
        y: 20
        width: 180

        Label {
            text: "Save changes"
            x: 16
            y: 16
            width: save_card.width - 32
            height: 24
            align: center
            color: #FFFFFF
            bold: true
        }
    }
}
```

VML imports require a file path so they can resolve sibling modules. Use the
file-backed runtime API instead of passing an embedded source string:

```v
ui.run_vml_file[App](
    source_path: os.join_path(os.dir(@FILE), 'app.vml')
    model: App{}
    title: 'My app'
    width: 400
    height: 300
)!
```

The other file-backed entry points are `new_vml_app_file` and
`element_from_vml_model_file`. Source-string `run_vml` and compile-time `$vml`
do not expand imports. Imported VML files are read at runtime, so deploy them
beside the document that imports them.

In V code, the equivalent reusable control is an ordinary function returning
an `Element`:

```v
fn primary_button(id string, title string, frame ui.Rect) ui.Element {
    return ui.button(
        id,
        title,
        frame,
        ui.BoxStyle{
            bg: 0x2563eb
            radius: 8
            border_color: 0x1d4ed8
            border_left: 1
            border_top: 1
            border_right: 1
            border_bottom: 1
        },
        ui.TextStyle{
            color: 0xffffff
            bold: true
        },
    )
}
```

A button emits its `id` by default. Wrap it with `with_action` when its lookup
identity and action name should differ; `button_with_image`, `with_tooltip`, and
`with_native_style` can be composed in the same way.

For arbitrary child elements, use `button_view` instead. Child frames are
relative to the view, just as they are for an ordinary `view`:

```v
fn save_card(id string, action string, frame ui.Rect) ui.Element {
    caption := ui.label(
        '${id}_caption',
        'Save changes',
        ui.rect(16, 16, frame.width - 32, 24),
        ui.TextStyle{ color: 0xffffff, bold: true, align: .center },
    )
    return ui.with_action(
        ui.button_view(
            id,
            frame,
            ui.BoxStyle{ bg: 0x2563eb, radius: 8 },
            [caption],
        ),
        action,
    )
}
```

`with_button_behavior(existing_view)` is the modifier form when the composite
already exists. `button_view` and `with_button_behavior` leave the raw
`clickable` flag unset.

## Box effects

`BoxStyle` can fade, shade and color a box beyond its solid `bg`:

```v
card := ui.view('card', ui.rect(20, 20, 280, 160), ui.BoxStyle{
	bg:     0xffffff
	radius: 12
	shadow: ui.box_shadow(0x000000, 0.18, 24, 8) // color, opacity, blur, y offset
}, children)

backdrop := ui.view('backdrop', ui.rect(0, 0, w, h), ui.BoxStyle{
	bg:      0x000000
	opacity: 0.4 // the fill only; borders and children keep theirs
}, [])

banner := ui.view('banner', ui.rect(0, 0, w, 120), ui.BoxStyle{
	gradient: ui.linear_gradient(90, ui.gradient_stop(0x2563eb, 0),
		ui.gradient_stop(0x9333ea, 1))
}, [])
```

- `opacity` (0 to 1) fades the fill and nothing else.
- `gradient` replaces `bg` on a view with a linear gradient: `angle` in degrees
  (0 runs left to right, 90 top to bottom) and two or more stops, each with a
  position from 0 to 1 and an optional opacity. Like CSS `linear-gradient`, it
  spans the box corner to corner along its angle. Buttons keep their solid fill
  (a native button draws its title beneath any gradient layer); make a gradient
  button from a view with `button_behavior`.
- `shadow` draws a drop shadow beneath the box: `color`, `opacity`, `blur`,
  offset `x`/`y` and `spread`, as in CSS `box-shadow`. A box that casts a shadow
  does not clip its children to its rounded corners on AppKit and UIKit, since a
  layer masking to its bounds masks its shadow away too.

All three are animatable through `animation_number_property('box.opacity', ...)`
and the like. AppKit and UIKit use CoreAnimation (`NSShadow`/layer shadows and a
`CAGradientLayer`), and the custom renderer draws them itself. Windows draws
fill opacity and gradients with `AlphaBlend` and `GradientFill`, but not a
gradient's per-stop opacity, and it draws no shadows: Win32 child windows cannot
paint outside themselves. Screenshots taken with `UI_SCREENSHOT_PATH` on AppKit
do not show CoreAnimation shadows, which `cacheDisplayInRect:` does not render.
Set `UI_SCREENSHOT_DELAY` to a number of seconds to capture that long after
launch instead of on the first frame, for content that loads asynchronously.

## Styling

`ui` stylesheets (`vss`) bring QSS/CSS-style rules to every backend:
type, `#id` and `.class` selectors, `:hover`/`:disabled` states, `@media`
and `@container` queries, variables, and light/dark blocks. The cascade is
theme tokens, then the global sheet, then per-subtree scopes, then inline
`BoxStyle`/`TextStyle` — which always win, so adopting a sheet never breaks
existing builders. Rules index by subject at parse time, so large sheets
stay cheap; see [docs/stylesheet.md](docs/stylesheet.md) for the full
guide.

```v
ui.set_global_stylesheet(ui.parse_stylesheet('
@accent: #2563eb;
light { @bg: #f1f5f9; @ink: #172033; }
dark  { @bg: #172033; @ink: #f8fafc; }
Button { background: @accent; color: white; border-radius: 6px; }
Button:hover { opacity: 0.92; }
Button:disabled { opacity: 0.4; }
Label.title { font-size: 22px; font-weight: bold; }
@media (max-width: 560px) { Label.title { font-size: 18px; } }
') or { panic(err) })
```

`examples/stylesheet_demo` is the first tour, `examples/stylesheet_gallery`
the deep showcase, `examples/stylesheet_responsive` splits layout (V) from
style (sheet), `examples/stylesheet_theme` is a variable-driven
accent/mode studio, and `examples/stylesheet_plugins` wires every plugin
hook to a live-reloaded sheet. `with_platform_design` presets cover the
common per-OS looks (glass on macOS/iOS, Material on Android, one design
everywhere when forced), VML documents style themselves with in-document
`Style` blocks (`examples/counter`), composite components expose
styleable part classes, and VSS now drives ui's animation runtime via
`transition:` and `@keyframes`/`animation:`. The full guide — selectors, specificity, every property,
media/container reference, scoping, the DSL, plugins, lint, dark mode,
platform adaptation, VML styling, component classes, migration and
troubleshooting — is [docs/stylesheet.md](docs/stylesheet.md).

## Backend capabilities

Call `control_support(kind)` to query support. macOS implements every shared
control kind. iOS implements every kind, with text areas reported as `partial`
because rich runs are currently rendered as plain text. Linux, the BSDs,
Android, and opt-in custom desktop builds implement every kind through custom
rendering; dropdowns and text areas are `partial` because the dropdown list is
drawn by the renderer instead of a native menu and rich text-area runs are
rendered as plain text.

A button marked `native` asks the platform for the standard bezel and hands it
the interaction styling. AppKit and Win32 supply theirs; the custom renderer
draws one, including a pressed shade while the pointer is held on it, so the
button does not come out as a bare caption. A button the application gave its
own background keeps it, since the platform styling stops where the
application's own begins.

Box-backed elements (`Rectangle`/`View`, `Button`, `Scroll`, `Dropdown`,
`TextField`, and `TextArea`) can draw each border edge independently. Widths use
the same logical units as frames and corner radii, so native and custom
renderers scale them with the rest of the element:

```vml
Rectangle {
    background: #10131F
    border_color: #28314A
    border_left: 1
    border_top: 1
    border_right: 1
    border_bottom: 0
}
```

Set `transparent: true` to omit a box's fill. It also works on the root
`Screen`; a transparent screen reveals the desktop when its native host window
is configured for transparency, as demonstrated by `examples/custom_window`.

`border_width` is shorthand for all four edges; an explicitly declared edge
overrides it. The equivalent V API fields live directly on `BoxStyle`.

Images load from `image_path` on every backend. The custom renderer caches
decoded images. Scroll viewports clip both drawing and hit testing.

The Windows backend uses retained Win32 `BUTTON`, `EDIT`, `COMBOBOX`, `STATIC`,
and custom container windows. Its image control currently loads BMP files and
its text area is plain-text, so those two controls report `partial` support.

Shared state includes `hidden`, `enabled`, `accessibility_role`,
`accessibility_label`, and `accessibility_value`. Native backends expose these
through AppKit/UIKit. Roles use ARIA names (`button`, `checkbox`, `tab`,
`progressbar`, `navigation`, …); AppKit maps them onto its own roles, passes
`AX…` roles through unchanged, and leaves a view's native role in place for a
name it has no role for. Standard Windows controls expose their native name and
value; `button_behavior` views also expose a native button role, generated
label, keyboard focus, and accessibility activation. Other explicit Windows
accessibility role/value overrides are not yet implemented.
`autocorrect` and `padding_left` configure applicable mobile text inputs.

## Visual IDE

UI Studio in [`ide/`](ide/) is a Delphi/Lazarus-style WYSIWYG form designer
written in V with UI itself. It includes a component palette, draggable and
resizable controls, object tree and inspector, undo/redo, VML source editing,
live preview, project save/open, `main.v` generation, and a build messages pane.

```sh
v run ide
```

See [`ide/README.md`](ide/README.md) for the supported visual document shape
and workflow.

## Message boxes

`message_box(...)` shows the operating system's own modal alert and blocks until
the user answers it:

```v
choice := ui.message_box(
	title:   'Save changes?'
	text:    'The document has unsaved edits.'
	style:   .question
	buttons: .yes_no_cancel
)
```

`title` is the short heading and `text` the body. macOS renders them as an
`NSAlert` message and informative text, Windows as a `MessageBoxW` caption and
body, and the Linux and BSD desktops as their own `zenity` or `kdialog` dialog
— `kdialog` first under KDE and Plasma. iOS presents a `UIAlertController` and
pumps the run loop so the call stays synchronous like the desktop backends.
`alert(title, text)` and `confirm(title, text)` wrap the two common cases.

Android has no alert this layer can drive without a JVM callback, so
`message_box_supported()` returns `false` there and `message_box` answers as if
the dialog had been dismissed. Dismissal always reports the non-destructive
result: `cancel` where the button set has one, otherwise `no`, or `ok` for a
single-button alert.

`custom_message_box(...)` is the separate, hand-drawn alternative: a dimmed
overlay with a rounded card that stays inside the window and never blocks. Flip
its `hidden` field from the button events instead of reading a return value. It
is also available from VML as `MessageBox`, whose `Button` children become the
card's actions:

```vml
MessageBox {
    id: overlay
    hidden: !app.visible
    title: "Hello World"
    text: "This message came from the ui example."

    Button { id: close_message text: "OK" on_tap: app.close_message() }
}
```

## Window chrome

`set_window_chrome(.hidden_titlebar)` lets the application draw its own title
bar: content runs to the top edge of the window. macOS keeps its close,
minimize and zoom buttons over the content's leading corner
(`window_controls_leading_inset()` is how much room they take); Windows removes
the caption but keeps the resizable border, and `window_draws_own_controls()`
says the application draws the window buttons.

```v
fn on_event(event string) {
	if ev := ui.parse_pointer_event(event) {
		if ev.phase == 'down' && ev.action == 'titlebar' {
			ui.start_window_drag() // the platform moves the window
		}
	}
	match event {
		'minimize' { ui.minimize_window() }
		'maximize' { ui.toggle_maximize_window() }
		'close' { ui.quit() }
		else {}
	}
}
```

`start_window_drag` only works while a press is being handled, so give the
title bar `clickable: true` (or `draggable`) and call it on `pointer:down`.
`window_is_maximized` tells a maximize button which icon to show. These work
for native and custom-rendered windows on macOS and Windows; Linux, the BSDs,
Android and iOS keep their own frame and the calls report false.

`start_window_drag` moves the window whose handler calls it. The others act on
the main window, also from a handler of a secondary one.

The window does not exist until `run_window` starts, so hide the title bar
from a zero-second timer set up before it; the timer runs during the first
build, and the rebuild it asks for lays the window out at its new size:

```v
ui.after(0, fn [mut app] () {
	app.chrome_hidden = ui.set_window_chrome(.hidden_titlebar)
})
ui.run_window(...)
```

Pointer events carry no click count, and a press in a hidden title bar does
not zoom the window on its own, so detect the double click yourself (the
`title_bar` component's `title_bar_event` does) and call
`toggle_maximize_window`.

`set_dock_icon_visible(false)` keeps an application out of the macOS Dock and
the Cmd-Tab switcher while its windows still open and take focus. Call it before
`run_window` in a helper process that shows a window for another application.
With `-d ui_custom_rendering` the icon may still show briefly while the window
launches. Platforms without a Dock report false.

`set_window_always_on_top(true)` keeps the application's windows above those of
other applications on macOS and Windows; `false` returns them to the normal
order. It may be called before `run_window`. Hidden and borderless windows and
`show_embedded_panel` panels follow it too; on macOS a window on a level of its
own keeps it. A window the application opens itself afterwards starts at the
normal level, so call it again for that one.
Other platforms report false.

Window order and keyboard focus are independent. Call
`keep_application_focus(true)` on the UI thread while a visible window
needs keyboard focus, then `keep_application_focus(false)` to release it.
The native macOS backend requests application activation. Windows asks the
system to block foreground changes by other processes until user input
releases the lock. The desktop can decline either request.

## Secondary and modal windows

`open_window` opens another window in the same process, with its own element
tree, and returns at once. `run_modal_window` returns only once its window has
closed; the others take no input meanwhile, but keep drawing:

```v
fn open_settings(mut app App) {
	app.settings = ui.open_window(
		title:  'Settings'
		width:  480
		height: 320
		build:  app.build_settings
		event:  fn [mut app] (event string) {
			app.on_settings_event(event)
			ui.main_window().refresh() // show the change there as well
			if event == 'done' {
				ui.close_window() // closes the settings, not the application
			}
		}
		closed: app.settings_closed
	) or { return }
}
```

Only the AppKit backend can do this: `secondary_windows_supported()` reports
false elsewhere, where `open_window` returns none and `run_modal_window` false.
Call both on the UI thread, after `run_window` has opened the main window.

- **Which window a call acts on.** While a window's handler runs, `text`,
  `set_text`, `focus`, `bounds`, `refresh`, `request_refresh`, `on_drop`,
  animations, field errors and the like mean that window, so IDs only have to be
  unique within it. Everywhere else, including `after` callbacks and menu events,
  they mean the main window.
- **Handles.** `open_window` returns a `Window` with `refresh` (from any thread),
  `show`, `close` and `is_open`, all safe after the window has closed.
  `main_window()` is the handle of the main window, on every backend.
- **Closing.** `close_window()` closes the window whose handler is running; in the
  main window it quits the application. Closing the main window closes the others.
  `closed` runs in each case, except that `quit()` ends the application without it.
- **Modal windows.** Do not open one while building a tree: that window could not
  draw until the modal one closed.

## Timers

`after` runs a callback on the UI thread once a delay has passed and then
rebuilds the window, so a notification can dismiss itself or a search can
debounce without the application owning a thread:

```v
toast := ui.after(4, fn [mut app] () {
	app.toast_visible = false
})
ui.cancel_timer(toast) // call it off, e.g. when the user dismisses it first
```

Callbacks run where widget animation callbacks do, between building the
declared tree and rendering it (with AppKit, right after that frame is
rendered), and a refresh is requested so whatever they change is drawn next.
`timer_pending(id)` reports whether a callback has yet to run. A negative or
non-finite delay runs at the next build. Callbacks act on the main window, even
when a secondary window's handler set the timer.

## Clipboard

`set_clipboard_text` replaces the system clipboard with plain text and
`clipboard_text` reads it back (`none` when it holds no text). Text fields
keep their own copy and paste; these are for copying anything else, such as
the contents of a code block.

```v
if !ui.set_clipboard_text(token) {
	// no clipboard this platform can reach
}
pasted := ui.clipboard_text() or { '' }
```

`set_clipboard_image(path)` copies the image in a file, for a Copy Image
command. It works on macOS and reports `false` on other platforms, or when the
file cannot be decoded, in which case the clipboard keeps its contents.

macOS uses `NSPasteboard`, iOS `UIPasteboard` and Windows the Win32 clipboard,
for native and custom-rendered windows alike. Linux and the BSDs drive
`wl-copy`/`wl-paste` under Wayland, or `xclip` or `xsel` under X11, so one of
them has to be installed; Android has no clipboard this layer can reach. Check
`clipboard_supported()` before offering a copy action.

## Composable components

`ComponentVariant` merges reusable box and text styles with a caller's base
styles. `composable_button`, `composable_card`, and `composable_input` build
controls from variants and caller-supplied children. `component_variant_presets()`
provides default, secondary, destructive, outline, ghost, and link variants.

Nonzero, nondefault variant values override the base automatically. Use the
typed `box_fields` and `text_fields` lists to explicitly apply zero, false,
empty, or default values:

```v
variant := ui.ComponentVariant{
    box: ui.BoxStyle{ bg: 0x000000, radius: 0 }
    text: ui.TextStyle{ color: 0xffffff, bold: false }
    box_fields: [.bg, .radius]
    text_fields: [.color, .bold]
}
box, text := ui.component_variant(base_box, base_text, variant)
```

Unspecified fields keep their base values. Button sizes select the default
caption font metrics; a custom font size overrides those defaults.
`ComponentParts` groups leading, body, trailing, and footer children for
`component_assemble`; children retain their own local frames.
`component_slot(parts, name)` reports whether a named slot is populated.

Interactive recipes require a nonempty ID. An input reserves space around
visible leading and trailing slots and keeps its editable field inside the
outer frame. Use `composable_input_field_id(id)` with `set_text`, `text`,
focus, and selection APIs to address that field. Run
`v run examples/composable/main.v` for a demo, including a slotted input with a
working clear button.

## Platform integration

`haptic` plays a haptic on phones and Force Touch trackpads, `set_app_badge`
stamps a number on the application icon, `open_url` opens a link with its
default handler, and `share_text` opens the platform share sheet. Every call
reports whether the platform accepted the request, and every family has a
`*_supported` capability query, after the clipboard and dialog APIs:

```v
if ui.haptic_supported() {
    ui.haptic(.success)
}
ui.set_app_badge(3) // zero clears the stamp
if ui.open_url('https://vlang.io') {
    // request submitted to the browser, mail client or owning app
}
if ui.share_text('Look at this') {
    // share sheet requested; the user may still cancel
}
```

Only `http` and `https` links with a host and `mailto` links with a recipient
address are accepted. Surrounding URL whitespace is trimmed; embedded spaces
and control characters are rejected. Blank share text and negative badge
counts are rejected without touching the
platform. Haptics run on iOS (impact, selection and notification generators),
macOS (`NSHapticFeedbackManager`) and Android (the vibrator through JNI);
badges on iOS and macOS dock tiles; links on iOS, macOS, Windows
(`ShellExecute`), Android (an `ACTION_VIEW` intent) and the Linux and BSD
desktops (`xdg-open`); the share sheet on iOS (`UIActivityViewController`)
and Android (`ACTION_SEND` through the chooser). The rest answer unsupported,
so gate the buttons on the capability queries. Run
`v run examples/platform_integration/main.v` for a demo.

Call these integrations from the main UI thread on iOS; calls from other
threads return false. URL opening on iOS and Unix desktops is asynchronous, so
true means the request was submitted, rather than confirming the final result.
Unix launchers are reaped in the background so a browser that stays running
does not block the UI. Haptic feedback also depends on hardware and user
settings. On Android, include
`<uses-permission android:name="android.permission.VIBRATE"/>` in the app
manifest; `haptic_supported()` checks this permission and the vibration motor.
Badge display on iOS requires the user's notification authorization.

Android bridge tests use a mock JVM and the NDK's JNI declarations, including
failed Java calls, reference cleanup, and Unicode payloads. Run them with
`python3 tests/platform_android/run.py /path/to/android-ndk`.

## Audio playback

`audio_play` plays one audio file at a time and shows it in the system's media
controls: the lock screen, Control Center and the macOS Now Playing menu
(AVAudioPlayer and the MediaPlayer framework), or Android's media
notification (MediaPlayer, a MediaSession and a media playback foreground
service). `audio_set_now_playing` sets the title, artist and artwork they
show; `audio_pause`, `audio_resume`, `audio_seek`, `audio_stop`,
`audio_position` and `audio_state` control and inspect playback.

What plays next stays with the application. `audio_on_event` hears the
system controls (`.resumed`, `.paused`, `.seeked`, `.stopped`, `.next`,
`.previous`) and the end of a track (`.finished`, `.failed`) on the platform's
main thread; starting the next track from the handler keeps playback going in
the background, and when the handler starts nothing the controls go away.

```v
ui.audio_on_event(fn (event ui.AudioEvent) {
	if event.kind in [.finished, .next] {
		play_next()
	}
})
if ui.audio_play(path) {
	ui.audio_set_now_playing(title: 'Song', artist: 'Band', artwork: cover)
}
```

`audio_metadata` reads a file's title, artist and length and can save its
embedded picture as a JPEG. Linux, Windows and the BSDs report
`audio_supported()` false. Android applications ship ui's Java classes, call
`AudioPlayer.init` and declare the service; see `android/README.md`.

## File and folder dialogs

`open_file_dialog`, `save_file_dialog`, and `open_folder_dialog` show the
operating system picker and return the selected absolute paths. They block while
the picker is open; cancellation is an empty array. `open_file_dialog` can
return several paths when `multiple: true`.

```v
paths := ui.open_file_dialog(
	title: 'Open a V source file'
	directory: '/work/project'
	filters: [ui.FileDialogFilter{
		name: 'V source'
		extensions: ['v', 'vv']
	}]
)
if paths.len > 0 {
	println('Opening ${paths[0]}')
}

destination := ui.save_file_dialog(
	title: 'Save report'
	filename: 'report.txt'
	filters: [ui.FileDialogFilter{
		name: 'Text'
		extensions: ['txt']
	}]
)
```

The API uses `NSOpenPanel`/`NSSavePanel` on macOS, standard Win32 open/save
and folder dialogs on Windows, and the desktop's `zenity` or `kdialog` picker
on Linux and the BSDs. Those desktops require a graphical session and one of
those helpers; `file_dialog_supported()` reports that availability. The
synchronous API is not
available on iOS or Android, where a document picker needs an app-specific
asynchronous presentation callback.

For Linux, the BSDs, and custom-rendered applications, `FilePicker` provides
an in-window picker with no `zenity` or `kdialog` dependency. It uses the same
`FileDialogConfig` for open, save, and folder modes. Keep the picker in app
state, add `picker.render(ui.bounds())` as the last screen child, and forward
events to `picker.handle`. The picker is asynchronous: `done` becomes true when
the user accepts or cancels, and cancellation returns no paths. Call
`ui.refresh()` after opening it or handling an event on native backends.

```v
mut picker := ui.new_file_picker(
	id: 'picker'
	dialog: ui.FileDialogConfig{
		kind: .open
		directory: '/work/project'
		multiple: true
		filters: [ui.FileDialogFilter{ name: 'V source', extensions: ['v'] }]
	}
)!
picker.open()!
// In the window's event callback:
value := if event == 'picker__go' { ui.text(picker.path_id()) }
    else if event == picker.filename_id() { ui.text(picker.filename_id()) }
    else { '' }
result := picker.handle(event, value)
if result.done {
	println(result.paths)
}
```

Run `v run examples/custom_file_picker/main.v` for a complete example. The
picker lists directories first, filters files by extension, supports multiple
selection in open mode, and validates save filenames before returning an
absolute path.

## Menus and the tray

`set_menu_bar(...)` installs the application's top level menu bar and
`set_tray(...)` docks an icon in the status area. Both are plain declarations,
and both emit through the event handler `run_window` was given — the same
channel a button tap arrives on, so a menu row and a control can share an
action id and run the same code. They always act on the main window:

```v
ui.set_menu_bar([
	ui.Menu{
		title: 'File'
		items: [
			ui.menu_item_with_shortcut('file_new', 'New Note', 'cmd+n'),
			ui.menu_separator(),
			ui.disabled(ui.menu_item('file_revert', 'Revert')),
			ui.submenu('Export', [
				ui.menu_item('export_pdf', 'PDF'),
			]),
		]
	},
])

ui.set_tray(
	title:   'ui'
	icon:    'symbol:cup.and.saucer.fill'
	tooltip: 'ui tray demo'
	menu:    [ui.menu_item('tray_quit', 'Quit')]
)
```

A shortcut names the platform's primary modifier as `cmd`: Command on macOS,
Control on Windows, Linux, and the BSDs. A row's `checked` state is declared
rather than remembered — after handling the event, install the menu again with
the new value. Either call may come before `run_window`; what was declared is
installed as soon as there is a window to attach it to. `remove_tray()` undocks
the icon.

macOS builds an `NSMenu` main menu, keeping its own application menu with
"Quit <app>" first, and an `NSStatusItem` for the tray, whose `icon` may name an
SF Symbol as `symbol:<name>`. Windows builds an `HMENU` menu bar with an
accelerator table, and a `Shell_NotifyIcon` notification area icon that opens
its menu on either mouse button. The custom renderer has no platform menu bar,
so it draws one across the top of the window — `bounds()` reserves that strip,
so a screen laid out at y 0 starts below it — and it owns nothing outside its
window, so `tray_supported()` is `false` there. iOS and Android have neither, so
both calls are accepted and ignored; check `menu_bar_supported()` and
`tray_supported()` before offering them in a shared UI.

`validate_menus(...)` rejects an untitled menu, a row that emits nothing, a
duplicated id, a submenu that also emits, and a decorated separator, so a
declaration can be checked in a test without a window.

In the custom renderer, every colour of the drawn menu bar can be recoloured to
match the host application's theme:

```v
ui.set_menu_bar_background_color(0x2c3e50)
ui.set_menu_bar_border_color(0x34495e)
ui.set_menu_bar_title_color(0xecf0f1)
ui.set_menu_bar_text_color(0xecf0f1)
ui.set_menu_bar_disabled_text_color(0x7f8c8d)
ui.set_menu_bar_highlight_color(0x3498db)
ui.set_menu_bar_panel_background_color(0x34495e)
ui.set_menu_bar_panel_shadow_color(0x2c3e50)
ui.set_menu_bar_shortcut_text_color(0xbdc3c7)
ui.set_menu_bar_separator_color(0x95a5a6)
```

## Layout and text offsets

The VML layer provides fixed frames plus `Row` and `Column` layout. Child frames
are parent-local. It does not implement intrinsic sizing, flex/grid, wrapping,
or min/max constraints; applications can compute frames before constructing an
element tree.

Every child frame is relative to the top-left of its parent. A root `screen` has
no origin of its own: its children start at the top-left of the content area,
below a menu bar drawn in the window. Use a `screen` as the root: AppKit and
UIKit ignore the frame of any other root element, while the custom renderer, the
terminal renderer, and Windows apply it. Children of a `scroll` also move with
the scroll position. Here the button is drawn at (110, 70) in the content area:

```v
import ui

root := ui.screen(0xffffff, [
	ui.view('panel', ui.rect(100, 50, 200, 120), ui.BoxStyle{ bg: 0xf1f5f9 }, [
		ui.button('save', 'Save', ui.rect(10, 20, 80, 30), ui.BoxStyle{}, ui.TextStyle{}),
	]),
])
```

A bridge that holds absolute frames has to subtract the parent's absolute origin
from each child's frame.

A label, button, checkbox, or dropdown whose text is wider than its frame ends
in an ellipsis rather than running over whatever is beside it: the native
backends hand their cells `NSLineBreakByTruncatingTail`, and the custom
renderer shortens the line itself. Text fields and text areas are the
exception, since they place the caret by measuring the whole string.

`TextEditor` positions are Unicode rune offsets. Native text-area selection APIs
use UTF-16 code-unit offsets. This is intentional; grapheme-cluster editing is
outside the portable editor's current contract.

Read-only text that an application paints itself (a transcript on a canvas,
say) can use `TextRangeSelection` for mouse selection. Register the lines you
draw each frame as `SelectableTextLine` values, map pointer events to a
`TextPosition` (block, line, rune column) with `text_position_at`, and feed it
to `press`, `drag`, and `release`; `line_columns` then tells you which runes
of each line to highlight and copy. A press only turns into a selection once
the pointer moves past `text_selection_drag_threshold`, so clicks on links
drawn in the same text still work. `ClickCounter` and `text_word_range` cover
double-click word selection, and `text_column_at_x` maps an x offset to a
column given a prefix-width function.

## Scrolling

A `Scroll` element scrolls over its children, vertically unless told otherwise.
`scroll_mode`, named after vlang/gui's setting, chooses the axes:
`vertical_only` (the default), `horizontal_only`, or `both`. The content is as
wide as its rightmost child reaches and as tall as its lowest, and whatever
overflows along an axis the mode leaves out is clipped.

```v
ui.scroll_with_mode('columns', frame, 0xffffff, .horizontal_only, columns)
```

```vml
Scroll {
    id: columns
    scroll_mode: horizontal_only
}
```

The horizontal scroller runs along the bottom edge. A trackpad or a tilt wheel
scrolls sideways directly, and Shift turns a plain wheel sideways. Scroll
elements nest: a gesture along an axis the element under the pointer does not
scroll moves the nearest enclosing one that does, so a strip of columns that
each scroll vertically still scrolls sideways with the pointer over a column.

`scroll_offset(id)` and `scroll_horizontal_offset(id)` read the position,
`scroll_to_offset`, `scroll_to_horizontal_offset` and `scroll_to_rect` set it,
and `on_scroll` reports a change along either axis. An offset asked for before
the element exists is taken up when it is first laid out. To scroll to content
the event being handled has just added, call `refresh()` first so the element
has its new range. The iOS backend scrolls the same modes but does not expose
these functions.

## Scaffold

`scaffold` lays a screen out the way Compose's `Scaffold` does: a top bar, a
bottom bar, content filling the box between them, and optional floating
action and snackbar overlays docked inside the content box. Slot elements
keep their declared sizes, except that the snackbar stretches to the content
width inside its margin. Bar children are positioned relative to their strip,
content children relative to the content box, and the overlays are placed by
the scaffold itself:

```v
ui.scaffold(
    id:                'app'
    frame:             ui.bounds()
    top_bar_height:    56
    bottom_bar_height: 64
    top_bar:           [ui.label('title', 'Scaffold', ui.rect(16, 0, 200, 56), style)]
    content:           [ui.label('body', 'Hello', ui.rect(16, 16, 200, 24), style)]
    bottom_bar:        [ui.label('nav', 'Nav', ui.rect(16, 0, 200, 64), style)]
    floating_action:   ui.button('add', '+', ui.rect(0, 0, 56, 56), fab_box, fab_text)
    snackbar:          ui.label('snack', 'Saved', ui.rect(0, 0, 100, 40), snack_text)
)!
```

```vml
Scaffold {
    id: app
    top_bar_height: 56
    bottom_bar_height: 64

    Label { slot: top text: "Scaffold" }
    Label { text: "Hello" }
    Label { slot: bottom text: "Nav" }
    Button { slot: fab text: "+" x: 0 y: 0 width: 56 height: 56 }
}
```

Children without a `slot` land in the content box. At most one `fab` and one
`snackbar` child are allowed. Named slots are `top`, `bottom`, `content`, `fab`,
and `snackbar`; unknown slots are rejected while the document loads.
`scaffold_content_rect` exposes the content box for code that places its own
overlays. When the bars exceed the available height, the content height is zero
and the bars overlap, with the bottom bar anchored to the bottom edge.
When both overlays are visible, the snackbar sits above the floating action
with `snackbar_margin` between them, keeping the action accessible.

## Safe areas

A `SafeArea` insets its children by the operating-system intrusions — the
status bar, display notch, camera housing, and home indicator on phones —
after Flutter's `SafeArea`. Each side can be switched off individually, and
`minimum` keeps at least that much room where the platform reports nothing.
Children are positioned relative to the safe content box:

```v
content := ui.safe_area(
    id:    'safe'
    frame: ui.bounds()
    minimum: ui.LayoutPadding{ top: 8, bottom: 8 }
    children: [ui.label('title', 'Hello', ui.rect(0, 0, 200, 24), style)]
)!
```

```vml
SafeArea {
    id: safe
    minimum_top: 8
    minimum_bottom: 8
}
```

`SafeViewport` is the scrolling equivalent, after Flutter's `SliverSafeArea`:
the scroll pane spans the whole frame while its content clears the intrusions,
so the first and last rows are never hidden behind a notch or home indicator.
`scroll_mode` chooses the axes, as in `scroll_with_mode`:

```vml
SafeViewport {
    id: list
    scroll_mode: vertical_only
}
```

`safe_area_insets()` reports the current intrusions per side (zero where the
platform keeps them outside the content rect, as on desktop); `safe_area_top()`
is the top edge of the same value. iOS reads the view's `safeAreaInsets`, so
changes after rotating the phone are picked up on the next build. Other
backends currently report zero insets. Insets are relative to the window;
when nesting safe containers, disable sides already handled by the parent.

## Fonts and text sizes

`TextStyle.size` is in points. Win32 and the Linux and BSD desktops resolve a
point at 96 dpi, AppKit and UIKit at 72, so the custom renderer follows
whichever platform it draws on and a declared size matches the native controls
beside it. The default size of 15 is therefore a 20 px em square on Linux, the
BSDs, and Windows, and 15 px on macOS and iOS.

The custom renderer passes that em square to `gg` as the text size, so the
declared size means the same thing no matter which face is loaded.

The renderer picks the font itself instead of taking the first face `fc-match`
reports, which varies by distribution. `ui` ships Roboto and Roboto Mono in
`assets/fonts/`, so every custom-rendered window draws the same faces on every
platform. Nothing has to be installed for that to work while the module is on
the build machine; to ship a binary elsewhere, copy `assets/fonts/` next to it
or put the files in a `fonts/` directory beside it.

Failing all of those, the renderer looks for Inter, Roboto, Noto Sans, Open
Sans, DejaVu Sans, Liberation Sans, Ubuntu, Cantarell, FreeSans, and Arial among
the installed fonts, in that order, and settles for any upright sans face.

`UI_FONT` and `UI_FONT_BOLD` override everything and take file paths, which is
the quickest way to compare faces:

```sh
UI_FONT=/usr/share/fonts/truetype/roboto/Roboto-Regular.ttf ./users
```

Use static font files, not variable ones. `stb_truetype`, the rasterizer
fontstash builds with, ignores the `fvar` and `gvar` tables, so a variable font
draws every weight at its default instance and bold text stops being bold. The
renderer skips variable files (`Roboto[wdth,wght].ttf`, `*-VariableFont*.ttf`)
when choosing a default for that reason.

`TextStyle.font_family` names a family. The native backends hand the name to the
platform's font manager; the custom renderer resolves it against the same font
directories and ignores it when the machine has no such face.

A family that names a fixed-pitch face is the exception: dropping to the
proportional default would lose the column alignment it was asked for. So
`monospace`, `Consolas`, `Courier New`, `Menlo`, and anything ending in `Mono`
fall back through Roboto Mono, JetBrains Mono, DejaVu Sans Mono, Liberation
Mono, Noto Sans Mono, Ubuntu Mono, Cascadia Mono, Consolas, Menlo, and Courier
New. The bundled Roboto Mono means that list always resolves.

### Symbols

A text face carries the letters of the scripts it was cut for and little else.
Roboto has 927 code points, so the triangles, arrows and check marks an
interface labels its rows with are not in it, and `gg` draws a code point
it cannot find as glyph 0 — the empty box, or tofu.

`ui` therefore ships Noto Sans Symbols 2 and Noto Emoji in `assets/fonts/` as
well, and hands them to `gg` as fallbacks for every face it loads.
`gg` searches the chain whenever a glyph lookup lands on that empty box, so
a label mixing letters and symbols is still drawn in one pass and measured
exactly the way it is drawn; `TextStyle.font_family` faces get the same chain.

Noto Sans Symbols 2 comes first and covers the geometric shapes, dingbats, box
elements and braille. Then one symbol face off the machine — Noto Sans Symbols,
Segoe UI Symbol, Apple Symbols, Symbola, or the widest text face it finds —
which is what covers the blocks Noto Sans Symbols 2 leaves out, the arrows at
U+2190 and the box drawing at U+2500 among them. Only one is taken, since every
face in the chain stays in memory for as long as the window does.

Emoji are drawn from Noto Emoji, the monochrome family: they come out as
outlines in the color the label was given, not as the color artwork a desktop
draws. `stb_truetype` reads neither the bitmaps nor the layers a color emoji
font keeps its artwork in, so an installed `NotoColorEmoji.ttf` or Segoe UI
Emoji is never searched — it would draw an empty space rather than an empty box,
which is no better.

`UI_FONT_SYMBOLS` takes a file path and is searched ahead of the bundled face:

```sh
UI_FONT_SYMBOLS=/usr/share/fonts/truetype/ancient-scripts/Symbola.ttf ./treeview
```

### Measuring text

`measure_text_width(text, style)` is how wide a label must be to show `text`
on one line in `style`, measured by the backend that draws it: AppKit and
UIKit with the label's own font, Win32 with GDI, the custom renderer with
fontstash. It includes the inset a backend's labels put around their text, so
a label that wide is not cut short, and widths are cached, so a build may
measure the same words every frame. `wrap_text_to_width(text, style, width)`
breaks text into the lines a label that wide shows.

```v
w := ui.measure_text_width('Save changes', style)
ui.label('', 'Save changes', ui.rect(x, y, w, 20), style)
```

Measuring needs a running window. Before one starts, and in tests, both
estimate from the character count, and `text_measurement_exact()` is false.

## Shapes

`shape(id, frame, path, style)` draws a vector path inside a frame: lines,
curves, areas, slices and outlines, antialiased on every backend (a
CAShapeLayer on AppKit and UIKit, GDI+ on Windows, multisampled triangles in
the custom renderer). Path coordinates are local to the frame, and the shape is
a view, so it can hold children drawn above it.

```v
mut area := ui.path_smooth(points) // a curve through the points, no overshoot
area << ui.path_line_to(width, height)
area << ui.path_line_to(0, height)
area << ui.path_close()
ui.shape('revenue', ui.rect(0, 0, width, height), area, ui.ShapeStyle{
	fill:         u32(0x3b82f6)
	fill_opacity: 0.25
	stroke:       u32(0x2563eb)
	stroke_width: 2
})
```

Paths are lists of `path_move_to`, `path_line_to`, `path_quad_to`,
`path_cubic_to` and `path_close`; `path_polyline`, `path_rect`,
`path_rounded_rect`, `path_ellipse`, `path_circle`, `path_arc`,
`path_sector` (a pie slice) and `path_annular_sector` (a doughnut slice) build
common ones. `ShapeStyle` takes an optional fill and stroke with their
opacities, the stroke width, `line_join`, `line_cap` and `fill_rule`
(`.nonzero` or `.even_odd`, for holes). Angles are in radians from the
positive x axis, growing clockwise on screen. See `examples/shapes`.

## Charts

`ui.chart` creates line, grouped bar, scatter, pie, and doughnut charts. Its
`type`, `data`, and `options` configuration follows the basic shape of
[Chart.js](https://www.chartjs.org/docs/latest/). It returns an ordinary
`Element`, so it can be placed in any V-built layout on native or custom
backends, without JavaScript or a web view.

```v okfmt
sales := ui.chart(
	id:      'sales'
	frame:   ui.rect(16, 16, 480, 300)
	type:    .bar
	data:    ui.ChartData{
		labels:   ['Jan', 'Feb', 'Mar']
		datasets: [
			ui.ChartDataset{ label: 'Revenue', data: [f64(12), 19, 25] },
			ui.ChartDataset{ label: 'Profit', data: [f64(-2), 5, 9] },
		]
	}
	options: ui.ChartOptions{ title: 'Monthly sales' }
) or { panic(err) }
```

Line and bar charts use category labels; missing labels default to the
one-based data index. Series can have different lengths. Scatter datasets use
`points: [ui.ChartPoint{x: 1, y: 3}, ...]` instead of `data`, with numeric
x coordinates. Pie and doughnut accept one visible dataset, with labels and
colors per slice. Non-positive slice values are skipped.

Axes scale automatically with rounded tick intervals, including zero by default.
Set `begin_at_zero: false`
for a tighter line/scatter y range. Bars always include zero unless explicit
`y_min` / `y_max` bounds override it. Values outside explicit bounds are clamped
to the plot edges. NaN and infinite values are skipped, leaving gaps in lines.
Empty data produces an empty chart; invalid options return an error.

Options include `legend`, `grid`, `tooltips`, `ticks` (a target count from 1 through 20),
`background`, `text_color`, `grid_color`, and a nonempty `palette` of RGB colors.
Set a dataset's `color` to override its series color, or `colors` to override
pie/doughnut slice colors. `hidden: true` excludes a dataset from the chart and
its scales. `line_width` and `point_radius` accept values from 0 through 20;
zero disables the corresponding line or markers. Doughnut `cutout` is the
inner radius fraction, defaults to 0.5, and must be in `[0, 1)`.

Charts expose their title and data through accessibility metadata. Data markers
and slices use the existing backend tooltip support. Legends wrap, and category
labels are thinned to fit. The frame must be at least 120 by 100 and have enough
height for its title and legend. For resizing, derive the frame from
`ui.bounds()` in your build function. Update the model and call `ui.refresh()`
to rebuild with new data.

This is a basic chart component rather than the complete Chart.js API: it has
no chart animations, clickable legends, zoom, stacking, time axes, or plugins.
It composes views and labels, including scan-converted strips for lines and
slices, and is intended for modest datasets and chart sizes.

Run `v run examples/charts/main.v` to see all five chart types in a layout that
adapts to the window width. Add `-d ui_custom_rendering` to try the custom
renderer on macOS or Windows.

## Window input

`on_pointer_move` reports every pointer move over the window, wherever it lands, in
logical units. The custom renderer delivers it; native backends do not yet.

`on_mouse_button` reports raw mouse button transitions in window points: button 0
is left, 1 right, 2 middle, and `down` says press or release. `on_wheel` reports
raw wheel deltas before any scroll element or the menu bar sees them, so
shift+wheel arrives as a vertical delta exactly as the hardware sent it. The
custom renderer delivers both; native backends do not yet.

`set_menu_bar_hidden(true)` hides the menu bar in the custom renderer: it takes no
room, draws nothing and takes no clicks. Native menu bars are not hidden. Read the
state with `menu_bar_hidden()`.

`KeyEvent.repeat` is true for an autorepeat of a key that is still held, so an
application can act on the first press only. The custom renderer delivers it;
native backends do not yet.
## OpenGL surfaces

`opengl(id, frame)` reserves a rectangle for content an application renders with
OpenGL, such as a video frame. The gg renderer draws it where the graphics backend
is OpenGL — Linux, the BSDs, and Android. Custom-rendered desktop builds render
through Metal (macOS) or D3D11 (Windows), which have no GL texture to wrap, so a
texture handed over there draws as an empty quad; native backends show it as a
transparent view.

`set_gl_surface_renderer` installs a function that runs before every frame, on the
UI thread with the GL context current, once for each `opengl` element drawn in the
previous frame. Render into a framebuffer there, then hand ui the texture with
`set_gl_surface_texture(id, texture, width, height)`, sizes in pixels. ui draws the
texture as a quad over the element's frame, in the normal UI pass, so menus and other
overlays draw above it. A texture whose element is no longer drawn is released before
the next frame. The renderer runs inside the frame sokol is already driving: GL state
it changes behind sokol's back — a framebuffer or texture it binds — has to be handed
back with `gfx.reset_state_cache()` before returning, or sokol may skip reapplying
bindings and draw the UI with stale ones.

```v
ui.set_gl_surface_renderer(fn (id string, frame ui.Rect, scale f64, height f64) {
	if id == 'video' {
		// ... render into the framebuffer that owns `texture`, sized w x h pixels ...
		ui.set_gl_surface_texture(id, texture, w, h)
		gfx.reset_state_cache()
	}
})
```

A new element first gets its texture one frame after it appears.
`examples/opengl_demo` renders a colour that cycles over time into the element.

## Keyboard events

Use `on_key_event` when a shortcut should follow a physical key across keyboard
layouts. `KeyEvent.code` is a portable `KeyCode`; text entry still follows the
active layout.

```v
fn handle_key(event ui.KeyEvent) {
	if event.cmd && !event.shift && !event.ctrl && !event.alt
		&& event.code == ui.KeyCode.n {
		ui.consume_key()
		// New document
	}
}

ui.on_key_event(handle_key)
```

Pointer events do not carry modifier keys; `ui.key_modifiers()` reports the
ones held right now (`shift`, `ctrl`, `alt`, and `cmd` for Command or the
Windows key), so a click handler can tell a Shift- or Cmd-click apart.

The existing `on_key` callback remains available for normalized strings such as
`cmd+n` and `up`. On AppKit those strings are now also derived from physical key
codes for known keys, so command shortcuts are independent of the input source.

## Examples

Typed-VML ports from `v-ui` include:

- `v run examples/counter/main.v` — the 7GUIs counter, with its look in an
  in-document VML `Style` block instead of repeated inline props.
- `v run examples/temperature_converter/main.v` — the two-way 7GUIs
  temperature converter.
- `v run examples/flight_booker/main.v` — the validated 7GUIs flight booker.
- `v run examples/dropdown/main.v` — a dropdown with selection feedback.
- `v run examples/switch/main.v` — a boolean switch represented by the
  portable checkbox control.
- `v run examples/crud/main.v` — create, filter, update, and delete people.
- `v run examples/rgb_color/main.v` — validate RGB components and preview the
  resulting color.
- `v run examples/group/main.v` — grouped text fields, checkboxes, and form
  validation.
- `v run examples/rectangles/main.v` — the original four-color rectangle row.
- `v run examples/textbox/main.v` — editable and read-only multiline text
  areas with live character counts.
- `v run examples/box_layout/main.v` — fixed, relative, nested, and
  window-anchored rectangles.
- `v run examples/dynamic_layout/main.v` — add, remove, reorder, hide, and
  rename controls through a keyed repeater.
- `v run examples/reorder_queue/main.v` — a print queue in a scrolling list:
  drag a job to move it, or select it and press Alt with Up or Down.
- `v run examples/grid/main.v` — the original compact three-column data grid.
- `v run examples/label_justify/main.v` — left, center, and right label
  alignment plus single-line clipping.
- `v run examples/message/main.v` — compare the system alert from
  `message_box` with the hand-drawn in-window dialog.
- `v run examples/demo_label/main.v` — the original minimal centered-label
  demonstration.
- `v run examples/group2/main.v` — two responsive groups with text fields,
  a checkbox, native buttons, and validation feedback.
- `v run examples/logview/main.v` — append scan batches to a read-only log.
- `v run examples/nested_scrollview/main.v` — scroll a list of independently
  scrollable multiline text areas.
- `v run examples/scrollview/main.v` — two independently scrollable read-only
  text panes with generated content.
- `v run examples/horizontal_scroll/main.v` — a column browser whose strip of
  columns scrolls sideways while each column scrolls its own rows.
- `v run examples/box_layout_with_textbox/main.v` — fixed and proportional box
  layout with an editable multiline text area.
- `v run examples/files_dropped/main.v` — collect dropped files and plain text
  in a keyed, scrollable list.
- `v run examples/nested_scrollview_box_layout/main.v` — a scrollable 5×5 box
  layout of independently editable multiline areas.
- `v run examples/demo_radio/main.v` — exclusive country choices that switch
  between compact horizontal and vertical layouts.
- `v run examples/demo_style_4colors/main.v` — select four-color palettes and
  preview them across portable and native controls.
- `v run examples/box_layout_inside_row/main.v` — proportional box layout
  inside an inset row, with switchable text-area bounds.
- `v run examples/rectangles_resizable/main.v` — four rounded color boxes that
  share the available width as the window resizes.
- `v run examples/accordion/main.v` — collapsible component pages with one
  active section at a time.
- `v run examples/tabs/main.v` — three keyed pages selected through a native
  tab-style button bar.
- `v run examples/double_listbox/main.v` — transfer keyed values between two
  scrollable lists and inspect the result.
- `v run examples/treeview/main.v` — expand nested folders and select files in
  a keyed, scrollable tree.
- `v run examples/dirbrowser/main.v` — browse and choose folders from the local
  filesystem.
- `v run examples/fontchooser/main.v` — apply font family, size, color, and
  emphasis choices to an editable preview.
- `v run examples/rasterview/main.v` — show a bundled bitmap in a responsive
  image frame.
- `v run examples/resizable_menu_window/main.v` — resize a native context-menu
  control between compact and stretched layouts.
- `v run examples/filebrowser/main.v` — browse folders, select files, and
  confirm or cancel the current selection.
- `v run examples/splitpanel/main.v` — adjust nested responsive panes around
  editable text and a scrollable data grid.
- `v run examples/row_layout/main.v` — experiment with row proportions,
  margins, spacing, and control height.
- `v run examples/demo_event/main.v` — inspect normalized pointer and keyboard
  events in a live event log.
- `v run examples/demo_chunkview/main.v` — compose nested styled text chunks
  and toggle their visibility and alignment.
- `v run examples/cells/main.v` — edit a compact spreadsheet and recalculate
  dependent `sum` formulas.
- `v run examples/pc_specs/main.v` — show basic machine specs in a striped
  table with a Refresh button for live disk usage.
- `v run examples/circle_drawer/main.v` — add and resize circles with
  selection-aware undo and redo.
- `v run examples/gg2048/main.v` — play a deterministic, responsive version
  of the 2048 tile game.
- `v run examples/editor/main.v` — browse, create, edit, and save text files
  from a responsive editor.
- `v run examples/calculate/main.v` — evaluate arithmetic expressions with
  precedence, unary operators, and parentheses.
- `v run examples/timer/main.v` — run, pause, resume, and restart a timer with
  a draggable duration control.
- `v run examples/slider_textbox/main.v` — keep horizontal and vertical slider
  values synchronized with validated text fields.
- `v run examples/transitions/main.v` — animate a movable tile between canvas
  targets with cubic easing.
- `v run examples/gradient_texture/main.v` — generate an interactive HSV
  gradient from keyed color tiles.
- `v run examples/change_title/main.v` — validate a title and update the native
  desktop window caption.
- `v run examples/nested_clipping/main.v` — toggle a scroll viewport per box, or
  per quadrant, and watch the unclipped bars spill over their neighbours.
- `v run examples/canvas_layout/main.v` — drag a themed tile across a sheet that
  is taller than its viewport, and read live canvas coordinates.
- `v run examples/grid2/main.v` — sort a scrollable data grid of text, factor,
  and boolean columns, then edit the selected record.
- `v run examples/colorbox/main.v` — pick a color from a hue strip and an HSV
  square, store it in a slot, and drive a rectangle's text with it.
- `v run examples/child_window/main.v` — open a movable child panel with its own
  field, checkbox, and native greeting dialog.
- `v run examples/accent_color/main.v` — drag three channels into an accent and
  derive a shade, a tint, and a readable font color from it.
- `v run examples/text_style/main.v` — apply a family found in this machine's
  font trees, at a chosen size and emphasis, to an editable sample.
- `v run examples/canvas_layout_inside_row/main.v` — drag a rotatable logo
  across two panes and read its position in each pane's own coordinates.
- `v run examples/calculator_resizable/main.v` — a calculator whose keys, type,
  and spacing are all fractions of the window.
- `v run examples/users_box_layout/main.v` — a fixed registration column, with a
  progress bar and country choices, beside a table pane anchored to the window.
- `v run examples/menubar/main.v` — a top level menu bar with shortcuts,
  separators, disabled and checked rows, and nested submenus.
- `v run examples/tray_icon/main.v` — a status area icon whose menu sets a
  status, toggles a setting, and docks or hides the icon again.
- `v run examples/custom_window/main.v` — a borderless desktop widget with
  ui-drawn chrome, draggable content, and genuinely transparent space between
  its rounded surfaces on the native macOS and Windows backends.
- `v run examples/stylesheet_demo/main.v` — the stylesheet first tour:
  global, scoped and DSL-built rules, light/dark toggle, hover, disabled and
  checked states.
- `v run examples/stylesheet_gallery/main.v` — the deep stylesheet showcase:
  section nav, container queries on two card widths, an accent cycler, and a
  live query readout.
- `v run examples/stylesheet_responsive/main.v` — bounds-driven columns in V
  with media and container breakpoints in the sheet.
- `v run examples/stylesheet_theme/main.v` — four accents times
  light/dark/system from one variable sheet with a gradient hero.
- `v run examples/stylesheet_plugins/main.v` — the plugin system:
  a custom `theme()` function, `@supports` at-rules, a `:--has-tooltip`
  pseudo-class, a debug transform, a lint rule, `@import` across files,
  and mtime-gated live reload.
- `v run examples/stylesheet_animation/main.v` — VSS-driven animations:
  hover transitions and an infinite pulse via `@keyframes`/`animation`.

Run the calculator demo with:

```sh
v run examples/calculator/main.v
```

It ports the `v-ui` calculator to typed VML: the display reads from the model,
a keyed `Repeater` builds the keypad, and button actions call the calculator's
business logic directly. It includes decimal input, sign and percentage
controls, exponentiation, repeated equals, and division-by-zero recovery.

Run the responsive users demo with:

```sh
v run examples/users/main.v
```

It ports the native-widget users example from `v-ui`. The complete screen is
declared in `examples/users/users.vml` and embedded once with `$embed_file`; V only
contains the typed model and business actions. The example includes validated
text entry, password masking, country selection, toggles, a progress indicator,
and a keyed, scrollable user table.

### Android

Build Android examples on a Linux, macOS, or Windows development computer with
[V Android Bootstrapper (`vab`)](https://github.com/vlang/vab). It requires V,
a Java JDK, the Android SDK, and the Android NDK; Android Studio itself is not
required. Install `vab` on macOS or Linux with:

```sh
v install vab
v ~/.vmodules/vab
export PATH="$HOME/.vmodules/vab:$PATH"
vab doctor
```

See the `vab` installation guide linked above for Windows setup and environment
variables if the SDK or NDK is not detected. Then, from the `ui` repository
root, build an APK for an example:

```sh
mkdir -p build/android
vab --name "ui counter" --package-id io.vlang.ui.counter \
  -o build/android/counter.apk examples/counter -f '-d sokol_gles3'
```

Replace `counter` in the source path, output name, application name, and package
ID to build another example. Use a different package ID for each example if you
want several of them installed at the same time. The default build includes all
supported Android CPU architectures.

Install the resulting APK on a connected device or emulator with:

```sh
adb install -r build/android/counter.apk
```

After installation, open **ui counter** from the device's app launcher.

Alternatively, let `vab` build, install, and launch the example in one step:

```sh
vab run --device auto --name "ui counter" \
  --package-id io.vlang.ui.counter examples/counter
```

## Verification

Run `make test` for portable and host-native tests. `make examples` compiles
every example under `examples/` for the host platform and reports all failures
at once; `make examples-custom` repeats that with the custom `gg` renderer.
GitHub Actions runs `make examples` on Linux, macOS, and Windows, plus
`make examples-custom` on macOS and Windows, for every push and pull request.
`make check-macos`,
`make check-ios`, `make check-android`, `make check-linux`, and
`make check-windows` type-check each renderer; cross-target checks require their
normal platform SDK/toolchain. `make check-custom` additionally type-checks the
opt-in custom macOS and Windows builds.

`make screenshot EXAMPLE=<name>` renders one example and writes a single frame
to a PNG, so a layout can be checked without a person watching the window:

```sh
make screenshot EXAMPLE=message
v run examples/screenshot_example.vsh message --frame 30 --out shots
```

It drives gg's own recorder rather than a desktop screenshot utility, so it
needs no screen recording permission and captures the window alone. The
recorder reads the presented framebuffer back, which only the GL backend
implements, so the script builds macOS examples against GL instead of Metal.
Text is a third wider at 96 dpi than it is on macOS, so a layout that only just
fits in a macOS screenshot still has to be checked on Linux, the BSDs, or
Windows.

The Windows backend also has an executable Wine smoke test. It creates every
native widget kind, reads text back from the Win32 controls, verifies text-area
selection, and closes itself with a non-zero exit status on failure:

```sh
smoke_dir="$(mktemp -d)"
v -enable-globals -os windows \
  -o "$smoke_dir/ui-windows-smoke.exe" examples/windows_smoke/main.v
mingw_sysroot="$(x86_64-w64-mingw32-gcc -print-sysroot)"
mingw_runtime="$(find "$mingw_sysroot" -name libwinpthread-1.dll -type f -print -quit)"
test -n "$mingw_runtime" && cp "$mingw_runtime" "$smoke_dir/"
WINEARCH=win64 WINEPREFIX="$smoke_dir/prefix" \
  wine "$smoke_dir/ui-windows-smoke.exe"
```

A successful run prints `UI_WINE_SMOKE_OK`. The runtime DLL copy is required
by the default MinGW-w64 thread runtime; it should likewise be shipped beside
applications unless the final executable is linked without that dependency.

Native objects returned by `alloc` follow a +1 creation contract. Renderers
release that ownership after a retaining parent/property accepts the object and
remove observers, delegates, actions, menus, and pointer registries on unmount.

## License

MIT. See [LICENSE](LICENSE).

### Embedding controls in an existing host

UI exposes native and custom-renderer embedding APIs, vector decorations and
explicit button icon sizing. See [Embedding UI controls](docs/embedding.md).
