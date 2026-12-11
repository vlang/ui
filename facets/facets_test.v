module facets

import x.json2

const not_constructed = 'facets: construct the model with new_model'
const not_in_model = 'facets: group is not in the model'
const bad_length = 'length of @ must be 1 to 128'
const bad_char = '@ has white space or a control character'
const bad_utf8 = '@ is not valid UTF-8'

// Op is a call that changes a model.
enum Op {
	add
	remove
	flip
	clear
	clear_all
}

const all_ops = [Op.add, .remove, .flip, .clear, .clear_all]!

// call makes one call and returns its result as text.
fn call(mut m FacetModel, op Op, group string, value string) !string {
	mut text := ''
	match op {
		.add {
			changed := m.select(group, value)!
			text = '${changed}'
		}
		.remove {
			changed := m.deselect(group, value)!
			text = '${changed}'
		}
		.flip {
			selected := m.toggle(group, value)!
			text = '${selected}'
		}
		.clear {
			cleared := m.clear_group(group)!
			text = '${cleared}'
		}
		.clear_all {
			cleared := m.clear_all()!
			text = '${cleared}'
		}
	}
	return text
}

// run returns the result of call, or its error.
fn run(mut m FacetModel, op Op, group string, value string) string {
	return call(mut m, op, group, value) or { err.msg() }
}

fn model_error(groups []GroupSpec) string {
	new_model(groups) or { return err.msg() }
	return ''
}

fn selected_error(m FacetModel, group string) string {
	m.selected(group) or { return err.msg() }
	return ''
}

fn evaluate_error(m FacetModel, items [][]FacetValue) string {
	m.evaluate(items) or { return err.msg() }
	return ''
}

// contents shows everything in a model, for checking that nothing changed.
fn contents(m FacetModel) string {
	return '${m.initialized} ${m.group_index} ${m.groups}'
}

// item reads the pairs of one item from a text such as 'status:open label:bug'.
fn item(text string) []FacetValue {
	mut pairs := []FacetValue{}
	for word in text.fields() {
		parts := word.split(':')
		pairs << FacetValue{ group: parts[0], value: parts[1] }
	}
	return pairs
}

fn items_of(texts []string) [][]FacetValue {
	mut items := [][]FacetValue{}
	for text in texts {
		items << item(text)
	}
	return items
}

// show writes the buckets of a group as 'bug 2*, ui 1', with * after the selected ones.
fn show(result GroupResult) string {
	mut parts := []string{}
	for bucket in result.buckets {
		mark := if bucket.selected { '*' } else { '' }
		parts << '${bucket.value} ${bucket.count}${mark}'
	}
	return parts.join(', ')
}

// tracker has one group of each kind. Nothing is selected.
fn tracker() !FacetModel {
	return new_model([
		GroupSpec{ key: 'status' },
		GroupSpec{ key: 'label', mode: .conjunctive },
		GroupSpec{ key: 'priority', sort: .value_asc },
	])!
}

fn issues() [][]FacetValue {
	return items_of([
		'status:open label:bug label:ui priority:high',
		'status:open label:bug priority:low',
		'status:closed label:bug label:ui priority:high',
		'status:closed label:docs priority:low',
		'status:open label:ui priority:low',
		'status:draft label:ui label:docs label:bug priority:high',
		'status:open',
	])
}

// busy returns tracker with three selected values.
fn busy() !FacetModel {
	mut m := tracker()!
	m.select('label', 'ui')!
	m.select('label', 'bug')!
	m.select('status', 'open')!
	return m
}

fn test_readme_example() {
	labels := GroupSpec{ key: 'label', mode: .conjunctive }
	mut sidebar := new_model([GroupSpec{ key: 'status' }, labels])!
	open := FacetValue{ group: 'status', value: 'open' }
	closed := FacetValue{ group: 'status', value: 'closed' }
	bug := FacetValue{ group: 'label', value: 'bug' }
	ui := FacetValue{ group: 'label', value: 'ui' }
	sidebar.toggle('status', 'open')!
	sidebar.toggle('label', 'bug')!
	result := sidebar.evaluate([[open, bug, ui], [open, bug], [closed, bug]])!
	assert result.matched_indices == [0, 1]
	assert result.groups[0].buckets.map('${it.value} ${it.count}') == ['open 2', 'closed 1']
	assert result.groups[1].buckets.map('${it.value} ${it.count}') == ['bug 2', 'ui 1']
}

