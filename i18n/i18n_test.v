module i18n

fn test_normalize_locale_chain_and_rtl() {
	assert normalize_locale('en')! == 'en'
	assert normalize_locale('EN_us')! == 'en-US'
	assert normalize_locale('zh_hant_tw')! == 'zh-Hant-TW'
	assert normalize_locale('zh-cmn-hans-cn')! == 'zh-cmn-Hans-CN'
	assert normalize_locale('ar-aao-latn')! == 'ar-aao-Latn'
	assert normalize_locale('es_419')! == 'es-419'
	assert normalize_locale('sr-Cyrl-RS')! == 'sr-Cyrl-RS'
	assert normalize_locale('en-US-u-ca-gregory')! == 'en-US-u-ca-gregory'
	assert normalize_locale('en-x-US')! == 'en-x-us'
	assert normalize_locale('en-x-1')! == 'en-x-1'

	for bad in ['', 'e', 'english', '12', 'en-', '-en', 'en--US', 'en_US_123456789', 'en-a-b-c-d-e-f',
		'en-x', 'en-u-x-foo', 'en-u-ca-u-nu', 'en US', 'en\nUS', 'en-caf\xc3\xa9'] {
		if _ := normalize_locale(bad) {
			assert false, 'expected invalid locale error'
		}
	}

	assert locale_chain('zh_hant_tw', 'en_US')! == ['zh-Hant-TW', 'zh-Hant', 'zh', 'en-US', 'en']
	assert locale_chain('en-US', 'en-US')! == ['en-US', 'en']
	assert locale_chain('en-u-ca-gregory', 'en')! == ['en-u-ca-gregory', 'en-u-ca', 'en']
	assert locale_chain('en-x-1', 'en')! == ['en-x-1', 'en']
	assert locale_chain('en-x-a-b', 'en')! == ['en-x-a-b', 'en-x-a', 'en']
	assert locale_chain('en-u-ca-x-1-2', 'en')! == ['en-u-ca-x-1-2', 'en-u-ca-x-1', 'en-u-ca',
		'en']
	mut priv_cat := Catalog{}
	priv_cat.set('en-x-a', 'g', 'private')!
	priv_cat.set('en', 'g', 'generic')!
	assert priv_cat.format('en-x-a-b', 'g', {})! == 'private'

	// Explicit 4-letter script subtag anywhere before first singleton overrides default language direction.
	for sc in rtl_scripts {
		assert is_rtl('und-${sc}')!
	}
	for lang in rtl_langs {
		assert is_rtl(lang)!
	}
	for rtl in ['ar-EG', 'he-IL', 'ur-PK', 'az-Arab-IR', 'hu-Hung', 'otk-Orkh'] {
		assert is_rtl(rtl)!
	}
	for ltr in ['ar-Latn', 'ar-aao-Latn', 'ar-arb-Latn', 'en-US', 'en-1234', 'ja-JP', 'hu'] {
		assert !is_rtl(ltr)!
	}
}

fn test_plural_categories_and_min_i64_safety() {
	// Default 1/other (including English, German, Turkish, Hungarian, Marathi).
	for loc in ['en-US', 'de', 'tr', 'hu', 'mr'] {
		assert plural_category(loc, 0)! == .other
		assert plural_category(loc, 1)! == .one
		assert plural_category(loc, -1)! == .one
		assert plural_category(loc, 2)! == .other
	}

	// Arabic 6-form rules.
	assert plural_category('ar', 0)! == .zero
	assert plural_category('ar', 1)! == .one
	assert plural_category('ar', 2)! == .two
	assert plural_category('ar', 3)! == .few
	assert plural_category('ar', 10)! == .few
	assert plural_category('ar', 11)! == .many
	assert plural_category('ar', 99)! == .many
	assert plural_category('ar', 100)! == .other
	assert plural_category('ar', 103)! == .few

	// East Slavic (ru/uk/be -> many), South Slavic (sr/hr/bs -> other), and Polish.
	for loc in ['ru-RU', 'uk', 'be'] {
		assert plural_category(loc, 1)! == .one
		assert plural_category(loc, 21)! == .one
		assert plural_category(loc, 11)! == .many
		assert plural_category(loc, 2)! == .few
		assert plural_category(loc, 24)! == .few
		assert plural_category(loc, 12)! == .many
		assert plural_category(loc, 5)! == .many
	}
	for loc in ['sr', 'hr', 'bs'] {
		assert plural_category(loc, 1)! == .one
		assert plural_category(loc, 21)! == .one
		assert plural_category(loc, 2)! == .few
		assert plural_category(loc, 5)! == .other
		assert plural_category(loc, 11)! == .other
	}
	assert plural_category('pl', 1)! == .one
	assert plural_category('pl', 21)! == .many
	assert plural_category('pl', 22)! == .few

	// Czech/Slovak, Romance million-many (fr/pt/pt-PT/es/it), 0..1, other-only, and min_i64.
	for loc in ['cs', 'sk'] {
		assert plural_category(loc, 1)! == .one
		assert plural_category(loc, 3)! == .few
		assert plural_category(loc, 5)! == .other
	}
	for loc in ['fr-FR', 'pt', 'pt-BR'] {
		assert plural_category(loc, 0)! == .one
		assert plural_category(loc, 1)! == .one
		assert plural_category(loc, 2)! == .other
		assert plural_category(loc, 1000000)! == .many
		assert plural_category(loc, 1000001)! == .other
	}
	for loc in ['pt-PT', 'pt-Latn-PT', 'es', 'it'] {
		assert plural_category(loc, 0)! == .other
		assert plural_category(loc, 1)! == .one
		assert plural_category(loc, 2)! == .other
		assert plural_category(loc, 1000000)! == .many
		assert plural_category(loc, 2000000)! == .many
		assert plural_category(loc, 1000001)! == .other
	}
	for loc in ['hi', 'fa', 'bn', 'gu', 'hy', 'kn', 'zu'] {
		assert plural_category(loc, 0)! == .one
		assert plural_category(loc, 1)! == .one
		assert plural_category(loc, 2)! == .other
	}
	for loc in ['ja', 'ko', 'zh', 'vi', 'th', 'id', 'ms', 'my', 'lo', 'km', 'bo'] {
		assert plural_category(loc, 0)! == .other
		assert plural_category(loc, 1)! == .other
	}
	min_i64 := i64(-9223372036854775807) - i64(1)
	// |min_i64| = 9223372036854775808 -> mod100 = 8 -> Arabic .few, English .other.
	assert plural_category('ar', min_i64)! == .few
	assert plural_category('en', min_i64)! == .other
}

