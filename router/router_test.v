module router

// Loop values are cloned where a failure message reuses them, because -ownership builds of
// this file move by-value string arguments into the router.

fn test_route_matching_priority_and_tie_breaking() {
	mut r := new_router()
	// Register lowest-priority wildcard first to prove priority is independent of order.
	r.add_all([
		RouteDef{
			name:    'catch_all'
			pattern: '/*rest'
		},
		RouteDef{
			name:    'files_wild'
			pattern: '/files/*path'
		},
		RouteDef{
			name:    'files_root'
			pattern: '/files'
		},
		RouteDef{
			name:    'user_param'
			pattern: '/users/:id'
		},
		RouteDef{
			name:    'user_new'
			pattern: '/users/new'
		},
		RouteDef{
			name:    'home'
			pattern: '/'
		},
		RouteDef{
			name:    'user_param_dup_tie'
			pattern: '/users/:uid'
		},
	])!
	assert r.len() == 7

	// Exact root beats /*rest; '//' must NOT collapse to '/'.
	m_root := r.match_url('/')!
	assert m_root.name == 'home' && m_root.path == '/' && m_root.params.len == 0
	if _ := r.match_url('//') {
		assert false, 'expected "//" to be rejected even when "/" is registered'
	}

	// Static /users/new beats /users/:id and /*rest; trailing slash normalizes.
	m_new := r.match_url('/users/new/')!
	assert m_new.name == 'user_new' && m_new.path == '/users/new'

	// Earlier registration breaks equal-rank param ties (/users/:id beats /users/:uid).
	m_user := r.match_url('/users/42')!
	assert m_user.name == 'user_param' && m_user.params['id'] == '42'

	// Exact /files beats /files/*path on /files, while /files/a/b hits /files/*path (not /*rest).
	m_files_root := r.match_url('/files')!
	assert m_files_root.name == 'files_root'
	m_files_deep := r.match_url('/files/docs/a%20b/readme.md')!
	assert m_files_deep.name == 'files_wild' && m_files_deep.params['path'] == 'docs/a b/readme.md'

	// Wildcard captures must refuse segments containing decoded '/' (e.g. %2F traversal/ambiguity).
	for bad_wild_url in ['/files/..%2F..%2Fetc%2Fpasswd', '/files/%2Fetc/passwd', '/files/a%2F%2Fb',
		'/files/a%2Fb'] {
		if _ := r.match_url(bad_wild_url.clone()) {
			assert false, 'expected wildcard to reject ${bad_wild_url}'
		}
	}

	// Catch-all matches unmatched paths.
	m_other := r.match_url('/about/team')!
	assert m_other.name == 'catch_all' && m_other.params['rest'] == 'about/team'

	// Unmatched path on empty router fails cleanly.
	empty := Router{}
	if _ := empty.match_url('/') {
		assert false, 'expected no route match on empty router'
	}
}

fn test_url_parsing_percent_decoding_query_and_fragment() {
	mut r := new_router()
	r.add('item', '/items/:slug')!
	// Also register catch-all so oversized/65-segment URLs genuinely exercise parse_url bounds.
	r.add('any', '/*rest')!

	// RFC 3986 percent decoding: '+' stays literal '+', '%20' -> space, '%2F' -> '/' inside one segment.
	m := r.match_url('/items/a+b%20c%2Fd?tag=one&tag=two&flag&q=v%2Bui#sec%201')!
	assert m.name == 'item'
	assert m.path == '/items/a+b%20c%2Fd'
	assert m.raw_url == '/items/a+b%20c%2Fd?tag=one&tag=two&flag&q=v%2Bui#sec%201'
	assert m.params['slug'] == 'a+b c/d'
	assert m.query['tag'] == 'two'
	assert m.query['flag'] == ''
	assert m.query['q'] == 'v+ui'
	assert m.fragment == 'sec 1'

	// Empty query string and empty fragment are valid.
	m2 := r.match_url('/items/ok?#')!
	assert m2.query.len == 0 && m2.fragment == ''

	// Reject malformed URLs, empty/dot segments (raw and percent-encoded), bad escapes, controls, bounds.
	bad_urls := [
		'',
		'items/no-leading-slash',
		'//',
		'/items//a',
		'/items/.',
		'/items/..',
		'/items/%2e',
		'/items/%2e%2e',
		'/items/%2E%2E',
		'/items/%2',
		'/items/%ZZ',
		'/items/%00',
		'/items/%0a',
		'/items/%c2%85',
		'/items/%ff',
		'/items/a b',
		'/items/a\xc2\xa0b',
		'/items/a\xe2\x80\x83b',
		'/items/ok?a=1&&b=2',
		'/items/ok?=val',
		'/items/ok?a=%GG',
		'/items/ok#%2',
		'/' + 'a'.repeat(max_path_bytes),
		'/a'.repeat(max_segments + 1),
		'/items/ok?' + []string{len: max_query_params + 1, init: 'k${index}=1'}.join('&'),
	]
	for bad in bad_urls {
		if _ := r.match_url(bad.clone()) {
			assert false, 'expected match_url to reject ${bad}'
		}
	}
}