fn test_new_model_has_no_selection() {
	m := tracker()!
	assert m.is_initialized() && m.group_count() == 3 && m.active_count() == 0
	for key in ['status', 'label', 'priority'] {
		values := m.selected(key)!
		assert values.len == 0, key
	}
	nothing := m.evaluate([][]FacetValue{})!
	assert nothing.total_items == 0 && nothing.matched_indices.len == 0
	assert nothing.groups.map(it.key) == ['status', 'label', 'priority']
	assert nothing.groups.all(it.buckets.len == 0 && it.selected_count == 0)
	all := m.evaluate(issues())!
	assert all.total_items == 7 && all.matched_indices == [0, 1, 2, 3, 4, 5, 6]
	assert show(all.groups[0]) == 'open 4, closed 2, draft 1'
	assert show(all.groups[1]) == 'bug 4, ui 4, docs 2'
	assert show(all.groups[2]) == 'high 3, low 3'
}

fn test_group_limit() {
	mut specs := []GroupSpec{}
	none_given := model_error(specs)
	assert none_given == 'facets: number of groups must be 1 to 64'
	for i in 0 .. 64 {
		specs << GroupSpec{ key: 'g${i}' }
	}
	mut m := new_model(specs)!
	assert m.group_count() == 64
	m.select('g63', 'a')!
	result := m.evaluate([item('g0:x g63:a'), item('g0:y g63:b')])!
	assert result.matched_indices == [0]
	assert show(result.groups[0]) == 'x 1' && show(result.groups[63]) == 'a 1*, b 1'
	specs << GroupSpec{ key: 'g64' }
	too_many := model_error(specs)
	assert too_many == none_given
}

fn test_groups_have_unique_keys() {
	same := model_error([GroupSpec{ key: 'a' }, GroupSpec{ key: 'b' },
		GroupSpec{ key: 'a', mode: .conjunctive }])
	assert same == 'facets: two groups have the same key'
	different := model_error([GroupSpec{ key: 'a' }, GroupSpec{ key: 'A' }])
	assert different == ''
}

fn test_range_of_limit() {
	for limit in [-1, 1_025, max_int] {
		problem := model_error([GroupSpec{ key: 'a' }, GroupSpec{ key: 'b', limit: limit }])
		assert problem == 'facets: limit must be 0 to 1024', '${limit}'
	}
	for limit in [0, 1, 1_024] {
		problem := model_error([GroupSpec{ key: 'a', limit: limit }])
		assert problem == '', '${limit}'
	}
}

fn test_unnamed_enum_values_are_refused() {
	for number in [2, 42, -1] {
		mode := model_error([GroupSpec{ key: 'a', mode: unsafe { GroupMode(number) } }])
		assert mode == 'facets: unknown mode', '${number}'
		sort := model_error([GroupSpec{ key: 'a', sort: unsafe { BucketSort(number) } }])
		assert sort == 'facets: unknown sort', '${number}'
	}
}

fn check_unusable(m FacetModel) {
	before := contents(m)
	for op in all_ops {
		mut other := m
		problem := run(mut other, op, 'status', 'open')
		assert problem == not_constructed, '${op}'
		assert contents(other) == before, '${op}'
	}
	assert selected_error(m, 'status') == not_constructed
	assert evaluate_error(m, issues()) == not_constructed
	assert evaluate_error(m, [][]FacetValue{}) == not_constructed
	assert !m.is_initialized() && m.group_count() == 0 && m.active_count() == 0
}

fn test_zero_value_is_unusable() {
	check_unusable(FacetModel{})
}

