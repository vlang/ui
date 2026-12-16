# `ui.prefs`

Opt-in store of typed preferences in layers (`import ui.prefs`). It imports only `math` and has no global state. Each key is declared once with a default and constraints, and each value in effect names the layer it came from. Applications handle persistence and render their own settings pages.

## Usage

```v
import ui.prefs

fn main() {
	mut store := prefs.new_store()
	store.define(prefs.KeySpec{ key: 'editor.tab_size', default_value: prefs.int_value(4), has_min: true, int_min: 1 })!
	store.define(prefs.KeySpec{ key: 'sync.token', default_value: prefs.text_value(''), secret: true })!
	store.set(.user, 'editor.tab_size', prefs.int_value(2))!
	store.set(.workspace, 'editor.tab_size', prefs.int_value(8))!
	size := store.resolve('editor.tab_size')!
	assert size.value.int_val == 8 && size.source == .workspace
	rows := store.describe_all()!
	assert rows.map(it.display) == ['8', '[REDACTED]']
}
```

## Semantics

- **Layers**: `.session` wins over `.workspace`, then `.user`, then `.defaults`. Only `define` sets `.defaults`; `set`, `unset`, `reset_layer` and `overrides_in` refuse it. `overridden` is true when any other layer sets the key, even to the default value. `get_at` reads one layer, and `overrides_in` lists the keys a settings file for that layer needs.
- **Values**: a key keeps the kind of its default, and nothing is converted. `int_min` and `int_max` apply to `.integer` keys, `num_min` and `num_max` to `.number` keys, each inclusive and only with `has_min` or `has_max`. Numbers must be finite. `max_len` (in bytes) and `choices` are for `.text` keys. A default has to meet the constraints of its key, and `define` refuses a constraint that does not fit the kind. That includes a nonzero bound of the other kind, such as `int_min` on a `.number` key, even without `has_min` or `has_max`.
- **Secrets**: `describe_all` shows `[REDACTED]` for every `secret` key, set or not. `resolve` and `get_at` return the real value, and printing a `Store` shows everything in it, so log `describe_all` instead. Secrets are not encrypted.
- **Limits**: 512 keys of at most 128 bytes, 64 choices, and 1024 bytes of text. Keys are non-empty UTF-8 without white space. Text is one line of UTF-8 and may be empty. Neither may hold control characters, tabs included.
- **Safety**: errors change nothing and never repeat a key or a value. A `Layer` or `ValueKind` without a name, which an `unsafe` cast can produce, is refused. `Store{}` fails closed, and value copies are independent. With `-ownership`, assigning a `Store` transfers ownership.