fn test_build_path_encoding_and_round_trip() {
	mut r := new_router()
	r.add_all([
		RouteDef{
			name:    'home'
			pattern: '/'
		},
		RouteDef{
			name:    'user_post'
			pattern: '/users/:user_id/posts/:slug'
		},
		RouteDef{
			name:    'files'
			pattern: '/files/*path'
		},
		RouteDef{
			name:    'cafe'
			pattern: '/café/:id'
		},
		RouteDef{
			name:    'custom_static'
			pattern: '/asset:v1/literal*star'
		},
	])!

	assert r.build_path('home', {})! == '/'
	// Static segments are also percent-encoded and round-trip cleanly.
	cafe_url := r.build_path('cafe', {
		'id': 'é'
	})!
	assert cafe_url == '/caf%C3%A9/%C3%A9'
	assert r.match_url(cafe_url)!.params['id'] == 'é'
	// Non-leading ':' and '*' in static segments remain literal.
	assert r.match_url('/asset:v1/literal*star')!.name == 'custom_static'
	assert r.build_path('custom_static', {})! == '/asset%3Av1/literal%2Astar'
	assert r.match_url(r.build_path('custom_static', {})!)!.name == 'custom_static'
	built := r.build_path('user_post', {
		'user_id': 'u_42'
		'slug':    'hello world/v+2'
	})!
	assert built == '/users/u_42/posts/hello%20world%2Fv%2B2'
	round := r.match_url(built)!
	assert round.name == 'user_post'
	assert round.params['user_id'] == 'u_42'
	assert round.params['slug'] == 'hello world/v+2'

	// Wildcard requires key in params (explicit '' builds '/files'; missing key fails closed).
	if _ := r.build_path('files', {}) {
		assert false, 'expected missing wildcard param to fail closed'
	}
	assert r.build_path('files', {
		'path': ''
	})! == '/files'
	f_url := r.build_path('files', {
		'path': 'docs/v ui/guide.md'
	})!
	assert f_url == '/files/docs/v%20ui/guide.md'
	f_match := r.match_url(f_url)!
	assert f_match.name == 'files' && f_match.params['path'] == 'docs/v ui/guide.md'

	// Reject unknown route, missing/empty/dot/control params, dot/empty wildcard segments, and overflow.
	if _ := r.build_path('nope', {}) {
		assert false
	}
	if _ := r.build_path('user_post', {
		'user_id': '1'
	}) {
		assert false
	}
	for bad_val in ['', '.', '..', 'bad\x00', 'bad\xc2\x85', 'bad\xff'] {
		if _ := r.build_path('user_post', {
			'user_id': bad_val.clone()
			'slug':    'ok'
		}) {
			assert false, 'expected build_path to reject param ${bad_val.bytes()}'
		}
	}
	for bad_wild in ['/leading', 'a//b', 'a/./b', 'a/../b', 'a/\xc2\x80',
		[]string{len: max_segments + 1, init: 's'}.join('/')] {
		if _ := r.build_path('files', {
			'path': bad_wild.clone()
		}) {
			assert false, 'expected build_path to reject wildcard ${bad_wild}'
		}
	}
	if _ := r.build_path('user_post', {
		'user_id': '1'
		'slug':    'x'.repeat(max_path_bytes)
	}) {
		assert false, 'expected build_path max_path_bytes error'
	}
}