fn test_json_cannot_make_a_model() {
	groups := '"groups":[{"spec":{"key":"status"},"selected":["open"]}]'
	decoded := json2.decode[FacetModel]('{"initialized":true,"group_index":{"status":0},${groups}}')!
	check_unusable(decoded)
	assert contents(decoded) == contents(FacetModel{})
}

// check_refused uses key as a group and as a value in every call that takes one.
fn check_refused(key string, problem string) ! {
	group_problem := 'facets: ' + problem.replace('@', 'group')
	value_problem := 'facets: ' + problem.replace('@', 'value')
	created := model_error([GroupSpec{ key: 'a' }, GroupSpec{ key: key }])
	assert created == group_problem
	mut m := busy()!
	before := contents(m)
	for op in all_ops {
		if op == .clear_all {
			continue
		}
		as_group := run(mut m, op, key, 'open')
		assert as_group == group_problem, '${op}'
		if op == .clear {
			continue
		}
		as_value := run(mut m, op, 'status', key)
		assert as_value == value_problem, '${op}'
		// Both parts are checked before the group is looked up.
		unknown := run(mut m, op, 'nobody', key)
		assert unknown == value_problem, '${op}'
	}
	assert selected_error(m, key) == group_problem
	fine := item('status:open')
	in_group := evaluate_error(m, [fine, [fine[0], FacetValue{ group: key, value: 'open' }]])
	in_value := evaluate_error(m, [fine, [fine[0], FacetValue{ group: 'status', value: key }]])
	assert in_group == group_problem + ', at item 1' && in_value == value_problem + ', at item 1'
	assert contents(m) == before
}

// check_accepted uses key as a group and as a value.
fn check_accepted(key string) ! {
	mut m := new_model([GroupSpec{ key: key }])!
	added := m.select(key, key)!
	values := m.selected(key)!
	assert added && values == [key]
	result := m.evaluate([[FacetValue{ group: key, value: key }]])!
	assert result.matched_indices == [0] && result.groups[0].key == key
	assert result.groups[0].buckets == [FacetBucket{ value: key, count: 1, selected: true }]
	removed := m.deselect(key, key)!
	assert removed && m.active_count() == 0
}

fn test_key_length() {
	check_refused('', bad_length)!
	check_refused('x'.repeat(129), bad_length)!
	check_accepted('x')!
	check_accepted('x'.repeat(128))!
	// The limit counts bytes, and this letter has two.
	check_accepted(rune(0xe9).str().repeat(64))!
	check_refused(rune(0xe9).str().repeat(65), bad_length)!
}

fn test_keys_without_white_space_and_controls() {
	for code in 0 .. 0x21 {
		check_refused([u8(0x61), u8(code), 0x62].bytestr(), bad_char)!
	}
	check_refused([u8(0x7f)].bytestr(), bad_char)!
	for code in 0x80 .. 0xa1 {
		check_refused([u8(0x61), 0xc2, u8(code)].bytestr(), bad_char)!
	}
	for code in 0x2000 .. 0x200b {
		check_refused('a' + rune(code).str(), bad_char)!
	}
	for code in [0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
		check_refused(rune(code).str() + 'a', bad_char)!
	}
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x202e, 0x2030, 0x205e, 0x2060, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		check_accepted(rune(code).str())!
	}
}

fn test_malformed_utf8_in_keys() {
	for raw in [
		[u8(0x80)],
		[u8(0xbf)],
		[u8(0xc0), 0x80],
		[u8(0xc1), 0xbf],
		[u8(0xc2)],
		[u8(0xc2), 0x41],
		[u8(0xe0), 0x80, 0x80],
		[u8(0xe0), 0x9f, 0xbf],
		[u8(0xe1), 0x80],
		[u8(0xe1), 0x80, 0x41],
		[u8(0xed), 0xa0, 0x80],
		[u8(0xed), 0xbf, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0x80],
		[u8(0xf0), 0x8f, 0xbf, 0xbf],
		[u8(0xf0), 0x90, 0x80],
		[u8(0xf1), 0x80, 0x80, 0x41],
		[u8(0xf4), 0x90, 0x80, 0x80],
		[u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xf8), 0x90, 0x80, 0x80],
		[u8(0xff)],
	] {
		check_refused(raw.bytestr(), bad_utf8)!
		check_refused('id' + raw.bytestr(), bad_utf8)!
	}
}

