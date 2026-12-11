// Module i18n provides BCP 47 locale normalization, fallback chains, RTL script/language
// detection, CLDR integer cardinal pluralization, and a bounded copy-on-write message
// catalog with validated placeholder interpolation, with zero imports and zero globals.
module i18n

pub const max_locales = 256
pub const max_keys_per_locale = 4096
pub const max_params = 64

const rtl_scripts = ['Adlm', 'Arab', 'Armi', 'Avst', 'Chrs', 'Cprt', 'Elym', 'Gara', 'Hatr', 'Hebr',
	'Hung', 'Khar', 'Lydi', 'Mand', 'Mani', 'Mend', 'Merc', 'Mero', 'Narb', 'Nbat', 'Nkoo', 'Orkh',
	'Ougr', 'Palm', 'Phli', 'Phlp', 'Phnx', 'Prti', 'Rohg', 'Samr', 'Sarb', 'Sidt', 'Sogd', 'Sogo',
	'Syrc', 'Thaa', 'Yezi']!
const rtl_langs = ['ae', 'ar', 'arc', 'azb', 'bal', 'bgn', 'ckb', 'dv', 'fa', 'glk', 'he', 'iw',
	'ji', 'ks', 'lrc', 'mzn', 'nqo', 'pnb', 'ps', 'rhg', 'sd', 'sdh', 'syr', 'ug', 'ur', 'yi']!
const east_slavic_langs = ['ru', 'uk', 'be']!
const south_slavic_langs = ['sr', 'hr', 'bs']!
const million_many_langs = ['fr', 'pt', 'es', 'it']!
const zero_one_langs = ['hi', 'fa', 'bn', 'gu', 'hy', 'kn', 'zu']!
const other_only_langs = ['ja', 'ko', 'zh', 'vi', 'th', 'id', 'ms', 'my', 'lo', 'km', 'bo']!

// PluralCategory matches the six CLDR cardinal plural categories.
pub enum PluralCategory {
	zero
	one
	two
	few
	many
	other
}

// Catalog stores localized message templates and plural forms with copy-on-write isolation.
// Its zero value is valid and uses 'en' as the fallback locale.
pub struct Catalog {
	fallback string
mut:
	messages map[string]map[string]string
	plurals  map[string]map[string]map[PluralCategory]string
}

// new_catalog creates an empty Catalog with a normalized fallback locale.
pub fn new_catalog(fallback_locale string) !Catalog {
	return Catalog{ fallback: normalize_locale(fallback_locale)! }
}

// fallback_locale returns the catalog's normalized fallback locale (default 'en').
pub fn (c &Catalog) fallback_locale() string {
	return if c.fallback == '' { 'en' } else { c.fallback }
}

// normalize_locale validates a BCP 47-style ASCII locale tag (1..6 hyphen/underscore-separated
// subtags, 2..3-letter primary language, 1..8-char subtags) and returns its canonical form
// (lowercase language, Titlecase 4-letter script, UPPERCASE 2-letter region before extensions).
pub fn normalize_locale(raw string) !string {
	if raw == '' || raw.len > 64 {
		return error('i18n: locale must be 1..64 ASCII bytes')
	}
	parts := split_locale(raw)!
	if parts.len < 1 || parts.len > 6 {
		return error('i18n: locale must contain 1..6 subtags')
	}
	if parts[0].len < 2 || parts[0].len > 3 || !is_ascii_tag(parts[0], false) {
		return error('i18n: primary language subtag must be 2..3 ASCII letters')
	}
	mut out := []string{cap: parts.len}
	out << ascii_case(parts[0], 0)
	mut in_ext := false
	mut in_priv := false
	mut seen_ext := map[string]bool{}
	for i := 1; i < parts.len; i++ {
		seg := parts[i]
		low := ascii_case(seg, 0)
		if seg.len == 1 && !in_priv {
			if i == parts.len - 1 || (low != 'x' && parts[i + 1].len == 1) || low in seen_ext {
				return error('i18n: invalid or duplicate extension singleton in locale')
			}
			seen_ext[low] = true
			in_ext = true
			in_priv = low == 'x'
			out << low
		} else if !in_ext && seg.len == 4 && is_ascii_tag(seg, false) {
			out << ascii_case(seg, 2)
		} else if !in_ext && seg.len == 2 && is_ascii_tag(seg, false) {
			out << ascii_case(seg, 1)
		} else {
			out << low
		}
	}
	return out.join('-')
}

// locale_chain returns the deduplicated fallback search chain for locale followed by fallback.
pub fn locale_chain(locale string, fallback string) ![]string {
	norm := normalize_locale(locale)!
	fb := normalize_locale(fallback)!
	mut out := []string{}
	append_prefixes(norm, mut out)
	append_prefixes(fb, mut out)
	return out
}