fn test_catalog_format_plurals_fallback_escaping_and_isolation() {
	// Zero-value catalog defaults fallback to 'en'.
	mut zero := Catalog{}
	assert zero.fallback_locale() == 'en'
	zero.set('en', 'hi', 'Hi {{literal}} {name}!')!
	assert zero.has('fr-FR', 'hi')!
	assert !zero.has('fr-FR', 'missing')!
	// Single-pass interpolation never re-expands placeholder syntax inside parameter values.
	assert zero.format('fr-FR', 'hi', {
		'name': '{other}'
	})! == 'Hi {literal} {other}!'

	mut cat := new_catalog('en-US')!
	assert cat.fallback_locale() == 'en-US'
	cat.set('en', 'greet', 'Hello, {name}!')!
	cat.set('en-GB', 'greet', 'Hallo, {name}!')!
	assert cat.format('en_GB', 'greet', {
		'name': 'Ada'
	})! == 'Hallo, Ada!'
	assert cat.format('en-AU', 'greet', {
		'name': 'Ada'
	})! == 'Hello, Ada!'
	assert cat.format('de-DE', 'greet', {
		'name': 'Ada'
	})! == 'Hello, Ada!'

	// Missing parameter and missing key fail closed.
	if _ := cat.format('en', 'greet', {}) {
		assert false, 'expected missing param error'
	}
	if _ := cat.format('en', 'unknown', {}) {
		assert false, 'expected missing key error'
	}

	// Plural formatting uses matched locale's plural rule, falls back to .other, and binds {count}.
	mut en_forms := {
		PluralCategory.one:   '{count} file in {dir}'
		PluralCategory.other: '{count} files in {dir}'
	}
	cat.set_plural('en', 'files', en_forms)!
	// Mutating caller map after set_plural must not affect stored catalog.
	en_forms[.other] = 'TAMPERED'
	assert cat.format_plural('en-US', 'files', 1, {
		'dir': 'docs'
	})! == '1 file in docs'
	assert cat.format_plural('en-US', 'files', 5, {
		'dir': 'docs'
	})! == '5 files in docs'
	// Fallback from ru-RU to en uses en's rule (21 -> .other, not Russian .one!).
	assert cat.format_plural('ru-RU', 'files', 21, {
		'dir': 'docs'
	})! == '21 files in docs'
	// Explicit count param overrides auto-formatted count.
	assert cat.format_plural('en', 'files', 1200, {
		'dir':   'docs'
		'count': '1,200'
	})! == '1,200 files in docs'
	// Missing specific category (.few) falls back to .other in matched locale.
	cat.set_plural('ru', 'files', {
		PluralCategory.one:   '{count} fail'
		PluralCategory.other: '{count} failov'
	})!
	assert cat.format_plural('ru-RU', 'files', 21, {})! == '21 fail'
	assert cat.format_plural('ru-RU', 'files', 22, {})! == '22 failov'

	// Copy-on-write value isolation across nested message and plural maps.
	mut copy_cat := cat
	copy_cat.set('en', 'greet', 'Changed {name}')!
	copy_cat.set_plural('en', 'files', {
		PluralCategory.other: 'mutated {count}'
	})!
	assert copy_cat.format('en', 'greet', {
		'name': 'B'
	})! == 'Changed B'
	assert cat.format('en', 'greet', {
		'name': 'B'
	})! == 'Hello, B!'
	assert cat.format_plural('en', 'files', 1, {
		'dir': 'd'
	})! == '1 file in d'
}