fn test_unknown_groups() {
	mut m := busy()!
	before := contents(m)
	for op in all_ops {
		if op == .clear_all {
			continue
		}
		problem := run(mut m, op, 'nobody', 'open')
		assert problem == not_in_model, '${op}'
	}
	assert selected_error(m, 'nobody') == not_in_model
	typo := evaluate_error(m, items_of(['status:open', '', 'status:open labels:bug']))
	assert typo == not_in_model + ', at item 2'
	assert contents(m) == before
}

fn test_results_of_changes() {
	mut m := tracker()!
	mut got := []string{}
	got << run(mut m, .add, 'label', 'ui')
	got << run(mut m, .add, 'label', 'ui')
	got << run(mut m, .flip, 'label', 'bug')
	got << run(mut m, .flip, 'label', 'docs')
	got << run(mut m, .flip, 'label', 'bug')
	got << run(mut m, .add, 'status', 'ui')
	assert got == ['true', 'false', 'true', 'true', 'false', 'true']
	labels := m.selected('label')!
	states := m.selected('status')!
	assert labels == ['docs', 'ui'] && states == ['ui'] && m.active_count() == 3
	got.clear()
	got << run(mut m, .remove, 'label', 'bug')
	got << run(mut m, .remove, 'label', 'ui')
	got << run(mut m, .remove, 'label', 'ui')
	assert got == ['false', 'true', 'false'] && m.active_count() == 2
	m.select('label', 'a')!
	got.clear()
	got << run(mut m, .clear, 'priority', '')
	got << run(mut m, .clear, 'label', '')
	got << run(mut m, .clear, 'label', '')
	assert got == ['0', '2', '0'] && m.active_count() == 1
	m.select('label', 'b')!
	m.select('priority', 'c')!
	got.clear()
	got << run(mut m, .clear_all, '', '')
	got << run(mut m, .clear_all, '', '')
	assert got == ['3', '0'] && m.active_count() == 0
	fresh := tracker()!
	assert contents(m) == contents(fresh)
}

fn test_selected_is_sorted_by_bytes() {
	mut m := tracker()!
	for value in ['b', '\u00e9', 'ab', 'B', 'a', '~'] {
		m.select('label', value)!
	}
	values := m.selected('label')!
	assert values == ['B', 'a', 'ab', 'b', '~', '\u00e9']
}

fn test_disjunctive_group_keeps_the_counts_of_its_other_values() {
	mut m := tracker()!
	m.select('status', 'open')!
	open := m.evaluate(issues())!
	assert open.matched_indices == [0, 1, 4, 6]
	assert show(open.groups[0]) == 'open 4*, closed 2, draft 1'
	assert show(open.groups[1]) == 'bug 2, ui 2'
	assert show(open.groups[2]) == 'high 1, low 2'
	m.select('status', 'closed')!
	both := m.evaluate(issues())!
	assert both.matched_indices == [0, 1, 2, 3, 4, 6]
	assert show(both.groups[0]) == 'open 4*, closed 2*, draft 1'
	assert show(both.groups[1]) == 'bug 3, ui 3, docs 1'
	assert both.groups.map(it.selected_count) == [2, 0, 0]
}

fn test_conjunctive_group_needs_every_selected_value() {
	mut m := tracker()!
	m.select('label', 'bug')!
	bugs := m.evaluate(issues())!
	assert bugs.matched_indices == [0, 1, 2, 5]
	assert show(bugs.groups[1]) == 'bug 4*, ui 3, docs 1'
	m.select('label', 'ui')!
	both := m.evaluate(issues())!
	assert both.matched_indices == [0, 2, 5]
	assert show(both.groups[1]) == 'bug 3*, ui 3*, docs 1'
	assert show(both.groups[0]) == 'closed 1, draft 1, open 1'
	assert show(both.groups[2]) == 'high 3'
	assert both.groups.map(it.mode) == [GroupMode.disjunctive, .conjunctive, .disjunctive]
}

