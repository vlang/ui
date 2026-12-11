module headless

import math
import ui

@[heap]
struct Counter {
mut:
	count  int
	builds int
	log    []string
}

fn r(x f64, y f64, w f64, h f64) ui.Rect {
	return ui.rect(x, y, w, h)
}

fn btn(id string, frame ui.Rect) ui.Element {
	return ui.button(id, id, frame, ui.BoxStyle{}, ui.TextStyle{})
}

fn clear_box() ui.BoxStyle {
	return ui.BoxStyle{
		transparent: true
	}
}

// window gives the root a size, as an app's top-level view has.
fn window(kids []ui.Element) ui.Element {
	return ui.view('window', r(0, 0, 400, 300), ui.BoxStyle{}, kids)
}

fn static_app(root ui.Element) Driver {
	return mount(fn [root] () ui.Element {
		return root
	}, unsafe { nil })
}

fn (d &Driver) expect(id string) ElementView {
	return d.find(id) or { panic('no element `${id}`') }
}

fn (mut d Driver) click_refusal(id string) string {
	d.click(id) or { return err.msg() }
	return ''
}

fn (mut d Driver) click_at_refusal(x f64, y f64) string {
	d.click_at(x, y) or { return err.msg() }
	return ''
}

fn (mut d Driver) focus_refusal(id string) string {
	d.focus(id) or { return err.msg() }
	return ''
}

fn (mut d Driver) activate_refusal() string {
	d.activate_focused() or { return err.msg() }
	return ''
}

fn test_mount_builds_at_once_and_rebuilds_after_each_event() {
	mut c := &Counter{}
	mut d := mount(fn [mut c] () ui.Element {
		c.builds++
		return window([
			ui.label('count', '${c.count}', r(10, 10, 100, 20), ui.TextStyle{}),
			ui.with_action(btn('plus', r(10, 40, 80, 30)), 'increment'),
		])
	}, fn [mut c] (event string) {
		c.log << event
		if event == 'increment' {
			c.count++
		}
	})
	assert c.builds == 1
	assert d.root().id == 'window'
	assert d.expect('count').text == '0'
	ev1 := d.click('plus')!
	assert ev1 == 'increment'
	ev2 := d.click('plus')!
	assert ev2 == 'increment'
	assert c.builds == 3
	assert d.expect('count').text == '2'
	assert d.events() == ['increment', 'increment']
	assert c.log == d.events()
	d.clear_events()
	assert d.events().len == 0
	assert c.log.len == 2
}

fn test_bounds_are_half_open_and_reject_degenerate_frames() {
	b := Bounds{10, 10, 20, 20}
	assert b.contains(10, 10) && b.contains(29.999, 29.999)
	assert !b.contains(30, 15) && !b.contains(15, 30) && !b.contains(9.999, 15)
	assert !b.contains(math.nan(), 15) && !b.contains(math.inf(1), 15)
	assert !Bounds{0, 0, 0, 10}.contains(0, 0)
	assert !Bounds{0, 0, -5, 10}.contains(-1, 1)
	assert !Bounds{0, 0, math.inf(1), 10}.contains(5, 5)
	assert !Bounds{math.nan(), 0, 10, 10}.contains(5, 5)
}

fn test_nested_frames_add_their_offsets() {
	mut d := static_app(window([
		ui.view('panel', r(20, 30, 200, 100), clear_box(), [
			ui.view('row', r(5, 10, 150, 40), clear_box(), [
				btn('ok', r(7, 3, 50, 20)),
			]),
		]),
	]))
	assert d.expect('ok').bounds == Bounds{32, 43, 50, 20}
	assert d.expect('row').bounds == Bounds{25, 40, 150, 40}
	hit := d.hit_test(33, 44) or { panic('no hit') }
	assert hit.id == 'ok' && hit.kind == .button
	// The right edge belongs to what lies beyond it: the opaque window.
	assert d.hit_test(82, 44)?.id == 'window'
	ev := d.click_at(81.5, 62.5)!
	assert ev == 'ok'
	assert d.focused_id() == 'ok' && d.expect('ok').focused
}

