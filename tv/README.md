# ui.tv

10-foot UI helpers for TV apps built with `ui`: remote-control intent decoding,
overscan padding, a TV type scale, minimum focus targets and a focus ring. It is
an opt-in submodule:

```v
import ui
import ui.tv

fn on_key(event ui.KeyEvent) {
	intent := tv.intent_from_key(event) or { return }
	match intent {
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

See `examples/tv_home` for a 10-foot home screen built from these helpers.

## Platforms

`TvPlatform` and `support` describe how an app reaches each runtime:

| Platform | Runs V | Web runtime | Media keys |
|---|---|---|---|
| Android TV, Fire TV | yes | no | yes |
| Linux set-top box | yes | no | yes |
| webOS, Tizen, HbbTV | no | yes | platform dependent |
| Roku | no | no (BrightScript) | yes |
| Apple TV | no | no (tvOS) | yes |

Android and Linux remotes arrive as `ui.KeyEvent`, so use `intent_from_key`.
Web TVs deliver HTML key names to `intent_from_web_key`, and a V host or tool
that speaks to Roku can feed its `onKeyEvent` keys to `intent_from_roku_key`.
Running the app itself on
those runtimes still needs a web shell, a BrightScript app or a tvOS target;
this module only shares the 10-foot and key-normalization pieces.

Directional movement between elements is a separate concern: this module
decodes the remote and sizes the result, while a focus navigator decides which
element is next.