fn test_groups_restrict_each_other() {
	mut m := busy()!
	m.select('priority', 'low')!
	result := m.evaluate(issues())!
	assert result.matched_indices.len == 0 && result.total_items == 7
	// Each disjunctive group still shows what the other two groups leave.
	assert show(result.groups[0]) == 'open 0*'
	assert show(result.groups[1]) == 'bug 0*, ui 0*'
	assert show(result.groups[2]) == 'high 1, low 0*'
	m.deselect('label', 'bug')!
	wider := m.evaluate(issues())!
	assert wider.matched_indices == [4]
	assert show(wider.groups[0]) == 'open 1*'
	assert show(wider.groups[1]) == 'ui 1*'
	assert show(wider.groups[2]) == 'high 1, low 1*'
}

fn test_items_with_several_values_in_a_disjunctive_group() {
	mut m := new_model([GroupSpec{ key: 'tag' }, GroupSpec{ key: 'kind' }])!
	items := items_of(['tag:a tag:b kind:x', 'tag:b kind:x', 'tag:c tag:a kind:y', 'kind:x'])
	m.select('tag', 'a')!
	m.select('tag', 'b')!
	result := m.evaluate(items)!
	assert result.matched_indices == [0, 1, 2]
	assert show(result.groups[0]) == 'a 2*, b 2*, c 1'
	assert show(result.groups[1]) == 'x 2, y 1'
}

fn test_repeated_pairs_count_once() {
	items := items_of(['status:open label:bug status:open label:bug label:bug',
		'label:ui label:bug label:ui'])
	mut m := tracker()!
	plain := m.evaluate(items)!
	assert show(plain.groups[0]) == 'open 1' && show(plain.groups[1]) == 'bug 2, ui 1'
	// Two times bug is not bug and ui.
	m.select('label', 'bug')!
	m.select('label', 'ui')!
	both := m.evaluate(items)!
	assert both.matched_indices == [1] && show(both.groups[1]) == 'bug 1*, ui 1*'
}

fn test_equal_values_in_different_groups_are_separate() {
	mut m := new_model([GroupSpec{ key: 'from' }, GroupSpec{ key: 'to' }])!
	m.select('from', 'ann')!
	result := m.evaluate(items_of(['from:ann to:bob', 'from:bob to:ann']))!
	assert result.matched_indices == [0]
	assert show(result.groups[0]) == 'ann 1*, bob 1' && show(result.groups[1]) == 'bob 1'
}

fn test_buckets_without_items() {
	for include_zero in [false, true] {
		mut m := new_model([GroupSpec{ key: 'tag', include_zero: include_zero },
			GroupSpec{ key: 'kind' }])!
		m.select('kind', 'x')!
		m.select('tag', 'gone')!
		result := m.evaluate(items_of(['tag:a kind:x', 'tag:b kind:y']))!
		assert result.matched_indices.len == 0
		want := if include_zero { 'a 1, b 0, gone 0*' } else { 'a 1, gone 0*' }
		assert show(result.groups[0]) == want
		assert show(result.groups[1]) == 'x 0*'
		m.deselect('tag', 'gone')!
		after := m.evaluate(items_of(['tag:a kind:x', 'tag:b kind:y']))!
		unselected := if include_zero { 'a 1, b 0' } else { 'a 1' }
		assert show(after.groups[0]) == unselected
	}
}

fn test_order_of_buckets() {
	items := items_of(['t:b t:ab t:~', 't:b t:a t:\u00e9', 't:B t:ab', 't:b'])
	by_count := new_model([GroupSpec{ key: 't' }])!
	counts := by_count.evaluate(items)!
	assert show(counts.groups[0]) == 'b 3, ab 2, B 1, a 1, ~ 1, \u00e9 1'
	by_value := new_model([GroupSpec{ key: 't', sort: .value_asc }])!
	values := by_value.evaluate(items)!
	assert show(values.groups[0]) == 'B 1, a 1, ab 2, b 3, ~ 1, \u00e9 1'
}