fn test_click_at_respects_occlusion_composed_bounds_and_pointer_surfaces() {
	mut d := static_app(window([
		btn('under', r(10, 10, 100, 40)),
		ui.view('veil', r(0, 0, 60, 300), ui.BoxStyle{ bg: 0x000000 }, []),
		ui.view('ghost', r(70, 0, 40, 300), ui.BoxStyle{ opacity: 0 }, []),
		ui.view('layout', r(0, 0, 400, 300), clear_box(), [
			ui.label('note', 'hi', r(300, 250, 50, 20), ui.TextStyle{}),
		]),
		ui.button_view('card', r(200, 10, 100, 50), ui.BoxStyle{}, [
			ui.label('caption', 'Open', r(10, 10, 80, 20), ui.TextStyle{}),
			ui.label('badge', 'New', r(90, 0, 60, 20), ui.TextStyle{}),
		]),
		ui.Element{
			...btn('off', r(200, 100, 80, 30))
			enabled: false
		},
		ui.Element{
			...ui.view('drag_layer', r(200, 150, 80, 30), clear_box(), [])
			draggable: true
		},
		ui.Element{
			kind:      .opengl
			id:        'canvas'
			frame:     r(200, 190, 80, 30)
			clickable: true
		},
	]))
	assert d.hit_test(30, 20)?.id == 'veil'
	veil_msg := d.click_at_refusal(30, 20)
	assert veil_msg.contains('`veil`')
	ev_u1 := d.click_at(80, 20)!
	assert ev_u1 == 'under'
	ev_u2 := d.click_at(95, 20)!
	assert ev_u2 == 'under'
	assert d.hit_test(310, 255)?.id == 'note'
	note_msg := d.click_at_refusal(310, 255)
	assert note_msg.contains('not interactive')
	// A press on the caption inside card reaches card; an overflowing badge outside card does not.
	assert d.hit_test(215, 25)?.id == 'card'
	ev_card := d.click_at(215, 25)!
	assert ev_card == 'card'
	assert d.hit_test(320, 15)?.id == 'badge'
	badge_msg := d.click_at_refusal(320, 15)
	assert badge_msg.contains('not interactive')
	off_msg := d.click_at_refusal(210, 110)
	assert off_msg.contains('disabled')
	// Clickable and draggable surfaces emit pointer:down and pointer:up in root coordinates.
	ev_drag := d.click_at(210, 160)!
	assert ev_drag == 'pointer:up:drag_layer:210.0:160.0'
	ev_gl := d.click_at(220, 200)!
	assert ev_gl == 'pointer:up:canvas:220.0:200.0'
	assert d.events() == [
		'under',
		'under',
		'card',
		'pointer:down:drag_layer:210.0:160.0',
		'pointer:up:drag_layer:210.0:160.0',
		'pointer:down:canvas:220.0:200.0',
		'pointer:up:canvas:220.0:200.0',
	]
}

fn test_scroll_clips_hits_including_zero_area_scroll() {
	mut d := static_app(window([
		ui.scroll('list', r(0, 0, 200, 100), 0xffffff, [
			btn('first', r(0, 10, 100, 30)),
			btn('below', r(0, 150, 100, 30)),
		]),
		ui.scroll('collapsed', r(0, 200, 0, 40), 0xffffff, [
			btn('trapped', r(0, 0, 60, 20)),
		]),
		ui.view('tiny', r(250, 0, 10, 10), clear_box(), [
			btn('spill', r(50, 50, 40, 20)),
		]),
	]))
	assert d.hit_test(10, 20)?.id == 'first'
	assert d.hit_test(10, 160)?.id == 'window'
	gap_msg := d.click_at_refusal(10, 160)
	assert gap_msg.contains('not interactive')
	// A zero-width scroll clips every child inside it.
	assert d.hit_test(10, 210)?.id == 'window'
	clipped_msg := d.click_at_refusal(10, 210)
	assert clipped_msg.contains('not interactive')
	ev_spill := d.click_at(305, 55)!
	assert ev_spill == 'spill'
	ev_below := d.click('below')!
	assert ev_below == 'below'
}

