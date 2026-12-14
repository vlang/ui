# ui.tv

10-foot UI helpers for TV apps built with `ui`: remote-control intent decoding,
overscan padding, a TV type scale, minimum focus targets and a focus ring. It is
an opt-in submodule:

```v
import ui
import ui.tv

fn on_key(event ui.KeyEvent) {
	match tv.intent_from_key(event) {
		.up { move(-1) }
		.down { move(1) }
		.activate { open() }
		.back { close() }
		else {}
	}
}

ui.on_key_event(on_key)
```

## What it covers

- `intent_from_key` turns a `ui.KeyEvent` from a D-pad, OK, Back or Menu button
  into a `TvIntent`.
- `overscan_padding` keeps the 5% margin a TV may cut off, with a minimum.
- `type_scale` picks text sizes for the viewing distance.
- `focus_target` grows a small control to the 48dp minimum target.
- `focus_ring` draws the highlight a remote-driven UI needs. Place it just
  before the focused element in the same parent.

Directional movement between elements is a separate concern: this module
decodes the remote and sizes the result, while a focus navigator decides which
element is next.
