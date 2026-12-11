# globmatch

Opt-in glob and ordered path-rule matching for file pickers, search filters and path scoping, with no imports. Matching is a dynamic program over pattern and path size, so no pattern can cause catastrophic backtracking.

Syntax: `*` and `?` stay inside one path segment (both also match a leading `.`), `[a-z]`, `[!a-z]` and `[^a-z]` match one code point, `\` escapes the next character (`\*`), and `**` as a whole segment matches zero or more segments. A pattern is anchored to the whole path, so `*.log` matches `a.log` but not `logs/a.log`; write `**/*.log` for any depth. Malformed stars (`***`, `a**b`), unclosed, empty or reversed classes, a `/` inside a class, a POSIX `[:`, `[=` or `[.` inside a class (`[[:alpha:]]`, `[[=a=]]`, `[[.a.]]`; escape the `[` as in `[\[:]` to match it), a trailing `\`, an escaped `/` or `\` and invalid UTF-8 are refused with fixed error text. Other dialects are not expanded: `{a,b}`, a leading `!`, `@(a|b)` and `:` (as in `C:/dir`) are plain characters, so use `.exclude` rules for negation. A negated class covering every allowed code point compiles and matches nothing, and a range such as `[+-0]` may span `/` but never matches it.

Paths use `/` only: empty segments are dropped, `\` is refused, and `.` and `..` are not resolved. Patterns and paths also refuse C0 controls (tab included), DEL, C1 controls, U+2028, U+2029 and the 12 bidirectional controls (U+061C, U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069). A rule set lets the last matching rule win, so a later `.include` re-admits what an earlier `.exclude` removed. Patterns are limited to `max_pattern_bytes` (256) and paths to `max_path_bytes` (1024), counted in bytes. `RuleOptions.max_rules` defaults to `default_max_rules` (128) and accepts 1 through `max_rules_limit` (512).

On `Pattern{}`, `RuleSet{}` and values decoded from JSON, `matches`, `add_rule`, `clear`, `evaluate` and `filter_paths` return an error, while `source` returns `''` and `len` returns 0.

```v
import ui.globmatch

fn main() {
	p := globmatch.compile('src/**/*.v', globmatch.MatchOptions{}) or { panic(err) }
	deep := p.matches('src/ui/widgets/button.v') or { panic(err) }
	flat := p.matches('src/main.v') or { panic(err) }
	other := p.matches('docs/readme.md') or { panic(err) }
	assert deep && flat && !other
	mut rules := globmatch.new_rule_set(globmatch.RuleOptions{}) or { panic(err) }
	rules.add_rule(globmatch.Rule{ pattern: '**/*.log' }) or { panic(err) }
	rules.add_rule(globmatch.Rule{ pattern: 'keep.log', kind: .include }) or { panic(err) }
	kept := rules.filter_paths(['a.log', 'keep.log', 'main.v']) or { panic(err) }
	assert kept == ['keep.log', 'main.v']
}
```