fn test_keyboard_ring_focus_rebuilds_and_backend_faithful_events() {
	mut c := &Counter{}
	mut d := mount(fn [mut c] () ui.Element {
		c.builds++
		return window([
			ui.Element{
				...ui.text_field('name', 'Name', '', r(10, 10, 200, 30), ui.BoxStyle{},
					ui.TextStyle{}, 0)
				submit_id: 'save'
			},
			ui.label('hint', 'Hint', r(10, 45, 200, 20), ui.TextStyle{}),
			ui.with_action(btn('cancel', r(10, 70, 80, 30)), 'dismiss'),
			ui.Element{
				...btn('off', r(100, 70, 80, 30))
				enabled: false
			},
			ui.Element{
				...ui.view('drawer', r(0, 200, 100, 50), clear_box(), [
					btn('inner', r(0, 0, 50, 20)),
				])
				hidden: true
			},
			ui.text_field('email', 'Email', 'a@b', r(10, 110, 200, 30), ui.BoxStyle{},
				ui.TextStyle{}, 0),
			ui.clickable_view('surface', r(220, 10, 100, 100), ui.BoxStyle{}, []),
		])
	}, fn [mut c] (event string) {
		c.log << event
	})
	assert c.builds == 1
	assert d.focused_id() == ''
	idle_msg := d.activate_refusal()
	assert idle_msg.contains('nothing has keyboard focus')
	t1 := d.tab()
	assert t1 == 'name'
	t2 := d.tab()
	assert t2 == 'cancel'
	t3 := d.tab()
	assert t3 == 'email'
	t4 := d.tab()
	assert t4 == 'name'
	t5 := d.shift_tab()
	assert t5 == 'email'
	t6 := d.shift_tab()
	assert t6 == 'cancel'
	assert c.builds == 7
	assert d.expect('cancel').focused && !d.expect('name').focused
	d.focus('name')!
	assert c.builds == 8
	ev_save := d.activate_focused()!
	assert ev_save == 'save'
	// Clicking or pressing Return on a text field without submit_id focuses without emitting an edit event.
	ev_email_click := d.click('email')!
	assert ev_email_click == ''
	assert d.focused_id() == 'email'
	ev_email_ret := d.activate_focused()!
	assert ev_email_ret == ''
	d.focus('cancel')!
	ev_dismiss := d.activate_focused()!
	assert ev_dismiss == 'dismiss'
	assert d.focused_id() == 'cancel'
	hint_msg := d.focus_refusal('hint')
	assert hint_msg.contains('cannot take keyboard focus')
	off_msg := d.focus_refusal('off')
	assert off_msg.contains('disabled')
	inner_msg := d.focus_refusal('inner')
	assert inner_msg.contains('hidden')
	missing_msg := d.focus_refusal('missing')
	assert missing_msg.contains('no element')
	// A raw pointer surface emits pointer:down and pointer:up and leaves keyboard focus alone.
	ev_surf := d.click('surface')!
	assert ev_surf == 'pointer:up:surface:270.0:60.0'
	assert d.focused_id() == 'cancel'
	assert c.log == [
		'save',
		'dismiss',
		'pointer:down:surface:270.0:60.0',
		'pointer:up:surface:270.0:60.0',
	]
	assert c.log == d.events()
	mut fresh := static_app(window([btn('a', r(0, 0, 10, 10)), btn('b', r(20, 0, 10, 10))]))
	fresh_back := fresh.shift_tab()
	assert fresh_back == 'b'
	// A clickable view with button_behavior emits its pointer pair, then its action, and takes focus.
	mut tile := static_app(window([
		ui.Element{
			...ui.view('tile', r(0, 0, 100, 40), ui.BoxStyle{}, [])
			clickable:       true
			button_behavior: true
		},
	]))
	ev_tile := tile.click('tile')!
	assert ev_tile == 'tile'
	assert tile.events() == ['pointer:down:tile:50.0:20.0', 'pointer:up:tile:50.0:20.0', 'tile']
	assert tile.focused_id() == 'tile'
	// Return on a focused text area or dropdown emits nothing.
	mut quiet := static_app(window([
		ui.Element{
			kind:  .text_area
			id:    'notes'
			text:  'Draft'
			frame: r(0, 0, 200, 80)
		},
		ui.Element{
			kind:  .dropdown
			id:    'size'
			text:  'M'
			frame: r(0, 90, 100, 30)
		},
	]))
	for id in ['notes', 'size'] {
		quiet.focus(id)!
		ev_quiet := quiet.activate_focused()!
		assert ev_quiet == ''
	}
	assert quiet.events().len == 0
}

