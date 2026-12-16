# i18n

`ui.i18n` provides BCP 47-style locale normalization, deterministic fallback chains, right-to-left (`is_rtl`) detection, CLDR integer cardinal pluralization, and a bounded copy-on-write message catalog with validated `{name}` placeholder interpolation. It is opt-in, has zero imports, and keeps no global mutable state.

## Example

```v
import ui.i18n

fn main() {
	mut cat := i18n.new_catalog('en-US')!
	cat.set('en', 'greeting', 'Hello, {name}!')!
	cat.set_plural('en', 'files', {
		.one:   '{count} file'
		.other: '{count} files'
	})!
	assert cat.format('en_GB', 'greeting', { 'name': 'Ada' })! == 'Hello, Ada!'
	assert cat.format_plural('en-US', 'files', 3, {})! == '3 files'
	assert i18n.is_rtl('ar-EG')!
}
```

## Semantics

- **Locales and RTL:** `normalize_locale` canonicalizes 1..6 ASCII subtags (`en_us` -> `en-US`, `zh_cmn_hant_tw` -> `zh-cmn-Hant-TW`), rejecting dangling, adjacent, or duplicate non-private extension singletons. `locale_chain` strips subtags right-to-left before falling back to the catalog fallback locale. `is_rtl` honors any explicit 4-letter script subtag before the first extension singleton (`ar-aao-Latn` -> `false`, `hu-Hung` -> `true`) ahead of default language direction.
- **Plural rules:** `plural_category` implements CLDR 48 integer cardinal rules for Arabic (`zero`/`one`/`two`/`few`/`many`/`other`), East Slavic (`ru`/`uk`/`be`), South Slavic (`sr`/`hr`/`bs`), Polish, Czech/Slovak, Romance million-`many` (`fr`/`pt`/`es`/`it`, distinguishing `pt-PT` from `pt`), `0..1` (`hi`/`fa`/`bn`/`gu`/`hy`/`kn`/`zu`), and `other`-only East/Southeast Asian languages (`ja`/`ko`/`zh`/`vi`/`th`/`id`/`ms`/`my`/`lo`/`km`/`bo`) using unsigned magnitude so `min_i64` never overflows; unlisted languages (including `en`, `de`, `tr`, `hu`, `mr`, `he`, `ro`, `lt`, `lv`, `sl`, `cy`, `ga`, `mt`) use the default `1`/`other` rule. `format_plural` evaluates plural rules for the matched locale, falls back to `.other`, and binds `{count}` automatically unless overridden.
- **Templates and safety:** `set` and `set_plural` validate templates upfront (`{{`/`}}` escape literal braces; unclosed `{`, stray `}`, invalid placeholder names, and missing `.other` forms fail closed) and copy on write across `Catalog` copies, capping locales (`max_locales` = 256), combined message+plural entries per locale (`max_keys_per_locale` = 4096), and parameters (`max_params` = 64).