fn test_limit_applies_after_sorting() {
	items := items_of(['t:d t:c', 't:d t:b', 't:d t:c', 't:a'])
	wants := ['d 3, c 2, a 1, b 1, z 0*', 'd 3', 'd 3, c 2', 'd 3, c 2, a 1', 'd 3, c 2, a 1, b 1',
		'd 3, c 2, a 1, b 1, z 0*', 'd 3, c 2, a 1, b 1, z 0*']
	for limit, want in wants {
		mut m := new_model([GroupSpec{ key: 't', limit: limit }])!
		m.select('t', 'z')!
		result := m.evaluate(items)!
		values := m.selected('t')!
		assert show(result.groups[0]) == want, '${limit}'
		// A selected value that is cut off still counts.
		assert result.groups[0].selected_count == 1 && values == ['z'], '${limit}'
	}
	by_value := new_model([GroupSpec{ key: 't', sort: .value_asc, limit: 2 }])!
	first := by_value.evaluate(items)!
	assert show(first.groups[0]) == 'a 1, b 1' && first.matched_indices == [0, 1, 2, 3]
}

fn test_selection_limit() {
	mut m := tracker()!
	for i in 0 .. 64 {
		added := m.select('label', 'v${i}')!
		assert added
	}
	before := contents(m)
	full := 'facets: the group already has 64 selected values'
	for op in [Op.add, .flip] {
		problem := run(mut m, op, 'label', 'more')
		assert problem == full && contents(m) == before, '${op}'
	}
	again := run(mut m, .add, 'label', 'v0')
	assert again == 'false' && contents(m) == before
	// The limit is per group, and a removed value makes room.
	other := run(mut m, .add, 'status', 'more')
	removed := run(mut m, .flip, 'label', 'v63')
	added := run(mut m, .flip, 'label', 'more')
	assert other == 'true' && removed == 'false' && added == 'true' && m.active_count() == 65
}

fn test_value_limit() {
	mut items := [][]FacetValue{}
	for i in 0 .. 1_024 {
		items << [FacetValue{ group: 'label', value: 'v${i}' },
			FacetValue{ group: 'status', value: 's${i}' }]
	}
	mut m := tracker()!
	full := m.evaluate(items)!
	assert full.groups.map(it.buckets.len) == [1_024, 1_024, 0]
	too_many := 'facets: a group has more than 1024 values, at item 1024'
	mut more := items.clone()
	more << item('status:s7 label:v7')
	known := m.evaluate(more)!
	assert known.groups[1].buckets.len == 1_024 && known.groups[1].buckets[0].value == 'v7'
	more[1_024] = item('label:new')
	assert evaluate_error(m, more) == too_many
	// A selected value takes one of the places, whether an item has it or not.
	m.select('label', 'v9')!
	same := m.evaluate(items)!
	assert same.matched_indices == [9]
	m.select('label', 'new')!
	before := contents(m)
	assert evaluate_error(m, items) == 'facets: a group has more than 1024 values, at item 1023'
	assert contents(m) == before
}

fn test_item_limit() {
	mut items := [][]FacetValue{len: 65_536, init: []FacetValue{}}
	items[0] = item('status:open')
	items[65_535] = item('status:open')
	mut m := tracker()!
	m.select('status', 'open')!
	result := m.evaluate(items)!
	assert result.total_items == 65_536 && result.matched_indices == [0, 65_535]
	assert show(result.groups[0]) == 'open 2*'
	items << item('status:open')
	assert evaluate_error(m, items) == 'facets: number of items must be 0 to 65536'
}

fn test_evaluate_changes_nothing() {
	m := busy()!
	items := issues()
	before := contents(m)
	first := m.evaluate(items)!
	second := m.evaluate(items)!
	assert first == second && contents(m) == before && items == issues()
}