fn test_hidden_duplicate_never_masks_visible_and_tab_steps_duplicate_ids() {
	mut wizard := static_app(window([
		ui.Element{
			...ui.view('page1', r(0, 0, 400, 300), clear_box(), [
				ui.with_action(btn('next', r(10, 10, 80, 30)), 'page1_next'),
			])
			hidden: true
		},
		ui.view('page2', r(0, 0, 400, 300), clear_box(), [
			ui.with_action(btn('next', r(10, 10, 80, 30)), 'page2_next'),
		]),
	]))
	assert wizard.audit() == []AuditIssue{}
	assert !wizard.expect('next').hidden
	ev_w1 := wizard.click('next')!
	assert ev_w1 == 'page2_next'
	wt1 := wizard.tab()
	assert wt1 == 'next'
	ev_w2 := wizard.activate_focused()!
	assert ev_w2 == 'page2_next'

	// Duplicate visible IDs still advance through every focusable control by tree position.
	mut dup := static_app(window([
		ui.with_action(btn('same', r(0, 0, 40, 20)), 'first'),
		ui.with_action(btn('same', r(50, 0, 40, 20)), 'second'),
		btn('last', r(100, 0, 40, 20)),
	]))
	dt1 := dup.tab()
	assert dt1 == 'same'
	de1 := dup.activate_focused()!
	assert de1 == 'first'
	dt2 := dup.tab()
	assert dt2 == 'same'
	de2 := dup.activate_focused()!
	assert de2 == 'second'
	dt3 := dup.tab()
	assert dt3 == 'last'
	de3 := dup.activate_focused()!
	assert de3 == 'last'

	// Keyed duplicate-ID controls keep focus identity even when a rebuild inserts a sibling ahead of them.
	mut dyn := &Counter{}
	mut keyed := mount(fn [mut dyn] () ui.Element {
		dyn.builds++
		mut kids := []ui.Element{}
		if dyn.builds >= 3 {
			kids << btn('inserted', r(0, 40, 40, 20))
		}
		kids << ui.Element{
			...ui.with_action(btn('same', r(0, 0, 40, 20)), 'first')
			key: 'first'
		}
		kids << ui.Element{
			...ui.with_action(btn('same', r(50, 0, 40, 20)), 'second')
			key: 'second'
		}
		return window(kids)
	}, unsafe { nil })
	kt1 := keyed.tab()
	assert kt1 == 'same'
	kt2 := keyed.tab()
	assert kt2 == 'same'
	ke2 := keyed.activate_focused()!
	assert ke2 == 'second'

	// Empty focus rings still rebuild on tab and shift_tab.
	mut empty_c := &Counter{}
	mut empty_d := mount(fn [mut empty_c] () ui.Element {
		empty_c.builds++
		return window([])
	}, unsafe { nil })
	et1 := empty_d.tab()
	et2 := empty_d.shift_tab()
	assert et1 == '' && et2 == '' && empty_c.builds == 3
}

fn test_focus_is_dropped_when_its_element_goes_away() {
	mut c := &Counter{}
	mut d := mount(fn [c] () ui.Element {
		mut kids := []ui.Element{}
		if c.count == 0 {
			kids << ui.Element{
				...ui.text_field('field', 'Field', '', r(10, 10, 200, 30), ui.BoxStyle{},
					ui.TextStyle{}, 0)
				submit_id: 'submit'
			}
		}
		kids << ui.Element{
			...btn('toggle', r(10, 50, 80, 30))
			enabled: c.count < 2
		}
		return window(kids)
	}, fn [mut c] (event string) {
		c.count++
	})
	d.focus('field')!
	ev_sub := d.activate_focused()!
	assert ev_sub == 'submit'
	assert d.find('field') == none
	assert d.focused_id() == ''
	d.focus('toggle')!
	c.count = 2
	d.refresh()
	assert d.focused_id() == ''
	t_gone := d.tab()
	assert t_gone == ''
	// A press on a text field without an id drops focus instead of leaving Return on a button.
	mut anon := static_app(window([
		ui.with_action(btn('old', r(0, 0, 20, 20)), 'delete'),
		ui.Element{
			kind:  .text_field
			frame: r(30, 0, 20, 20)
		},
	]))
	anon.focus('old')!
	ev_anon := anon.click_at(31, 1)!
	assert ev_anon == '' && anon.focused_id() == ''
	anon_msg := anon.activate_refusal()
	assert anon_msg.contains('nothing has keyboard focus') && anon.events().len == 0
	// A raw pointer surface never takes focus, so a press on one without an id leaves it be.
	mut pad := static_app(window([
		btn('old', r(0, 0, 20, 20)),
		ui.Element{
			kind:      .view
			clickable: true
			action_id: 'pad'
			frame:     r(30, 0, 20, 20)
		},
	]))
	pad.focus('old')!
	ev_pad := pad.click_at(31, 1)!
	ev_old := pad.activate_focused()!
	assert ev_pad == 'pointer:up:pad:31.0:1.0' && ev_old == 'old'
}