fn test_route_validation_atomicity_and_router_value_copy_isolation() {
	mut r := new_router()
	r.add('home', '/')!

	// Duplicate route name rejected; add_all is atomic on error.
	if _ := r.add('home', '/alt') {
		assert false
	}
	if _ := r.add_all([
		RouteDef{
			name:    'ok'
			pattern: '/ok'
		},
		RouteDef{
			name:    'ok'
			pattern: '/dup'
		},
	]) {
		assert false
	}
	assert r.len() == 1

	// Value-copy isolation of Router (both copies diverge independently). -ownership turns the
	// assignment into a move, which leaves no second value to isolate, so it only adds the route.
	$if ownership ? {
		r.add('about', '/about')!
	} $else {
		mut copy := r
		copy.add('settings', '/settings')!
		r.add('about', '/about')!
		assert r.len() == 2 && copy.len() == 2
		if _ := r.match_url('/settings') {
			assert false
		}
		if _ := copy.match_url('/about') {
			assert false
		}
		assert copy.match_url('/settings')!.name == 'settings'
	}
	assert r.match_url('/about')!.name == 'about'

	// Invalid route names and patterns fail closed.
	bad_defs := [
		RouteDef{
			name:    ''
			pattern: '/a'
		},
		RouteDef{
			name:    'bad name'
			pattern: '/a'
		},
		RouteDef{
			name:    'bad\xc2\x85'
			pattern: '/a'
		},
		RouteDef{
			name:    'n1'
			pattern: ''
		},
		RouteDef{
			name:    'n2'
			pattern: 'no-slash'
		},
		RouteDef{
			name:    'n3'
			pattern: '/trailing/'
		},
		RouteDef{
			name:    'n4'
			pattern: '/a//b'
		},
		RouteDef{
			name:    'n5'
			pattern: '/a/../b'
		},
		RouteDef{
			name:    'n6'
			pattern: '/a?q=1'
		},
		RouteDef{
			name:    'n7'
			pattern: '/a#frag'
		},
		RouteDef{
			name:    'n8'
			pattern: '/*wild/after'
		},
		RouteDef{
			name:    'n9'
			pattern: '/:1bad'
		},
		RouteDef{
			name:    'n10'
			pattern: '/:id/:id'
		},
		RouteDef{
			name:    'n12'
			pattern: '/a%20b'
		},
		RouteDef{
			name:    'n13'
			pattern: '/a'.repeat(max_segments + 1)
		},
	]
	for d in bad_defs {
		if _ := r.add(d.name, d.pattern) {
			assert false, 'expected add to reject ${d}'
		}
	}
	// Unicode White_Space (NBSP, Ogham, EM space, line sep, narrow NBSP, MMSP, ideographic) rejected in add & add_all.
	for ws in ['\xc2\xa0', '\xe1\x9a\x80', '\xe2\x80\x83', '\xe2\x80\xa8', '\xe2\x80\xaf', '\xe2\x81\x9f',
		'\xe3\x80\x80'] {
		if _ := r.add('bad${ws}name', '/ws_ok') {
			assert false, 'expected add to reject Unicode whitespace in route name'
		}
		if _ := r.add('ws_pat', '/a${ws}b') {
			assert false, 'expected add to reject Unicode whitespace in pattern'
		}
		if _ := r.add_all([RouteDef{
			name:    'ws_ok_first'
			pattern: '/ws_ok_first'
		}, RouteDef{
			name:    'bad${ws}batch'
			pattern: '/ws_bad'
		}]) {
			assert false, 'expected add_all to reject Unicode whitespace atomically'
		}
	}
	assert r.len() == 2

	// max_routes cap enforced in both add_all and add.
	mut full := new_router()
	mut defs := []RouteDef{cap: max_routes}
	for i in 0 .. max_routes {
		defs << RouteDef{
			name:    'r${i}'
			pattern: '/r${i}'
		}
	}
	full.add_all(defs)!
	assert full.len() == max_routes
	if _ := full.add('extra', '/extra') {
		assert false
	}
	if _ := full.add_all([RouteDef{
		name:    'extra2'
		pattern: '/extra2'
	}]) {
		assert false
	}
	assert full.len() == max_routes
}

