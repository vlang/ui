# `ui.commands`

Import `ui.commands` to filter and rank commands for a palette. Each registry keeps its own state. The caller renders the results and maps command IDs to actions.

## Usage

```v
import ui.commands

mut reg := commands.new_registry()
reg.register(commands.CommandSpec{ id: 'file.save', title: 'Save File', when_all: ['editor'] })!
reg.register(commands.CommandSpec{ id: 'app.quit', title: 'Exit', keywords: ['quit'] })!
reg.record_use('file.save', 1000)!
hits := reg.search('sf', ['editor'], false, 10)!
assert hits[0].command.id == 'file.save'
assert hits[0].title_spans.map(it.start) == [0, 5] // S and F
```

## Semantics

- A command applies when every `when_all` tag is in `active_context` and no `when_not` tag is. Tags are case-sensitive. With `include_disabled`, `search` includes disabled commands that satisfy the context.
- The query's characters must appear in order in the title, category, ID, or one keyword. Matching folds ASCII case and skips whitespace accepted by validation.
- From highest to lowest score, the tiers are exact title, title prefix, title word start, exact other field, other prefix, other word start, loose title match, and loose other match. A word starts after whitespace, `-`, `_`, `/`, `:`, or `.`. Consecutive characters and word starts increase loose-match scores.
- Results sort by descending score, most recent use, then ascending ID. A blank query lists applicable commands by most recent use, then ascending title and ID.
- Whenever the title matches, `title_spans` holds byte ranges with exclusive ends. Convert those offsets to rune offsets when passing them to `ui.PickerRange`.
- `record_use` takes logical milliseconds starting at zero. Times must be nondecreasing across the registry. `last_used_ms` is `-1` before the first use.
- Invalid UTF-8, control characters, line breaks, and values over the `max_*` limits produce errors without echoing the input or changing the registry. IDs and tags reject whitespace, titles and keywords must contain a non-whitespace character, and required and excluded tags must be disjoint. `unregister` and `is_available` return `false` for a valid, unregistered ID. Create registries with `new_registry` to enable their operations. Zero values and registries decoded from JSON reject those operations. Value copies are independent.
