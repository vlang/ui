# wordwrap

Opt-in, integer-only soft wrap over measured tokens: greedy or balanced line breaking, hanging indents, hard breaks, a max-lines ellipsis and token-to-line lookup. Import `ui.wordwrap`; the caller measures text and passes widths in.

- Bounds, with both ends included: `max_width` 1 through 1000000, `first_indent` and `hang_indent` 0 through `max_width - 1`, `max_lines` 0 through 4096 (0 means 4096), `ellipsis_width` 0 through `max_width - hang_indent`, token `width` 0 through 1000000, at most 4096 tokens and a total token width of at most 2000000000 (`max_*_limit` constants).
- Tokens: `normal` needs width 1 or more, and `hard_break` needs width 0 and ends a paragraph. Only `space` tokens and hard breaks are break points, so a `no_break` token stays in the run of the tokens around it and a run wider than the line gets a line of its own. Spaces inside a line keep their widths, and spaces at the start or end of a line are dropped.
- Layout: each paragraph starts with `first_indent`, and its later lines use `hang_indent`. `balanced` minimizes the sum of squared slack over every line of a paragraph but the last, counts a run wider than its line as no slack and breaks ties toward longer earlier lines. It breaks the whole paragraph before `max_lines` is applied, so a cut layout can keep fewer tokens than under `greedy`. Past `max_lines`, the last kept line drops tokens from its end, never ending on a space, until its indent, width and ellipsis fit in `max_width` or no token is left. A truncated line that opens a paragraph can stay wider when `first_indent + ellipsis_width` exceeds `max_width`, and `max_line_width` counts the ellipsis.
- Errors: `new` returns an error for any option outside the bounds, and `set_width` and `set_mode` do too and leave the receiver unchanged. `wrap` returns an error for a bad token, count or total width. `locate` also returns an error for an index below 0 or above `tokens.len`, and for a layout that is empty, has more than 4096 lines or has a line that does not fit the tokens. A line fits when it starts no earlier than the line before it ends, ends between its own start and `tokens.len`, has an indent of 0 through 999999 and has a width equal to the sum of its tokens. Messages are fixed and never echo input.
- Zero value: a `Wrapper{}` or a JSON-decoded one is not initialized because every field is `@[skip]`. `is_initialized` returns false and never fails; `options`, `wrap`, `locate`, `set_width` and `set_mode` all return an error on it.
- Copies and cost: `Wrapper` holds only plain values, so a copy is independent, setters assign a whole new options value and each `wrap` builds fresh line storage with no spare capacity. Greedy `wrap` is O(n), balanced is O(n * k) with k the runs per line, and `locate` is O(n + lines).

```v
module main

import ui.wordwrap

fn main() {
	w := wordwrap.new(wordwrap.Options{ max_width: 10, mode: .balanced }) or { panic('new failed') }
	n := wordwrap.Token{ width: 4, kind: .normal }
	s := wordwrap.Token{ width: 1, kind: .space }
	tokens := [n, s, n, s, n]
	// Keep tokens available for locate when ownership checking is enabled.
	layout := w.wrap(tokens.clone()) or { panic('wrap failed') }
	if layout.lines.len != 2 || layout.lines[0].end_token != 3 { panic('unexpected lines') }
	pos := w.locate(layout, tokens, 4) or { panic('locate failed') }
	if pos.line != 1 || pos.x != 0 { panic('unexpected position') }
	if wordwrap.Wrapper{}.is_initialized() { panic('zero value must not be initialized') }
}
```