// is_rtl reports whether locale uses a right-to-left writing direction.
// An explicit 4-letter script subtag anywhere before the first extension singleton takes precedence.
pub fn is_rtl(locale string) !bool {
	parts := normalize_locale(locale)!.split('-')
	for p in parts[1..] {
		if p.len == 1 { break }
		if p.len == 4 && is_ascii_tag(p, false) {
			return p in rtl_scripts
		}
	}
	return parts[0] in rtl_langs
}

// plural_category selects the CLDR integer cardinal plural category for locale and count across
// the built-in language families (Arabic, East Slavic, South Slavic, Polish, Czech/Slovak,
// fr/pt/es/it million-many and pt-PT vs pt, 0..1, other-only, and default 1/other for unlisted
// languages), using unsigned magnitude so min_i64 never overflows.
pub fn plural_category(locale string, count i64) !PluralCategory {
	parts := normalize_locale(locale)!.split('-')
	lang := parts[0]
	n := if count < 0 { ~u64(count) + u64(1) } else { u64(count) }
	m10 := n % 10
	m100 := n % 100
	if lang == 'ar' {
		if n == 0 { return .zero }
		if n == 1 { return .one }
		if n == 2 { return .two }
		if m100 >= 3 && m100 <= 10 { return .few }
		return if m100 >= 11 && m100 <= 99 { PluralCategory.many } else { PluralCategory.other }
	}
	if lang in east_slavic_langs || lang in south_slavic_langs || lang == 'pl' {
		if (lang == 'pl' && n == 1) || (lang != 'pl' && m10 == 1 && m100 != 11) { return .one }
		if m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14) { return .few }
		return if lang in south_slavic_langs { PluralCategory.other } else { PluralCategory.many }
	}
	if lang == 'cs' || lang == 'sk' {
		if n == 1 { return .one }
		return if n >= 2 && n <= 4 { PluralCategory.few } else { PluralCategory.other }
	}
	if lang in million_many_langs {
		if n > 0 && n % 1000000 == 0 { return .many }
		if lang == 'fr' || (lang == 'pt' && !has_region_before_ext(parts, 'PT')) {
			return if n <= 1 { .one } else { .other }
		}
		return if n == 1 { .one } else { .other }
	}
	if lang in zero_one_langs { return if n <= 1 { .one } else { .other } }
	if lang in other_only_langs { return .other }
	return if n == 1 { .one } else { .other }
}

// set stores or replaces a validated message template for locale and key (copy-on-write).
pub fn (mut c Catalog) set(locale string, key string, template string) ! {
	loc := normalize_locale(locale)!
	validate_key(key)!
	validate_template(template)!
	c.check_locale_cap(loc)!
	mut inner := (c.messages[loc] or { map[string]string{} }).clone()
	if key !in inner && c.locale_key_count(loc) >= max_keys_per_locale {
		return error('i18n: locale exceeds ${max_keys_per_locale} keys')
	}
	inner[key] = template
	mut outer := c.messages.clone()
	outer[loc] = inner
	c.messages = outer
}

// set_plural stores or replaces validated plural templates for locale and key (copy-on-write).
// forms must include PluralCategory.other.
pub fn (mut c Catalog) set_plural(locale string, key string, forms map[PluralCategory]string) ! {
	loc := normalize_locale(locale)!
	validate_key(key)!
	if PluralCategory.other !in forms {
		return error('i18n: plural forms must include PluralCategory.other')
	}
	mut copied := map[PluralCategory]string{}
	for cat, tmpl in forms {
		validate_template(tmpl)!
		copied[cat] = tmpl
	}
	c.check_locale_cap(loc)!
	mut inner := (c.plurals[loc] or { map[string]map[PluralCategory]string{} }).clone()
	if key !in inner && c.locale_key_count(loc) >= max_keys_per_locale {
		return error('i18n: locale exceeds ${max_keys_per_locale} keys')
	}
	inner[key] = copied
	mut outer := c.plurals.clone()
	outer[loc] = inner
	c.plurals = outer
}

// has reports whether key exists as a message or plural entry along the locale fallback chain.
pub fn (c &Catalog) has(locale string, key string) !bool {
	validate_key(key)!
	for loc in locale_chain(locale, c.fallback_locale())! {
		if key in c.messages[loc] || key in c.plurals[loc] { return true }
	}
	return false
}

// format resolves key along the locale fallback chain and substitutes validated params.
pub fn (c &Catalog) format(locale string, key string, params map[string]string) !string {
	validate_key(key)!
	validate_params(params)!
	for loc in locale_chain(locale, c.fallback_locale())! {
		if tmpl := c.messages[loc][key] { return scan_template(tmpl, params, true) }
	}
	return error('i18n: message key not found')
}

// format_plural resolves key along the locale fallback chain, picks the plural category
// for the matched locale and count (falling back to .other), and substitutes params
// (auto-binding {count} to count.str() unless overridden in params).
pub fn (c &Catalog) format_plural(locale string, key string, count i64, params map[string]string) !string {
	validate_key(key)!
	validate_params(params)!
	for loc in locale_chain(locale, c.fallback_locale())! {
		if forms := c.plurals[loc][key] {
			cat := plural_category(loc, count)!
			tmpl := forms[cat] or { forms[.other] }
			mut merged := params.clone()
			if 'count' !in merged { merged['count'] = count.str() }
			return scan_template(tmpl, merged, true)
		}
	}
	return error('i18n: plural key not found')
}