fn test_hidden_and_disabled_ancestors_refuse_interaction() {
	mut d := static_app(window([
		ui.Element{
			...ui.view('hidden_box', r(0, 0, 100, 100), ui.BoxStyle{}, [
				btn('ghost', r(0, 0, 50, 20)),
			])
			hidden: true
		},
		ui.Element{
			...ui.view('locked', r(100, 0, 100, 100), clear_box(), [
				btn('frozen', r(0, 0, 50, 20)),
			])
			enabled: false
		},
		ui.label('caption', 'Caption', r(0, 200, 100, 20), ui.TextStyle{}),
		btn('flat', r(0, 250, 0, 20)),
		ui.clickable_view('nan_pad', r(math.nan(), 0, 10, 10), ui.BoxStyle{}, []),
		ui.clickable_view('inf_pad', r(0, math.inf(1), 10, 10), ui.BoxStyle{}, []),
	]))
	ghost := d.expect('ghost')
	assert ghost.hidden && ghost.enabled
	frozen := d.expect('frozen')
	assert !frozen.hidden && !frozen.enabled && frozen.bounds == Bounds{100, 0, 50, 20}
	ghost_msg := d.click_refusal('ghost')
	assert ghost_msg.contains('hidden')
	frozen_msg := d.click_refusal('frozen')
	assert frozen_msg.contains('disabled')
	caption_msg := d.click_refusal('caption')
	assert caption_msg.contains('not interactive')
	assert !interactive(ui.Element{ kind: .label, clickable: true })
	assert interactive(ui.Element{ kind: .image, clickable: true })
	assert interactive(ui.Element{ kind: .view, draggable: true })
	assert interactive(ui.Element{ kind: .opengl, clickable: true })
	assert !interactive(ui.Element{ kind: .image, button_behavior: true })
	flat_msg := d.click_refusal('flat')
	assert flat_msg.contains('no area')
	// A non-finite origin would put NaN or infinity into the pointer events.
	for id in ['nan_pad', 'inf_pad'] {
		far_msg := d.click_refusal(id)
		assert far_msg.contains('not at a finite position')
	}
	missing_msg := d.click_refusal('missing')
	assert missing_msg.contains('no element')
	off_msg := d.click_at_refusal(105, 5)
	assert off_msg.contains('disabled')
	assert d.hit_test(5, 5)?.id == 'window'
	assert d.events().len == 0
}

fn test_secure_fields_never_expose_their_text() {
	mut d := static_app(window([
		ui.with_secure_entry(ui.text_field('pw', '', 'hunter2', r(10, 10, 200, 30),
			ui.BoxStyle{}, ui.TextStyle{}, 0)),
		ui.with_secure_entry(ui.text_field('pin', 'PIN', '1234', r(10, 50, 200, 30),
			ui.BoxStyle{}, ui.TextStyle{}, 0)),
		ui.text_field('user', 'User', 'ada', r(10, 90, 200, 30), ui.BoxStyle{}, ui.TextStyle{},
			0),
	]))
	pw := d.expect('pw')
	assert pw.secure && pw.text == '' && pw.label == ''
	assert !'${pw}'.contains('hunter2')
	assert d.hit_test(15, 15)?.text == ''
	pin := d.expect('pin')
	assert pin.text == '' && pin.label == 'PIN'
	assert d.expect('user').text == 'ada'
	// A password field with no name is still unnamed to a screen reader.
	issues := d.audit()
	assert issues.len == 1
	assert issues[0].kind == .missing_accessible_label && issues[0].id == 'pw'
}

fn test_nil_build_and_on_event_are_safe() {
	mut d := mount(unsafe { nil }, unsafe { nil })
	assert d.root().kind == .screen && d.root().children.len == 0
	fwd := d.tab()
	back := d.shift_tab()
	assert fwd == '' && back == ''
	assert d.hit_test(1, 1) == none
	miss_msg := d.click_at_refusal(1, 1)
	assert miss_msg.contains('nothing is at')
	x_msg := d.click_refusal('x')
	assert x_msg.contains('no element')
	idle_msg := d.activate_refusal()
	assert idle_msg != ''
	d.refresh()
	assert d.audit().len == 0
	// A Driver made without mount has no tree until something rebuilds it.
	mut bare := Driver{}
	assert bare.audit().len == 0 && bare.hit_test(1, 1) == none
	bare_msg := bare.click_at_refusal(1, 1)
	assert bare_msg.contains('nothing is at') && bare.focused_id() == ''
	mut e := mount(fn () ui.Element {
		return window([btn('go', r(0, 0, 10, 10))])
	}, unsafe { nil })
	ev_go := e.click('go')!
	assert ev_go == 'go'
	assert e.events() == ['go']
}