fn test_validation_templates_caps_white_space_and_utf8() {
	mut cat := new_catalog('en')!

	// Malformed templates fail early at set/set_plural.
	for bad_tmpl in ['{unclosed', 'stray}', '{}', '{a b}', '{a{b}}', 'x\x00y', 'x\x7fy', 'x\xc2\x85y',
		'\xc3', '\xc0\xaf', '\xed\xa0\x80', '\xf4\x90\x80\x80'] {
		if _ := cat.set('en', 'k', bad_tmpl) {
			assert false, 'expected invalid template error'
		}
	}
	if _ := cat.set_plural('en', 'no_other', {
		PluralCategory.one: '{count}'
	}) {
		assert false, 'expected missing .other error'
	}

	// All 25 Unicode White_Space code points, DEL, C0/C1, and malformed UTF-8 rejected in keys/params.
	mut spaces := [rune(0x20), rune(0x85), rune(0xa0), rune(0x1680), rune(0x2028), rune(0x2029),
		rune(0x202f), rune(0x205f), rune(0x3000)]
	for cp in 0x09 .. 0x0e {
		spaces << rune(cp)
	}
	for cp in 0x2000 .. 0x200b {
		spaces << rune(cp)
	}
	assert spaces.len == 25
	mut ws_rejected := 0
	for r in spaces {
		s := 'a' + r.str() + 'b'
		if _ := cat.set('en', s, 'ok') {
			assert false
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
			ws_rejected++
		}
		if _ := cat.set('en', 'ok', '{' + s + '}') {
			assert false
		} else {
			ws_rejected++
		}
	}
	assert ws_rejected == 50

	for bad_key in ['', 'a\x01b', 'a\x7fb', 'a\xc2\x80b', 'a\xc2\x9fb', '\xc3', '\xe2\x82', '\x80',
		'\xc0\xaf', '\xe0\x80\x80', '\xed\xa0\x80', '\xf0\x80\x80\x80', '\xf4\x90\x80\x80'] {
		if _ := cat.set('en', bad_key, 'v') {
			assert false, 'expected invalid key error'
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
		}
	}

	// Parameter count cap (max_params) and invalid param validation.
	cat.set('en', 'plain', 'ok')!
	mut too_many := map[string]string{}
	for i in 0 .. max_params + 1 {
		too_many['p${i}'] = 'v'
	}
	if _ := cat.format('en', 'plain', too_many) {
		assert false, 'expected max_params error'
	}
	if _ := cat.format('en', 'plain', {
		'bad key': 'v'
	}) {
		assert false, 'expected bad param key error'
	}
	if _ := cat.format('en', 'plain', {
		'ok': 'bad\x00val'
	}) {
		assert false, 'expected bad param value error'
	}

	// Locale cap (max_locales = 256) enforced across both set and set_plural.
	mut loc_cat := new_catalog('en')!
	for i in 0 .. max_locales {
		loc_cat.set('en-r${i:03}', 'k', 'v')!
	}
	if _ := loc_cat.set('en-r999', 'k', 'v') {
		assert false, 'expected max_locales error on set'
	}
	if _ := loc_cat.set_plural('en-r999', 'p', {
		PluralCategory.other: '{count}'
	}) {
		assert false, 'expected max_locales error on set_plural'
	}
	// Updating an existing locale at cap still succeeds for both set and set_plural.
	loc_cat.set('en-r000', 'k2', 'v2')!
	loc_cat.set_plural('en-r000', 'p2', {
		PluralCategory.other: '{count}'
	})!

	// Combined per-locale key cap (max_keys_per_locale = 4096 across messages + plurals in both directions).
	mut key_cat := new_catalog('en')!
	for i in 0 .. max_keys_per_locale - 1 {
		key_cat.set('en', 'k${i}', 'v')!
	}
	key_cat.set_plural('en', 'p0', {
		PluralCategory.other: '{count}'
	})!
	// Neither map alone is at 4096 (4095 messages + 1 plural = 4096), so both set and set_plural must reject new keys.
	if _ := key_cat.set('en', 'overflow', 'v') {
		assert false, 'expected combined max_keys_per_locale error on set'
	}
	if _ := key_cat.set_plural('en', 'extra_plural', {
		PluralCategory.other: '{count}'
	}) {
		assert false, 'expected combined max_keys_per_locale error on set_plural'
	}
	assert !key_cat.has('en', 'overflow')!
	assert !key_cat.has('en', 'extra_plural')!
	key_cat.set('en', 'k0', 'replaced')!
	assert key_cat.format('en', 'k0', {})! == 'replaced'
}
