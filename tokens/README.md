# tokens

`ui.tokens` reads design tokens in the W3C Design Tokens Community Group (DTCG) JSON format and turns them into stylesheet custom properties for `ui.parse_stylesheet`. It is opt-in: nothing else in ui imports it, it depends only on `math`, `strconv` and `x.json2`, and it keeps no global state.

## Example

```v
import ui
import ui.tokens

fn main() {
	mut theme := tokens.parse_json(r'{
		"color": {
			"$type": "color",
			"accent": {"$value": "#336699"},
			"text": {"$value": "{color.accent}"}
		},
		"space": {"gap": {"$type": "dimension", "$value": {"value": 8, "unit": "px"}}}
	}')!
	theme.merge_json(.brand, r'{"color": {"accent": {"$value": "#aa3355"}}}')!
	vss := theme.to_vss()!
	// --color-accent: #aa3355;
	// --color-text: #aa3355;
	// --space-gap: 8px;
	sheet := ui.parse_stylesheet(vss)!
	println(sheet.variables['--color-text'])
}
```

## Layers

A `TokenSet` has seven layers, lowest priority first: `system`, `platform`, `brand`, `component`, `state`, `motion`, `accessibility`. Every read sees the highest layer that defines a path, and every alias hop is looked up the same way, so overriding `color.accent` in `.brand` also changes the aliases of it that live in `.system`.

## API

- `parse_json(raw) !TokenSet` reads a document into `.system`. `merge_json(layer, raw) !` reads one into any layer; when it fails, the set is unchanged.
- `set(layer, tok) !` stores one `Token` (`path`, `token_type`, `raw`, `description`). `clear_layer(layer)` empties a layer.
- `get_raw(path) ?string` returns the value as written, `resolve(path) !string` follows aliases, and `resolve_token(path) !Token` returns the token with its value resolved. An alias without a `$type` takes the first type found along its chain.
- `has(path) bool` checks one path; `paths() []string` and `resolve_all() ![]Token` list them all in sorted order.
- `to_vss() !string` writes one `--<path, dots as dashes>: <value>;` line per token. ui stylesheets have no font-relative units and no font fallback lists, so a `rem` length is converted to px at `rem_px` (16) px per rem, and a `fontFamily` list is cut to its first family. `export_json` keeps both as written.
- `export_json() !string` writes nested JSON in DTCG's group/token layout so `parse_json` reads it back with the same paths, types, values and descriptions (within the document size, nesting, and token limits). Every `$value` is written as a JSON string, so exported `color`, `number`, `dimension`, `duration`, and `cubicBezier` tokens do not validate against the strict DTCG 2025.10 schema.
- `is_alias(raw) bool` is true only for one whole `{group.token}` reference, so `{a}.{b}` is a plain string.

## Accepted input

A `$value` may be a string, a finite number (`16.0` is stored as `16`; `x.json2` decodes JSON numbers as `f64`, so integers above `2^53` round to `f64`), a boolean, a `color` object (`{"colorSpace": "srgb", "components": [1, 0, 0.5], "alpha": 1, "hex": "#ff0080"}`, stored as the matching CSS color function such as `color(srgb 1 0 0.5)`; `hex` is used only for a color space ui does not know), a `dimension` object (`{"value": <number>, "unit": "px" | "rem"}`), a `duration` object (`{"value": <number>, "unit": "ms" | "s"}`), a `cubicBezier` array of four numbers (stored as `cubic-bezier(...)`), or a `fontFamily` array of names (a name that is not a plain identifier is quoted). `$type` flows down from groups. `$extensions`, `$deprecated` and `$schema` are ignored, and duplicate JSON object keys resolve last-wins. Any other `$` key (such as `$extends`), a `null` value, and composite values such as `shadow` or `typography` are errors.

Names follow DTCG: not empty, no leading `$`, no `.`, `{` or `}`. A path cannot be both a token and a group, so `a` and `a.b` cannot share a layer, and `export_json` refuses the pair when it spans layers.

## Limits and errors

Input is checked before it is decoded: at most `max_json_bytes` (2 MiB), nesting at most `max_json_depth` (64) levels, valid UTF-8 without NUL bytes, and one JSON object with nothing after it. One document may define `max_tokens` (16384) tokens. An alias chain may take `max_alias_depth` (64) hops. A cycle is reported with its full chain, and a missing target by name.

`to_vss` returns an error rather than a line the stylesheet parser would read differently: a path with characters outside `[A-Za-z0-9_-]`, two paths that map to one name (`a.b` and `a-b`), or a value that is empty or holds a control character, `;`, `{`, `}`, a comment marker, or an unclosed quote or parenthesis.