fn (c &Catalog) locale_key_count(loc string) int {
	return c.messages[loc].len + c.plurals[loc].len
}

fn has_region_before_ext(parts []string, region string) bool {
	for p in parts[1..] {
		if p.len == 1 { break }
		if p == region { return true }
	}
	return false
}

fn (c &Catalog) check_locale_cap(loc string) ! {
	if loc in c.messages || loc in c.plurals { return }
	mut seen := map[string]bool{}
	for k, _ in c.messages { seen[k] = true }
	for k, _ in c.plurals { seen[k] = true }
	if seen.len >= max_locales {
		return error('i18n: catalog exceeds ${max_locales} locales')
	}
}

fn split_locale(raw string) ![]string {
	mut parts := []string{}
	mut start := 0
	for i := 0; i <= raw.len; i++ {
		if i == raw.len || raw[i] == `-` || raw[i] == `_` {
			seg := raw[start..i]
			if seg.len == 0 || seg.len > 8 || !is_ascii_tag(seg, true) {
				return error('i18n: locale subtag must be 1..8 ASCII alphanumerics')
			}
			parts << seg
			start = i + 1
		}
	}
	return parts
}

fn append_prefixes(norm string, mut out []string) {
	parts := norm.split('-')
	x_idx := parts.index('x')
	for n := parts.len; n >= 1; n-- {
		if n < parts.len && parts[n - 1].len == 1 && (x_idx < 0 || n - 1 <= x_idx) { continue }
		tag := parts[..n].join('-')
		if tag !in out { out << tag }
	}
}

fn is_ascii_tag(s string, allow_digits bool) bool {
	for c in s {
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
			|| (allow_digits && c >= `0` && c <= `9`)) {
			return false
		}
	}
	return s != ''
}

// ascii_case maps ASCII letters according to mode: 0 = lower, 1 = upper, 2 = title.
fn ascii_case(s string, mode int) string {
	mut out := []u8{cap: s.len}
	for i, c in s {
		up := mode == 1 || (mode == 2 && i == 0)
		if up && c >= `a` && c <= `z` {
			out << c - 32
		} else if !up && c >= `A` && c <= `Z` {
			out << c + 32
		} else {
			out << c
		}
	}
	return out.bytestr()
}

fn validate_key(key string) ! {
	if key == '' || !utf8_valid(key, false, false) {
		return error('i18n: key must be non-empty valid UTF-8 without whitespace or controls')
	}
}

fn validate_params(params map[string]string) ! {
	if params.len > max_params {
		return error('i18n: params exceed ${max_params} entries')
	}
	for k, v in params {
		if k == '' || !utf8_valid(k, false, false) || !utf8_valid(v, true, true) {
			return error('i18n: invalid parameter key or value')
		}
	}
}

fn validate_template(tmpl string) ! {
	if !utf8_valid(tmpl, true, true) {
		return error('i18n: template must be valid UTF-8 without disallowed controls')
	}
	_ := scan_template(tmpl, map[string]string{}, false)!
}

fn scan_template(tmpl string, params map[string]string, resolve bool) !string {
	mut out := []u8{cap: tmpl.len}
	for i := 0; i < tmpl.len; i++ {
		c := tmpl[i]
		if c == `{` {
			if i + 1 < tmpl.len && tmpl[i + 1] == `{` {
				out << `{`
				i++
				continue
			}
			mut j := i + 1
			for j < tmpl.len && tmpl[j] != `}` && tmpl[j] != `{` { j++ }
			if j >= tmpl.len || tmpl[j] != `}` {
				return error('i18n: unclosed placeholder in template')
			}
			name := tmpl[i + 1..j]
			if name == '' || !utf8_valid(name, false, false) {
				return error('i18n: invalid placeholder name in template')
			}
			if resolve {
				val := params[name] or { return error('i18n: missing required template parameter') }
				out << val.bytes()
			}
			i = j
		} else if c == `}` {
			if i + 1 < tmpl.len && tmpl[i + 1] == `}` {
				out << `}`
				i++
				continue
			}
			return error('i18n: unmatched closing brace in template')
		} else {
			out << c
		}
	}
	return out.bytestr()
}

fn utf8_valid(s string, allow_space bool, allow_multiline bool) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		is_ml := allow_multiline && (c == `\t` || c == `\n` || c == `\r`)
		if (!is_ml && c < 0x20) || c == 0x7f || (!allow_space && c == ` `) { return false }
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f { return false }
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if !allow_space && ((n == 1 && c == 0xc2 && b == 0xa0)
			|| (n == 2 && is_unicode_ws3(c, b, s[i + 2]))) {
			return false
		}
		i += n + 1
	}
	return true
}

fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
