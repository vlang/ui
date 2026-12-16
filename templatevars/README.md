# `ui.templatevars`

Opt-in state for a text template with `{{name}}` placeholders (`import ui.templatevars`), such as a snippet, an email, a SQL query or a prompt that an agent composes. It has no imports and no global state, and it draws nothing: the application shows the fields from `slots()` and highlights the output with the spans from `render`.

```v
import ui.templatevars

mut t := templatevars.parse('Dear {{name}}, reply in a {{tone}} tone to {{name}}. {{{{raw}}}}')!
t.define_slot(name: 'tone', choices: ['formal', 'casual'], default_value: 'formal')!
t.define_slot(name: 'name', required: true, max_len: 40)!
preview := t.render(false)!
assert preview.text == 'Dear {{name}}, reply in a formal tone to {{name}}. {{raw}}'
assert preview.missing == ['name'] && preview.spans[1].status == .default_used
t.set_value('name', 'Ada')!
done := t.render(true)!
span := done.spans[2]
assert done.text[span.start_byte..span.end_byte] == 'Ada' && span.occurrence == 1
```

## Semantics

- **Parsing**: `parse` reads the source left to right. `{{{{` stands for a literal `{{` and `}}}}` for `}}`. Any other `{{` opens a placeholder that ends at the next `}}`, and a `}}` outside a placeholder is an error, as is an unclosed `{{`. A single `{` or `}`, as in JSON or code, is literal text.
- **Limits**: a source has at most 16384 bytes, 512 placeholders and 128 distinct slots. A name has 1 to 64 bytes without braces, control characters or any of the 25 Unicode `White_Space` characters. `Config.max_rendered_bytes` is 65536 by default and 1 to 262144.
- **Slots**: slots start optional, without a default or choices, with `max_len` 1024. `define_slot` replaces those rules for a slot the source names: `max_len` 1 to 4096, at most 64 distinct choices that fit `max_len`, and a default that, when not empty, fits `max_len` and the choices. It fails, changing nothing, when the current value breaks the new rules.
- **Values**: `set_value` accepts a value of at most `max_len` bytes that is one of the choices when there are any. A required slot refuses the empty string, while another slot may be bound to it. `clear_value` returns false when the slot had no value, and `clear_all_values` returns how many slots had one.
- **Rendering**: each placeholder takes the bound value (`.bound`), else a non-empty default (`.default_used`). Otherwise `render(true)` fails, and `render(false)` keeps the raw `{{name}}` (`.missing`) and lists the name once in `missing`. `text[start_byte..end_byte]` is the text of a span, `source_start..source_end` its placeholder, and `occurrence` counts earlier spans with the same name.
- **Safety**: sources, defaults, choices and values are UTF-8 (RFC 3629) without control characters other than tab, LF and CR, and without the 12 bidi controls such as U+202E. A render that would pass `max_rendered_bytes` fails before it grows. A failed call changes nothing, its error never repeats the input, and copies of a template never share slots.
- **Zero values**: `Template{}` and a value decoded from JSON fail in every changing call and in `render`. `is_initialized`, `slot_count`, `slots`, `missing_slots` and `value_of` return false, 0, empty lists or `none` for them, and `value_of` returns `none` for a name that has no bound value.
