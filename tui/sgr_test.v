module tui

fn test_styles_compare_by_the_state_they_reach() {
	mut a := Style{}
	a.apply('7')
	a.apply('1')
	a.apply('27')
	a.apply('22')
	assert a.is_default()
	mut b := Style{}
	b.apply('1;7')
	mut c := Style{}
	c.apply('7')
	c.apply('1')
	assert b == c
	assert b.label() == '1,7'
}

fn test_colors_are_kept_and_reset_on_their_own() {
	mut s := Style{}
	s.apply('1;37;44')
	assert s.label() == '1 fg37 bg44'
	s.apply('39')
	assert s.label() == '1 bg44'
	s.apply('49')
	assert s.label() == '1'
	s.apply('38;5;208;48;2;1;2;3')
	assert s.label() == '1 fg38;5;208 bg48;2;1;2;3'
	s.apply('38:2::9:9:9')
	assert s.fg == '38;2;9;9;9'
	s.apply('')
	assert s.is_default()
}

fn test_sequence_sets_exact_state_from_any_previous_state() {
	assert Style{}.sequence() == '\x1b[0m'
	mut s := Style{}
	s.apply('7;37;44')
	assert s.sequence() == '\x1b[0;7;37;44m'
	mut back := Style{}
	back.apply('1;4')
	back.apply(s.sequence()[2..s.sequence().len - 1])
	assert back == s
}

fn test_malformed_parameters_are_ignored_without_resetting() {
	mut s := Style{}
	s.apply('1;31')
	s.apply('bogus;4')
	assert s.label() == '1,4 fg31'
	s.apply('0')
	assert s.is_default()
}

fn test_equivalent_colon_and_semicolon_colors_canonicalize_equally() {
	mut padded := Style{}
	padded.apply('031')
	mut plain := Style{}
	plain.apply('31')
	assert padded == plain
	assert padded.sequence() == plain.sequence()

	mut semi := Style{}
	semi.apply('38;2;1;2;3;48;05;208')
	mut colon := Style{}
	colon.apply('38:2::1:2:3;48:5:208')
	assert semi == colon
	assert semi.sequence() == colon.sequence()
	assert semi.label() == 'fg38;2;1;2;3 bg48;5;208'
}

fn test_underline_colon_forms_and_58_underline_color_handling() {
	for form in ['4:1', '4:2', '4:3', '4:4', '4:5', '21'] {
		mut s := Style{}
		s.apply('1')
		s.apply(form)
		assert s.label() == '1,4', 'underline form `${form}` should set underline bit'
		s.apply('4:0')
		assert s.label() == '1', '4:0 should clear underline after `${form}`'
	}
	mut cleared := Style{}
	cleared.apply('1;4:3;24')
	assert cleared.label() == '1'

	// Underline color parameters (58) are consumed without leaking into flags or resetting.
	mut u := Style{}
	u.apply('1;31;58;2;0;0;255;58;5;9;58:2::0:0:255')
	assert u.label() == '1 fg31'
}

fn test_truncated_and_malformed_extended_colors_do_not_corrupt_state() {
	for bad in ['38;5', '38;5;bad', '38;5;300', '48:2::1:x:3', '38;2;1;2', '38;1', '38;3;0;0;0',
		'38;4;0;0;0;0', '48;4;0;0;0;0', '58;3;0;0;0'] {
		mut s := Style{}
		s.apply('31;44')
		s.apply(bad)
		assert s.label() == 'fg31 bg44', 'bad param `${bad}` mutated style to `${s.label()}`'
		seq := s.sequence()
		mut rt := Style{}
		rt.apply(seq[2..seq.len - 1])
		assert rt == s
	}
}