fn test_audit_is_silent_on_a_clean_layout() {
	root := window([
		btn('save', r(10, 10, 80, 30)),
		btn('cancel', r(90, 10, 80, 30)), // shares an edge with save
		btn('edge', r(319.6 + 0.1, 50, 80.3, 20)), // f64 puts its right edge 6e-14 past the window
		ui.text_field('query', 'Search', '', r(10, 80, 200, 30), ui.BoxStyle{}, ui.TextStyle{},
			0),
		ui.with_tooltip(ui.button('gear', '', r(220, 80, 30, 30), ui.BoxStyle{}, ui.TextStyle{}),
			'Settings'),
		ui.Element{
			kind:                .slider
			id:                  'volume'
			frame:               r(260, 80, 120, 30)
			accessibility_label: 'Volume'
		},
		ui.label('tag', 'New', r(15, 15, 30, 10), ui.TextStyle{}), // a label over a button is no control collision
		ui.scroll('list', r(10, 120, 200, 100), 0xffffff, [
			btn('far', r(0, 400, 80, 30)),
		]),
		ui.Element{
			...ui.view('drawer', r(500, 0, 100, 100), clear_box(), [
				btn('save', r(0, 0, 50, 20)),
				btn('nil_size', r(0, 0, 0, 0)),
				ui.button('blank', '', r(0, 30, 50, 20), ui.BoxStyle{}, ui.TextStyle{}),
			])
			hidden: true
		},
		ui.Element{
			...btn('later', r(0, 0, 0, 0))
			enabled: false
		},
		ui.view('popover', r(0, 0, 400, 300), clear_box(), [
			ui.Element{
				...ui.button_view('dismiss', r(0, 0, 400, 300), clear_box(), [])
				accessibility_label: 'Close'
			},
			ui.view('dialog', r(100, 80, 200, 140), ui.BoxStyle{}, [
				ui.label('heading', 'Choose', r(10, 10, 100, 20), ui.TextStyle{}),
				btn('apply', r(10, 100, 80, 30)),
			]),
		]),
	])
	assert audit(root) == []AuditIssue{}
	d := static_app(root)
	assert d.audit() == []AuditIssue{}
	assert d.expect('dismiss').label == 'Close'
}

fn test_audit_reports_each_defect_kind() {
	root := window([
		btn('twin', r(0, 0, 50, 20)),
		ui.label('twin', 'Twin', r(0, 30, 50, 20), ui.TextStyle{}),
		btn('zero', r(0, 60, 0, 20)),
		btn('wide', r(350, 60, 100, 20)),
		btn('left', r(-10, 270, 50, 20)),
		btn('a', r(0, 100, 60, 30)),
		btn('b', r(40, 110, 60, 30)),
		btn('c', r(0, 150, 60, 30)),
		btn('d', r(0, 150, 60, 30)),
		btn('outer_btn', r(120, 150, 60, 30)),
		btn('inner_btn', r(130, 155, 20, 15)),
		ui.button('mute', '  ', r(200, 200, 30, 30), ui.BoxStyle{}, ui.TextStyle{}),
		ui.view('panel', r(0, 200, 100, 60), clear_box(), [
			btn('inner', r(0, 0, 50, 50)),
		]),
		btn('across', r(10, 210, 20, 20)), // overlaps inner, but they are not siblings
	])
	got := audit(root).map('${it.kind}:${it.id}:${it.other_id}')
	assert got == [
		'duplicate_id:twin:twin',
		'zero_size_interactive:zero:',
		'out_of_bounds:wide:',
		'out_of_bounds:left:',
		'missing_accessible_label:mute:',
		'interactive_overlap:a:b',
		'interactive_overlap:c:d',
		'interactive_overlap:outer_btn:inner_btn',
	]
	assert static_app(root).audit() == audit(root)
	// Without a sized root there is no window to fall outside of.
	loose := ui.screen(0xffffff, [btn('anywhere', r(-50, -50, 20, 20))])
	assert audit(loose).len == 0
}

fn test_stock_components_and_presentation_backdrops_stay_audit_clean() {
	slider := ui.styled_slider(ui.StyledSliderConfig{
		id:                  'vol'
		frame:               r(10, 10, 200, 40)
		value:               30
		accessibility_label: 'Volume'
	})!
	bar := ui.scrollbar(ui.ScrollbarConfig{
		id:      'bar'
		frame:   r(380, 0, 12, 300)
		content: 900
	})!
	sheet := ui.view('panel', r(50, 50, 300, 200), ui.BoxStyle{}, [
		ui.Element{
			...ui.button('surface', '', r(0, 0, 300, 200), clear_box(), ui.TextStyle{})
			accessibility_role: 'presentation'
		},
		btn('ok', r(200, 150, 80, 30)),
	])
	assert audit(window([slider, bar, sheet])) == []AuditIssue{}
}

// group nests one `same` button keyed `same` in a parent, so controls under different parents
// share both an id and a parent-local key.
fn group(id string, action string) ui.Element {
	return ui.view(id, r(0, 0, 400, 300), clear_box(), [
		ui.Element{
			...ui.with_action(btn('same', r(0, 0, 40, 20)), action)
			key: 'same'
		},
	])
}

fn keyed(id string, key string, frame ui.Rect) ui.Element {
	return ui.Element{
		...btn(id, frame)
		key: key
	}
}