fn test_copies_are_independent() {
	base := busy()!
	before := contents(base)
	for op in all_ops {
		for value in ['ui', 'new'] {
			mut copied := base
			changed := run(mut copied, op, 'label', value)
			assert contents(base) == before, '${op} ${value}'
			idle := (op == .add && value == 'ui') || (op == .remove && value == 'new')
			assert (contents(copied) == before) == idle, '${op} ${value} ${changed}'
		}
	}
}

// Arrays that share storage only show it while there is room for another value, so this starts
// with different numbers of values.
fn test_copies_grow_apart() {
	mut base := tracker()!
	mut values := []string{}
	for size in 0 .. 6 {
		mut left := base
		mut right := base
		left.select('label', 'x-left')!
		right.select('label', 'x-right')!
		of_base := base.selected('label')!
		of_left := left.selected('label')!
		of_right := right.selected('label')!
		assert of_base == values, '${size}'
		assert of_left.len == size + 1 && of_left[size] == 'x-left', '${size}'
		assert of_right.len == size + 1 && of_right[size] == 'x-right', '${size}'
		base.select('label', 'v${size}')!
		values << 'v${size}'
	}
}

fn test_returned_arrays_are_copies() {
	mut m := tracker()!
	m.select('label', 'a')!
	m.select('label', 'b')!
	before := contents(m)
	mut values := m.selected('label')!
	values[0] = 'changed'
	values << 'more'
	again := m.selected('label')!
	assert again == ['a', 'b'] && contents(m) == before
	mut specs := [GroupSpec{ key: 'a' }]
	own := new_model(specs)!
	specs[0] = GroupSpec{ key: 'b' }
	assert selected_error(own, 'a') == '' && selected_error(own, 'b') == not_in_model
}

// Dice returns the same numbers in every run.
struct Dice {
mut:
	state u64
}

fn (mut d Dice) below(n int) int {
	d.state = d.state * 6364136223846793005 + 1442695040888963407
	return int((d.state >> 33) % u64(n))
}

// In the order of their bytes, so that the second implementation does not need to sort.
const names = ['B', 'a', 'ab', 'b', 'z']!

const modes = [GroupMode.disjunctive, .conjunctive]!
const sorts = [BucketSort.count_desc, .value_asc]!

// Selections last longer when the calls that clear them are rare.
const random_ops = [Op.add, .add, .flip, .flip, .remove, .clear, .clear_all]!

fn has(pairs []FacetValue, group string, value string) bool {
	for pair in pairs {
		if pair.group == group && pair.value == value {
			return true
		}
	}
	return false
}

fn passes(pairs []FacetValue, spec GroupSpec, chosen []string) bool {
	mut found := 0
	for value in chosen {
		if has(pairs, spec.key, value) {
			found++
		}
	}
	if spec.mode == .conjunctive {
		return found == chosen.len
	}
	return found > 0 || chosen.len == 0
}

// expected_count goes through all items again for one value of group g.
fn expected_count(items [][]FacetValue, specs []GroupSpec, chosen [][]string, g int, value string) int {
	mut count := 0
	for pairs in items {
		mut counts := has(pairs, specs[g].key, value)
		for h, spec in specs {
			if h != g || spec.mode == .conjunctive {
				counts = counts && passes(pairs, spec, chosen[h])
			}
		}
		if counts {
			count++
		}
	}
	return count
}

fn expected_buckets(items [][]FacetValue, specs []GroupSpec, chosen [][]string, g int) []FacetBucket {
	mut kept := []FacetBucket{}
	for value in names {
		mut known := value in chosen[g]
		for pairs in items {
			known = known || has(pairs, specs[g].key, value)
		}
		count := expected_count(items, specs, chosen, g, value)
		if known && (count > 0 || specs[g].include_zero || value in chosen[g]) {
			kept << FacetBucket{ value: value, count: count, selected: value in chosen[g] }
		}
	}
	mut ordered := []FacetBucket{}
	if specs[g].sort == .value_asc {
		ordered = kept.clone()
	} else {
		for left in 0 .. items.len + 1 {
			for bucket in kept {
				if bucket.count == items.len - left {
					ordered << bucket
				}
			}
		}
	}
	mut page := []FacetBucket{}
	for i, bucket in ordered {
		if specs[g].limit == 0 || i < specs[g].limit {
			page << bucket
		}
	}
	return page
}

