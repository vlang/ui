# `ui.mentions`

Opt-in search for inline triggers such as `@name`, `#tag` and `/command` (`import ui.mentions`). It has no imports and no global state. It tells an application which trigger the caret is in, puts the chosen text in its place and lists the triggers of a finished message. It draws nothing and knows no names: show the choices with any `ui` list.

## Usage

```v
import ui.mentions

matcher := mentions.new_matcher([
	mentions.TriggerRule{ sigil: `@`, allow_spaces: true },
	mentions.TriggerRule{ sigil: `/`, start_of_line_only: true },
])!
text := 'ask @Jane D'
assert matcher.detect(text, text.len)!.query == 'Jane D'
result := matcher.accept(text, text.len, '@jane.doe', true)!
assert result.text == 'ask @jane.doe ' && result.caret == result.text.len
tokens := matcher.extract_all('/ask @jane.doe for help')!
assert tokens.map(it.query) == ['ask', 'jane.doe']
```

## Semantics

- **Start**: a trigger starts at the start of the text or after one of the 25 Unicode `White_Space` code points, so `user@example.com`, `a/b` and `(@x)` have none. With `start_of_line_only` it starts only at the start of the text or right after `\n`.
- **Query**: `detect` returns the nearest trigger to the left whose query, up to the caret, its rule allows. White space ends a query. With `allow_spaces` U+0020 does not, so the trigger stays active after a finished name until other white space, such as a tab or line break, follows, a nearer eligible trigger takes over or the query exceeds `max_query_len` bytes (64 by default): close the list when nothing matches.
- **Accept**: `accept` replaces the sigil and the query up to the caret. Text after the caret stays. With `append_space` the caret ends up after one space, which is inserted unless the next character already is U+0020. Without an active trigger it returns the text and caret unchanged and `applied` is `false`.
- **Extract**: `extract_all` ends every token at white space, also with `allow_spaces`, and keeps punctuation: `@al,` gives `al,`. It leaves out a lone sigil and a query that is too long.
- **Limits**: offsets are bytes, while `TextSelection` counts runes and `text_area_caret` UTF-16 units. A matcher has 1 to 16 rules, each with its own ASCII punctuation sigil and a query limit of 1 to 128 bytes. Texts are UTF-8 of at most 16384 bytes without control characters other than tab, `\n` and `\r`, replacements one line of 1 to 256 bytes without any. More than 512 tokens is an error. Errors do not repeat the input, and `Matcher{}` fails closed.