fn test_focus_follows_the_reconciliation_path_not_a_parent_local_key() {
	mut d := static_app(window([group('left', 'first'), group('right', 'second'),
		btn('last', r(0, 40, 40, 20))]))
	t1 := d.tab()
	e1 := d.activate_focused()!
	t2 := d.tab()
	e2 := d.activate_focused()!
	t3 := d.tab()
	assert [t1, e1, t2, e2, t3] == ['same', 'first', 'same', 'second', 'last']
	t4 := d.shift_tab()
	e4 := d.activate_focused()!
	assert t4 == 'same' && e4 == 'second'
	// Fully duplicate siblings (same key and id) share a path; the flat index tells them apart.
	mut twins := static_app(window([keyed('twin', 'k', r(0, 0, 40, 20)), keyed('twin', 'k',
		r(50, 0, 40, 20)), btn('end', r(100, 0, 40, 20))]))
	steps := [twins.tab(), twins.tab(), twins.tab()]
	assert steps == ['twin', 'twin', 'end']
	// A sibling inserted ahead leaves focus on the same twin; once the number of twins
	// changes, which one is which is ambiguous, so focus is dropped.
	mut s := &Counter{}
	mut shift := mount(fn [s] () ui.Element {
		mut kids := []ui.Element{}
		if s.count > 0 {
			kids << btn('ahead', r(90, 0, 10, 10))
		}
		acts := if s.count > 1 { ['first', 'second', 'third'] } else { ['first', 'second'] }
		for i, act in acts {
			kids << ui.with_action(keyed('same', 'k', r(i * 30, 0, 20, 20)), act)
		}
		return window(kids)
	}, unsafe { nil })
	ev_twin := shift.click_at(31, 1)!
	s.count = 1
	shift.refresh()
	ev_kept := shift.activate_focused()!
	assert ev_twin == 'second' && ev_kept == 'second'
	s.count = 2
	shift.refresh()
	assert shift.focused_id() == ''
	// Twins are counted among one parent's children at each level: a matching button that
	// appears under another of the duplicate rows does not take focus from the pressed row.
	mut rows := &Counter{}
	mut nested := mount(fn [rows] () ui.Element {
		mut kids := []ui.Element{}
		for i, act in ['left', 'middle', 'right'] {
			other_go := if rows.count == 0 { 0 } else { 2 }
			id := if i == 1 || i == other_go { 'go' } else { 'other' }
			kids << ui.Element{
				...ui.view('row', r(i * 30, 0, 20, 20), clear_box(), [
					ui.with_action(btn(id, r(0, 0, 20, 20)), act),
				])
				key: 'row'
			}
		}
		return window(kids)
	}, unsafe { nil })
	ev_mid := nested.click_at(31, 1)!
	rows.count = 1
	nested.refresh()
	ev_row := nested.activate_focused()!
	assert ev_mid == 'middle' && ev_row == 'middle'
}

fn test_focus_never_passes_to_a_replacement_or_shifted_control() {
	// A keyed control replaced by one with the same id and another key is a new native view.
	mut c := &Counter{}
	mut reused := mount(fn [c] () ui.Element {
		key := if c.count == 0 { 'old' } else { 'new' }
		return window([keyed('reused', key, r(0, 0, 40, 20))])
	}, fn [mut c] (event string) {
		c.count++
	})
	reused.focus('reused')!
	assert reused.expect('reused').focused
	ev_reused := reused.activate_focused()!
	assert ev_reused == 'reused'
	assert reused.focused_id() == '' && !reused.expect('reused').focused
	// Unkeyed identity is the child index at every level: a sibling inserted ahead of an
	// ancestor drops focus, while growth inside an earlier sibling (which only shifts flat
	// indices) keeps it.
	mut s := &Counter{}
	mut shifted := mount(fn [s] () ui.Element {
		mut kids := []ui.Element{}
		if s.count >= 2 {
			kids << btn('ahead', r(0, 60, 40, 20))
		}
		kids << ui.view('box', r(0, 30, 400, 30), clear_box(), if s.count >= 1 {
			[ui.label('note', 'Saved', r(0, 0, 80, 20), ui.TextStyle{})]
		} else {
			[]ui.Element{}
		})
		kids << ui.view('row', r(0, 0, 400, 30), clear_box(), [btn('go', r(0, 0, 40, 20))])
		return window(kids)
	}, fn [mut s] (event string) {
		s.count++
	})
	ev_go := shifted.click('go')!
	assert ev_go == 'go'
	assert shifted.focused_id() == 'go' && shifted.expect('go').focused
	ev_ret := shifted.activate_focused()!
	assert ev_ret == 'go'
	assert shifted.focused_id() == ''
	// Ids are part of the path at every level, a headless rule (reconciliation_child_key reads
	// no id): renaming an ancestor drops focus too.
	mut p := &Counter{}
	mut renamed := mount(fn [p] () ui.Element {
		return window([ui.view('parent${p.count}', r(0, 0, 20, 20), clear_box(), [
			btn('go', r(0, 0, 10, 10)),
		])])
	}, unsafe { nil })
	renamed.focus('go')!
	p.count++
	renamed.refresh()
	assert renamed.focused_id() == ''
}