fn test_navigator_history_eviction_replace_isolation_and_zero_value() {
	// Zero-value Navigator queries safely and rejects mutations.
	mut zero := Navigator{}
	assert zero.current().name == ''
	assert zero.history_len() == 0 && zero.cursor() == 0
	assert !zero.can_back() && !zero.can_forward()
	if _ := zero.push('/') {
		assert false
	}
	if _ := zero.replace('/') {
		assert false
	}
	if _ := zero.back() {
		assert false
	}
	if _ := zero.forward() {
		assert false
	}

	mut r := new_router()
	r.add_all([
		RouteDef{
			name:    'home'
			pattern: '/'
		},
		RouteDef{
			name:    'page'
			pattern: '/p/:n'
		},
	])!

	if _ := new_navigator(r, '/', 0) {
		assert false
	}
	if _ := new_navigator(r, '/missing', 4) {
		assert false
	}

	mut nav := new_navigator(r, '/', 3)!
	assert nav.current().name == 'home' && nav.history_len() == 1 && !nav.can_back()

	// Push p1, p2, p3 -> max_history=3 evicts '/' leaving [p1, p2, p3].
	nav.push('/p/1?v=a')!
	nav.push('/p/2')!
	nav.push('/p/3')!
	assert nav.history_len() == 3 && nav.cursor() == 2
	assert nav.current().params['n'] == '3'

	// Back/forward navigation and replace in place.
	b1 := nav.back()!
	assert b1.params['n'] == '2' && nav.can_back() && nav.can_forward()
	nav.replace('/p/20?edited=1')!
	assert nav.current().params['n'] == '20' && nav.current().query['edited'] == '1'
	assert nav.can_back() && nav.can_forward()

	// Failed push/replace leaves state unchanged.
	if _ := nav.push('/unmatched') {
		assert false
	}
	if _ := nav.replace('/unmatched') {
		assert false
	}
	assert nav.current().params['n'] == '20' && nav.can_forward()

	// Pushing from middle discards forward entry (p3).
	nav.push('/p/99')!
	assert !nav.can_forward() && nav.history_len() == 3 && nav.current().params['n'] == '99'
	assert nav.back()!.params['n'] == '20'
	assert nav.back()!.params['n'] == '1'
	assert !nav.can_back()
	assert nav.forward()!.params['n'] == '20'

	// Value-copy isolation of Navigator (including forward entries and replace). As with Router,
	// -ownership moves nav on assignment, so only value-semantics builds compare two copies.
	$if !ownership ? {
		mut nav_copy := nav
		nav_copy.push('/p/777')!
		assert nav.current().params['n'] == '20'
		assert nav_copy.current().params['n'] == '777'
		mut nav_copy2 := nav
		nav_copy2.replace('/p/888')!
		assert nav.current().params['n'] == '20'
		assert nav_copy2.current().params['n'] == '888'
	}

	// Check map-copy isolation across current(), forward(), back(), replace(), and push().
	cur := nav.current()
	mut p_copy := cur.params
	mut q_copy := cur.query
	p_copy['n'] = 'mutated'
	q_copy['edited'] = 'mutated'
	assert nav.current().params['n'] == '20'
	assert nav.current().query['edited'] == '1'

	fwd_m := nav.forward()!
	assert fwd_m.params['n'] == '99' // forward entry untouched by nav_copy.push!
	mut fp := fwd_m.params
	fp['n'] = 'tampered'
	assert nav.current().params['n'] == '99'

	back_m := nav.back()!
	mut bp := back_m.params
	bp['n'] = 'tampered'
	assert nav.current().params['n'] == '20'

	rep_m := nav.replace('/p/21?k=v')!
	mut rp := rep_m.params
	rp['n'] = 'tampered'
	assert nav.current().params['n'] == '21'

	push_m := nav.push('/p/22')!
	mut pp := push_m.params
	pp['n'] = 'tampered'
	assert nav.current().params['n'] == '22'

	// max_history == 1 retains only the active entry.
	mut single := new_navigator(r, '/', 1)!
	single.push('/p/5')!
	assert single.history_len() == 1 && !single.can_back() && single.current().params['n'] == '5'
}