// The second implementation keeps the selection in plain arrays and counts every value on its own,
// where the module counts all of them in one pass.
fn test_random_models_match_a_second_implementation() {
	mut dice := Dice{ state: 20261207 }
	mut partial, mut empty, mut alternatives, mut limited := 0, 0, 0, 0
	for round in 0 .. 1_500 {
		mut specs := []GroupSpec{}
		mut chosen := [][]string{}
		group_total := 1 + dice.below(4)
		for g in 0 .. group_total {
			specs << GroupSpec{
				key:          'g${g}'
				mode:         modes[dice.below(2)]
				sort:         sorts[dice.below(2)]
				include_zero: dice.below(2) == 0
				limit:        if dice.below(3) == 0 { 1 + dice.below(4) } else { 0 }
			}
			chosen << []string{}
		}
		mut m := new_model(specs)!
		for _ in 0 .. 3 {
			for _ in 0 .. 2 {
				op := random_ops[dice.below(7)]
				g := dice.below(specs.len)
				value := names[dice.below(5)]
				was := value in chosen[g]
				now := !was
				mut want := ''
				match op {
					.add { want = '${now}' }
					.remove { want = '${was}' }
					.flip { want = '${now}' }
					.clear { want = '${chosen[g].len}' }
					.clear_all {
						mut total := 0
						for values in chosen {
							total += values.len
						}
						want = '${total}'
					}
				}
				if op in [.add, .flip] && now {
					chosen[g] << value
				} else if op in [.remove, .flip] {
					chosen[g] = chosen[g].filter(it != value)
				} else if op == .clear {
					chosen[g] = []string{}
				} else if op == .clear_all {
					for h in 0 .. chosen.len {
						chosen[h] = []string{}
					}
				}
				got := run(mut m, op, specs[g].key, value)
				assert got == want, '${round} ${op}'
			}
			mut items := [][]FacetValue{}
			item_total := dice.below(13)
			for _ in 0 .. item_total {
				mut pairs := []FacetValue{}
				pair_total := dice.below(9)
				for _ in 0 .. pair_total {
					pairs << FacetValue{ group: specs[dice.below(specs.len)].key, value: names[dice.below(5)] }
				}
				items << pairs
			}
			mut matched := []int{}
			for i, pairs in items {
				mut all := true
				for g, spec in specs {
					all = all && passes(pairs, spec, chosen[g])
				}
				if all {
					matched << i
				}
			}
			result := m.evaluate(items)!
			assert result.total_items == items.len && result.groups.len == specs.len, '${round}'
			assert result.matched_indices == matched, '${round}'
			mut active := 0
			for g, spec in specs {
				group := result.groups[g]
				buckets := expected_buckets(items, specs, chosen, g)
				assert group.key == spec.key && group.mode == spec.mode, '${round} ${g}'
				assert group.selected_count == chosen[g].len, '${round} ${g}'
				assert group.buckets == buckets, '${round} ${g}'
				values := m.selected(spec.key)!
				mut sorted := []string{}
				for name in names {
					if name in chosen[g] {
						sorted << name
					}
				}
				assert values == sorted, '${round} ${g}'
				active += chosen[g].len
				if spec.mode == .disjunctive && chosen[g].len > 0
					&& buckets.any(!it.selected && it.count > 0) {
					alternatives++
				}
				if spec.limit > 0 && buckets.len == spec.limit {
					limited++
				}
			}
			assert m.active_count() == active, '${round}'
			if matched.len == 0 && items.len > 0 {
				empty++
			} else if matched.len < items.len {
				partial++
			}
		}
	}
	// The random cases reach the interesting results often enough.
	assert partial > 1_000 && empty > 500 && alternatives > 1_000 && limited > 500
}