fn test_audit_requires_a_role_on_every_raw_draggable_surface() {
	surface := fn (id string, clickable bool, draggable bool, role string) ui.Element {
		return ui.Element{
			...ui.view(id, r(10, 10, 0, 40), ui.BoxStyle{}, [])
			clickable:          clickable
			draggable:          draggable
			accessibility_role: role
		}
	}
	quiet := [surface('drag', false, true, ''), surface('both', true, true, ''), ui.Element{
		kind:      .opengl
		id:        'gl'
		frame:     r(10, 10, 0, 40)
		clickable: true
	}]
	assert audit(window(quiet)) == []AuditIssue{}
	loud := [surface('pad', true, false, ''), surface('knob', true, true, 'slider'),
		surface('handle', false, true, 'button'), ui.Element{
			...ui.image('photo', '', r(10, 10, 0, 40))
			clickable: true
		}]
	got := audit(window(loud)).map('${it.kind}:${it.id}')
	assert got == ['zero_size_interactive:pad', 'missing_accessible_label:pad',
		'zero_size_interactive:knob', 'missing_accessible_label:knob', 'zero_size_interactive:handle',
		'missing_accessible_label:handle', 'zero_size_interactive:photo',
		'missing_accessible_label:photo']
}

fn range_slider(id string, start f64, end f64) ui.Element {
	return ui.styled_slider(ui.StyledSliderConfig{
		id:                  id
		frame:               r(10, 10, 200, 40)
		range:               true
		start:               start
		end:                 end
		accessibility_label: 'Price'
	}) or { panic(err) }
}

fn test_audit_accepts_stacked_range_slider_thumbs_only() {
	// Coincident thumbs in both stacking orders (the start goes on top in the upper half) and
	// nearly coincident ones are stock output, not a defect.
	for pair in [[50.0, 50.0], [80.0, 80.0], [50.0, 52.0]] {
		d := static_app(window([range_slider('price', pair[0], pair[1])]))
		lo := d.expect(ui.styled_slider_thumb_id('price', .start)).bounds
		hi := d.expect(ui.styled_slider_thumb_id('price', .end)).bounds
		assert collide(lo, hi) && d.audit() == []AuditIssue{}
	}
	// thumb has the stock thumb shape: a draggable view with the slider role and class.
	thumb := fn (id string, x f64) ui.Element {
		return ui.with_classes(ui.Element{
			...ui.view(id, r(x, 0, 20, 20), ui.BoxStyle{}, [])
			draggable:           true
			accessibility_role:  'slider'
			accessibility_label: 'Thumb'
		}, 'slider-thumb')
	}
	start := ui.styled_slider_thumb_id('price', .start)
	end := ui.styled_slider_thumb_id('price', .end)
	// The exemption needs both thumbs of the parent's own slider; unnamed parents get none.
	got := audit(window([
		ui.view('price', r(0, 0, 100, 30), clear_box(), [thumb(start, 0), thumb('price:x', 5)]),
		ui.view('other', r(0, 40, 100, 30), clear_box(), [thumb(start, 0), thumb(end, 5)]),
		ui.view('', r(0, 80, 100, 30), clear_box(), [thumb('', 0), thumb('', 5)]),
	])).map('${it.kind}:${it.id}:${it.other_id}')
	assert got == ['duplicate_id:${start}:${start}', 'interactive_overlap:${start}:price:x',
		'interactive_overlap:${start}:${end}', 'interactive_overlap::']
	// The ids alone are not enough: buttons, or thumbs without the slider-thumb class, given
	// both thumb ids of their parent still overlap.
	f := r(0, 0, 20, 20)
	panel_start := ui.styled_slider_thumb_id('panel', .start)
	panel_end := ui.styled_slider_thumb_id('panel', .end)
	classless := fn [thumb] (id string, x f64) ui.Element {
		return ui.Element{
			...thumb(id, x)
			classes: []string{}
		}
	}
	posers := audit(window([
		ui.view('panel', r(0, 0, 100, 30), clear_box(), [btn(panel_start, f), btn(panel_end, f)]),
		ui.view('price', r(0, 40, 100, 30), clear_box(), [classless(start, 0), classless(end, 5)]),
	])).map('${it.kind}:${it.id}:${it.other_id}')
	assert posers == ['interactive_overlap:${panel_start}:${panel_end}',
		'interactive_overlap:${start}:${end}']
}
