module tui

import math
import ui

fn test_widget_cells() {
	plain := ui.TextStyle{}
	box := ui.BoxStyle{ bg: 0x234567 }
	mut children := [
		ui.label('label', 'café', ui.rect(0, 0, 12, 1), ui.TextStyle{
			color:            0x123456
			background_color: 0x013579
			bold:             true
		}),
		ui.button('button', 'Save', ui.rect(0, 1, 12, 1), box, plain),
		ui.checkbox('checked', 'Ready', true, ui.rect(0, 2, 12, 1), plain),
		ui.checkbox('unchecked', '', false, ui.rect(0, 3, 12, 1), plain),
		ui.text_field('empty', 'Type here', '', ui.rect(0, 4, 12, 1), box, plain, 0),
		ui.text_field('input', 'Ignored', 'Typed', ui.rect(0, 5, 12, 1), box, plain, 0),
		ui.text_area('area', 'one\ntwo', ui.rect(0, 6, 12, 2), box, plain),
		ui.dropdown('choice', 'Blue', ['Blue', 'Red'], ui.rect(0, 8, 12, 1), box, plain),
		ui.switch_control(ui.SwitchConfig{ id: 'switch', active: true, frame: ui.rect(0, 9, 12, 1) }),
		ui.toggle_button(ui.ToggleButtonConfig{ id: 'toggle', title: 'Pin', pressed: true, frame: ui.rect(0, 10, 12, 1) }),
		ui.Element{ ...ui.image('image', 'image.png', ui.rect(0, 11, 12, 1)), text: 'RAW', accessibility_label: 'Photo' },
		ui.Element{ ...ui.opengl('gl', ui.rect(0, 12, 12, 1)), text: 'RAW' },
		ui.slider(ui.SliderConfig{ id: 'slider', frame: ui.rect(0, 13, 8, 1), min: 20, max: 60, value: 40 }),
		ui.progress_bar(ui.ProgressBarConfig{ id: 'progress', frame: ui.rect(0, 14, 8, 1), value: 3, max: 4 }),
		ui.Element{ kind: .view, accessibility_role: 'progressbar', accessibility_value: '100%', frame: ui.rect(0, 15, 8, 1) },
		ui.Element{ kind: .label, text: 'Disabled', enabled: false, frame: ui.rect(0, 16, 12, 1), text_style: ui.TextStyle{ bold: true } },
		ui.scroll('scroll', ui.rect(0, 17, 4, 1), 0x123456, [
			ui.label('inside', 'abcdef', ui.rect(1, 0, 6, 1), plain),
		]),
		// A progress container whose value is a step number, or empty while loading, keeps its children.
		ui.Element{
			...ui.view('step', ui.rect(0, 18, 6, 1), ui.BoxStyle{ transparent: true }, [
				ui.label('caption', 'Step 2', ui.rect(0, 0, 6, 1), plain),
			])
			accessibility_role:  'progressbar'
			accessibility_value: '2'
		},
		ui.Element{
			...ui.view('loading', ui.rect(7, 18, 5, 1), ui.BoxStyle{ transparent: true }, [
				ui.label('wait', 'Wait', ui.rect(0, 0, 5, 1), plain),
			])
			accessibility_role: 'progressbar'
		},
	]
	// Values that are not plain numbers keep the container: step text, n/a and a missing maximum.
	for i, value in ['Step 2 of 3', 'n/a%', '2 of ', '5.0e-01 of 1.0e+00'] {
		children << ui.Element{
			...ui.view('v${i}', ui.rect(2 * i, 19, if i < 3 { 2 } else { 6 }, 1), ui.BoxStyle{ transparent: true }, [
				ui.label('c${i}', 'ABCD'[i..i + 1], ui.rect(0, 0, 2, 1), plain),
			])
			accessibility_role:  'progressbar'
			accessibility_value: value
		}
	}
	root := ui.screen(0xabcdef, children)
	f := render_element(root, RenderOptions{ width: 12, height: 20, cell_px_w: 1, cell_px_h: 1 })!
	expected := ['café', '[ Save ]', '[x] Ready', '[ ]', 'Type here', 'Typed', 'one', 'two', 'Blue v',
		'[x] Switch', '[ Pin ]', 'Photo', '', '[===---]', '[====--]', '[======]', 'Disabled', ' abc',
		'Step 2 Wait']
	for y, line in expected {
		assert f.line_text(y).trim_right(' ') == line
	}
	assert f.cell_at(3, 0) == Cell{ ch: `é`, fg: 0x123456, bg: 0x013579, bold: true }
	assert f.cell_at(10, 1).bg == box.bg
	assert f.cell_at(11, 12).bg == root.box.bg
	assert f.cell_at(0, 10).reverse && !f.cell_at(0, 16).bold
	assert f.cell_at(0, 17).bg == 0x123456 && f.line_text(19) == 'A B C [==--]'
}

fn test_nested_borders_and_clipping() {
	plain := ui.TextStyle{}
	border := ui.BoxStyle{
		bg:            0x6789ab
		border_color:  0x123456
		border_left:   1
		border_top:    1
		border_right:  1
		border_bottom: 1
	}
	viewport := RenderOptions{ width: 8, height: 5 }
	root := ui.screen(0, [
		ui.view('panel', ui.rect(8, 16, 48, 64), border, [
			ui.label('clipped', '0123456789\nabcdefghij', ui.rect(3, 16, 80, 32), plain),
			ui.Element{
				...ui.view('hidden', ui.rect(8, 16, 32, 32), ui.BoxStyle{}, [
					ui.label('descendant', 'Leak', ui.rect(0, 0, 32, 16), plain),
				])
				hidden: true
			},
		]),
	])
	f := render_element(root, viewport)!
	assert f.line_text(0) == '        '
	assert f.line_text(1) == ' ┌────┐ '
	assert f.line_text(2) == ' │1234│ '
	assert f.line_text(3) == ' │bcde│ '
	assert f.line_text(4) == ' └────┘ '
	assert f.cell_at(1, 1).fg == border.border_color
	assert f.cell_at(2, 2).bg == border.bg
	ascii := render_element(root, RenderOptions{ ...viewport, ascii_borders: true })!
	assert ascii.line_text(1) == ' +----+ '
	assert ascii.line_text(3) == ' |bcde| '
	hidden := render_element(ui.Element{ ...root, hidden: true }, viewport)!
	assert hidden.line_text(2) == '        '

	offscreen := ui.view('offscreen', ui.rect(-8, 0, 32, 48), border, [
		ui.label('inside', 'abcde', ui.rect(-8, 16, 40, 16), plain),
	])
	clipped := render_element(offscreen, viewport)!
	assert clipped.line_text(0) == '──┐     '
	assert clipped.line_text(1) == 'cd│     '
	assert clipped.line_text(2) == '──┘     '
	one_side := render_element(ui.view('side', ui.rect(0, 0, 24, 32), ui.BoxStyle{
		border_bottom: 1
		transparent:   true
	}, []), viewport)!
	assert one_side.line_text(0) == '        '
	assert one_side.line_text(1) == '───     '
	assert one_side.cell_at(0, 0).bg == default_color
}

fn test_secure_and_control_text() {
	opts := RenderOptions{ width: 16, height: 4, cell_px_w: 1, cell_px_h: 1 }
	secret := 'sëcret\n\x1b[2J'
	root := ui.screen(0, [
		ui.Element{
			...ui.text_field('secret', 'Hint', secret, ui.rect(0, 0, 16, 1), ui.BoxStyle{}, ui.TextStyle{}, 0)
			secure:              true
			accessibility_label: secret
		},
		ui.Element{ kind: .button, secure: true, text: 'password', frame: ui.rect(0, 1, 16, 1) },
		ui.Element{ kind: .dropdown, secure: true, text: 'token', frame: ui.rect(0, 2, 16, 1) },
		ui.label('controls', 'a\x1b[2J\r\x7f\u0085b', ui.rect(0, 3, 16, 1), ui.TextStyle{}),
	])
	f := render_element(root, opts)!
	assert f.line_text(0) == '***********     '
	assert f.line_text(1) == '[ ******** ]    '
	assert f.line_text(2) == '***** v         '
	assert f.line_text(3) == 'a [2J   b       '
	for y in 0 .. f.height {
		assert !f.line_text(y).contains(secret)
		assert !f.line_text(y).contains('password')
		assert !f.line_text(y).contains('token')
	}
	for output in [render_full_ansi(f, false)!,
		diff_ansi(render_element(ui.screen(0, []), opts)!, f, false)!] {
		assert !output.contains('sëcret')
		assert !output.contains('password')
		assert !output.contains('token')
		assert output.count('\x1b[2J') <= 1
	}
}

fn update_tree(step int) ui.Element {
	return ui.screen(0x010203, [
		ui.Element{
			...ui.label('target', if step == 1 { 'néw' } else { 'old' }, ui.rect(2, 1, 12, 1),
				ui.TextStyle{ color: if step == 2 { u32(0xfedcba) } else { u32(0x120034) }, bold: step == 1 })
			focused: step == 2
			hidden:  step == 3
		},
		ui.label('static', 'unchanged', ui.rect(0, 4, 15, 1), ui.TextStyle{}),
	])
}

fn require_screen_cells(screen VtScreen, f Frame) {
	for y in 0 .. f.height {
		for x in 0 .. f.width {
			assert screen.cell_at(x, y) == f.cell_at(x, y)
		}
		assert screen.line(y) == f.line_text(y)
	}
}

fn test_full_and_diff_round_trips() {
	for no_color in [false, true] {
		opts := RenderOptions{ width: 24, height: 6, cell_px_w: 1, cell_px_h: 1, no_color: no_color }
		mut prev := render_element(update_tree(0), opts)!
		mut screen := new_vt_screen(opts.width, opts.height)!
		full := render_full_ansi(prev, no_color)!
		assert full.contains('\x1b[2J')
		assert !no_color || !full.contains('m')
		screen.feed(full)
		require_screen_cells(screen, prev)
		for step in 1 .. 5 {
			next := render_element(update_tree(step), opts)!
			diff := diff_ansi(prev, next, no_color)!
			assert diff.len > 0
			assert diff.len < render_full_ansi(next, no_color)!.len
			assert !no_color || !diff.contains('m')
			// Odd steps replay the diff one byte at a time, splitting its UTF-8 and CSI sequences.
			if step % 2 == 1 {
				feed_bytes(mut screen, diff)
			} else {
				screen.feed(diff)
			}
			require_screen_cells(screen, next)
			assert diff_ansi(next, next, no_color)! == ''
			prev = next
		}
	}
}

fn test_diff_groups_runs_and_resets_removed_styles() {
	plain := Frame{ width: 5, height: 1, cells: []Cell{len: 5, init: Cell{ ch: `a` }} }
	next := Frame{
		...plain
		cells: [
			Cell{ ch: `b`, fg: 0x123456, bg: 0xabc001, bold: true, reverse: true },
			Cell{ ch: `c`, fg: 0x123456 },
			Cell{ ch: `a` },
			Cell{ ch: `d`, bg: 0xabc001 },
			Cell{ ch: `e` },
		]
	}
	assert diff_ansi(plain, next, true)! == '\x1b[1;1Hbc\x1b[1;4Hde'
	styles_only := Frame{ ...plain, cells: next.cells.map(Cell{ ...it, ch: `a` }) }
	assert diff_ansi(plain, styles_only, true)! == ''
	mut screen := new_vt_screen(5, 1)!
	screen.feed(render_full_ansi(plain, false)!)
	diff := diff_ansi(plain, next, false)!
	assert diff.count('H') == 2
	screen.feed(diff)
	require_screen_cells(screen, next)
	screen.feed(diff_ansi(next, plain, false)!)
	require_screen_cells(screen, plain)
	screen.feed(diff_ansi(plain, styles_only, false)!)
	require_screen_cells(screen, styles_only)
}

fn test_vt_cursor_clear_and_erase() {
	mut screen := new_vt_screen(5, 3)!
	screen.feed('abc\rD\nE')
	assert screen.line(0) == 'Dbc  '
	assert screen.line(1) == ' E   '
	assert screen.cursor_x() == 2
	assert screen.cursor_y() == 1
	screen.feed('\x1b[2;1f12345\x1b[2;3H\x1b[K')
	assert screen.line(1) == '12   '
	screen.feed('\x1b[2;1H12345\x1b[2;3H\x1b[1K')
	assert screen.line(1) == '   45'
	screen.feed('\x1b[2K')
	assert screen.line(1) == '     '
	screen.feed('\x1b[3;1HX\x1b[2;3H\x1b[2J')
	assert screen.text() == '     \n     \n     '
	assert screen.cursor_x() == 2
	assert screen.cursor_y() == 1
	screen.feed('\x1b[Hxy\x1b[3;1HABCDE\r\nZ')
	assert screen.text() == '     \nABCDE\nZ    '
	screen.feed('\x1b[0;0fxyz?!Q')
	assert screen.line(0) == 'xyz?!'
	assert screen.line(1) == 'QBCDE'
	assert screen.line(-1) == ''
	assert screen.line(3) == ''
	assert screen.cell_at(5, 0) == Cell{}
}

// feed_bytes feeds one byte at a time, so every UTF-8, CSI and string state spans feeds.
fn feed_bytes(mut screen VtScreen, data string) {
	for i in 0 .. data.len {
		screen.feed(data[i..i + 1])
	}
}

fn test_vt_streaming_utf8_csi_and_styles() {
	mut screen := new_vt_screen(8, 2)!
	feed_bytes(mut screen, '\x1b[1;2H\x1b[1;7;38;2;12;34;56;48;2;78;90;123m┌é🙂\x1b[22;27;39;49mZ')
	assert screen.line(0) == ' ┌é🙂Z  '
	assert screen.cell_at(1, 0) == Cell{ ch: `┌`, fg: 0x0c2238, bg: 0x4e5a7b, bold: true, reverse: true }
	assert screen.cell_at(5, 0) == Cell{ ch: `Z` }
	feed_bytes(mut screen, '\x1b[2;1H\x1b[48;2;9;8;7m\x1b[2K\x1b[mX')
	assert screen.cell_at(0, 1) == Cell{ ch: `X` }
	assert screen.cell_at(7, 1) == Cell{ bg: 0x090807 }
	// An OSC ended by BEL, a charset designation and a DCS ended by ESC \ print nothing.
	feed_bytes(mut screen, '\x1b[1;7;38;2;999;1;2mA\x1b[38;2;1m\x1b]0;title\x07B\x1b(BC\x1bPzz\x1b\\')
	assert screen.cell_at(1, 1) == Cell{ ch: `A`, bold: true, reverse: true }
	assert screen.cell_at(2, 1) == Cell{ ch: `B`, bold: true, reverse: true }
		&& screen.cell_at(3, 1) == Cell{ ch: `C`, bold: true, reverse: true }
		&& screen.cell_at(4, 1) == Cell{ bg: 0x090807 }
	feed_bytes(mut screen, '\x1b[${'7'.repeat(256)};${'9'.repeat(256)}H\x1b[0m!')
	assert screen.cell_at(7, 1) == Cell{ ch: `!` }
	// The first 24 parameters apply: the 24th sets bold and the 7 after it is ignored.
	feed_bytes(mut screen, '\x1b[${'0;'.repeat(23)}1;7;${'0;'.repeat(6)}m\x1b[H\xff\xe2X')
	// An ESC ends a string as in the DEC parser terminals follow, so ESC q is a sequence of its own and X prints.
	feed_bytes(mut screen, '\x1b[0m\x1b[1;4HA\x1b]abc\x1bqX\x07B')
	assert screen.line(0) == '��XAXB  ' && screen.cell_at(2, 0) == Cell{ ch: `X`, bold: true }
		&& screen.cell_at(4, 0) == Cell{ ch: `X` }
}

fn test_invalid_and_extreme_geometry() {
	root := ui.screen(0, [])
	assert render_element(root, RenderOptions{})!.cells.len == 80 * 24
	for size in [[0, 1], [1, 0], [-1, 2], [513, 1], [1, 257], [2147483647, 2147483647]] {
		w, h := size[0], size[1]
		if _ := render_element(root, RenderOptions{ width: w, height: h }) {
			assert false, 'render accepted invalid bounds'
		}
		if _ := new_vt_screen(w, h) {
			assert false, 'verifier accepted invalid bounds'
		}
	}
	for invalid in [0.0, -2.0, 1.000001e6, 1e308, math.inf(1), math.inf(-1), math.nan()] {
		if _ := render_element(root, RenderOptions{ cell_px_w: invalid }) {
			assert false, 'render accepted invalid cell width'
		}
		if _ := render_element(root, RenderOptions{ cell_px_h: invalid }) {
			assert false, 'render accepted invalid cell height'
		}
	}
	f := render_element(root, RenderOptions{ width: 512, height: 256 })!
	assert f.cells.len == 512 * 256
	assert f.cell_at(-1, 0) == Cell{}
	assert f.cell_at(512, 0) == Cell{}
	assert f.cell_at(0, 256) == Cell{}
	assert f.line_text(-1) == ''
	assert f.line_text(256) == ''
	mut screen := new_vt_screen(512, 256)!
	screen.feed('\x1b[256;512Hz')
	assert screen.cell_at(511, 255).ch == `z`

	mut children := []ui.Element{}
	for bad_rect in [ui.rect(math.nan(), 0, 8, 8), ui.rect(0, 0, math.inf(1), 1), ui.rect(1, 0, -1, 1),
		ui.rect(0.1, 0, 0, 1), ui.rect(-1e308, 0, 1e307, 1)] {
		children << ui.label('bad', 'offscreen', bad_rect, ui.TextStyle{})
	}
	children << ui.Element{ kind: .slider, frame: ui.rect(0, 1, 8, 1), min_value: -1e308, max_value: 1e308, value: 0 }
	children << ui.Element{ kind: .slider, frame: ui.rect(0, 2, 8, 1), value: math.nan() }
	// A half-full slider whose ends lie far past the clip fills every visible cell.
	children << ui.Element{ kind: .slider, frame: ui.rect(-1.5e9, 3, 4e9, 1), value: 50 }
	extreme := render_element(ui.screen(0, children), RenderOptions{ width: 8, height: 4, cell_px_w: 1, cell_px_h: 1 })!
	assert extreme.line_text(0) == '        '
	assert extreme.line_text(1) == '[===---]'
	assert extreme.line_text(2) == '[------]' && extreme.line_text(3) == '========'
	// A meter's ends hold at any distance. With an edge past 2^53 cells, a span wider than f64's range or,
	// on 1e-308 px cells, quotients that overflow f64, a full meter stays full, and a quarter-full one,
	// whose fill ends far left of the grid, stays empty.
	full := ui.Element{ kind: .slider, value: 100 }
	quarter := ui.Element{ kind: .slider, value: 25 }
	px := RenderOptions{ width: 128, height: 1, cell_px_w: 1, cell_px_h: 1 }
	mut far := []string{}
	for frame in [ui.rect(-1e17, 0, 1.00000000000000016e17, 1), ui.rect(-1e18, 0, 1e18 + 128, 1),
		ui.rect(-18014398509481984.0, 0, 18014398509481988.0, 1)] {
		far << render_element(ui.Element{ ...full, frame: frame }, px)!.line_text(0).trim_right(' ')
	}
	for w in [1e-307, 1e-308] {
		sub := RenderOptions{ width: 6, height: 1, cell_px_w: w, cell_px_h: 1 }
		for el in [ui.Element{ ...quarter, frame: ui.rect(-1, 0, 2.5, 1) },
			ui.Element{ ...full, frame: ui.rect(-4, 0, 12, 1) },
			ui.Element{ ...quarter, frame: ui.rect(-4, 0, 12, 1) },
			ui.Element{ ...full, frame: ui.rect(-8, 0, 16, 1) }] {
			far << render_element(el, sub)!.line_text(0)
		}
	}
	huge := ui.view('huge', ui.rect(0, 0, 1e308, 1e308), ui.BoxStyle{ bg: 1 }, [])
	tiny := render_element(huge, RenderOptions{ width: 1, height: 1, cell_px_w: 1e-308, cell_px_h: 1e-308 })!
	assert tiny.cell_at(0, 0).bg == 1 && far == ['='.repeat(15) + ']', '='.repeat(127) + ']', '===]',
		'------', '======', '------', '======', '------', '======', '------', '======']
	wide := ui.view('wide', ui.rect(1e6, 0, 1e6, 1), ui.BoxStyle{ bg: 1 }, [])
	scaled := render_element(wide, RenderOptions{ width: 3, height: 1, cell_px_w: 1e6, cell_px_h: 1 })!
	// Pixel edges that underflow to zero cells keep their side of zero, and a positive width
	// absorbed by its origin still keeps the cell its start falls in.
	specks := ui.screen(0, [
		ui.view('speck', ui.rect(0, 0, 1e-320, 1), ui.BoxStyle{ bg: 2 }, []),
		ui.view('behind', ui.rect(-2e-320, 0, 1e-320, 1), ui.BoxStyle{ bg: 9 }, []),
		ui.view('grain', ui.rect(8e6, 0, 1e-10, 1), ui.BoxStyle{ bg: 3 }, []),
		ui.view('straddle', ui.rect(-1e-320, 1, 2e-320, 1), ui.BoxStyle{ bg: 6 }, []),
		ui.view('ledge', ui.rect(5e6, 1, 1e6, 1e-17), ui.BoxStyle{ bg: 4 }, []),
	])
	dot := render_element(specks, RenderOptions{ width: 10, height: 2, cell_px_w: 1e6, cell_px_h: 1 })!
	assert scaled.cell_at(1, 0).bg == 1
	assert scaled.cell_at(2, 0).bg == default_color && dot.cell_at(0, 0).bg == 2 && dot.cell_at(1, 0).bg == 0
		&& dot.cell_at(8, 0).bg == 3 && dot.cell_at(9, 0).bg == 0 && dot.cell_at(0, 1).bg == 6
		&& dot.cell_at(5, 1).bg == 4 && dot.cell_at(6, 1).bg == 0
}

fn test_malformed_frames() {
	valid := Frame{ width: 1, height: 1, cells: [Cell{}] }
	different := Frame{ width: 2, height: 1, cells: [Cell{}, Cell{}] }
	malformed := Frame{ width: 1, height: 2, cells: [Cell{}] }
	huge := Frame{ width: 2147483647, height: 2147483647 }
	assert malformed.line_text(1) == ''
	assert huge.cell_at(2147483646, 2147483646) == Cell{}
	// Past 32 bits a row times the width overflows, so the bounds must not multiply.
	wide := Frame{ width: max_int, height: 4, cells: [Cell{ ch: `z` }] }
	assert (Frame{ ...huge, cells: [Cell{ ch: `z` }] }).cell_at(2, 2) == Cell{} && wide.cell_at(0, 0).ch == `z`
		&& wide.cell_at(0, 2) == Cell{} && wide.line_text(3) == ''
	assert huge.line_text(2147483646) == ''
	if _ := diff_ansi(valid, different, false) {
		assert false, 'diff accepted different dimensions'
	}
	if _ := diff_ansi(malformed, malformed, false) {
		assert false, 'diff accepted malformed frame'
	}
	if _ := render_full_ansi(malformed, false) {
		assert false, 'redraw accepted malformed frame'
	}
	if _ := render_full_ansi(Frame{ ...valid, cells: [Cell{ fg: 0x1000000 }] }, false) {
		assert false, 'redraw accepted a color above 24 bits'
	}
	if _ := diff_ansi(valid, Frame{ ...valid, cells: [Cell{ bg: 0x1000000 }] }, false) {
		assert false, 'diff accepted a color above 24 bits'
	}
}

fn test_meter_exact_cell_boundary_survives_normalization() {
	// 15 of 22 on 22 cells and 58% of 50 cells land a rounding error short of a cell boundary.
	meter := ui.Element{ kind: .view, accessibility_role: 'progressbar' }
	root := ui.screen(0, [
		ui.slider(ui.SliderConfig{ id: 'below', frame: ui.rect(0, 0, 24, 1), min: 0, max: 22, value: 14.75 }),
		ui.slider(ui.SliderConfig{ id: 'exact', frame: ui.rect(0, 1, 24, 1), min: 0, max: 22, value: 15 }),
		ui.Element{ ...meter, accessibility_value: '15 of 22', frame: ui.rect(0, 2, 24, 1) },
		ui.progress_bar(ui.ProgressBarConfig{ id: 'bar', frame: ui.rect(0, 3, 24, 1), value: 15, max: 22 }),
		ui.Element{ ...meter, accessibility_value: '58%', frame: ui.rect(0, 4, 52, 1) },
	])
	f := render_element(root, RenderOptions{ width: 52, height: 5, cell_px_w: 1, cell_px_h: 1 })!
	pad := ' '.repeat(28)
	assert f.line_text(0) == '[' + '='.repeat(14) + '-'.repeat(8) + ']' + pad
	exact := '[' + '='.repeat(15) + '-'.repeat(7) + ']' + pad
	assert f.line_text(1) == exact && f.line_text(2) == exact && f.line_text(3) == exact
		&& f.line_text(4) == '[' + '='.repeat(29) + '-'.repeat(21) + ']'
}

fn test_explicit_black_is_not_the_terminal_default() {
	opts := RenderOptions{ width: 8, height: 3, cell_px_w: 1, cell_px_h: 1 }
	ink := ui.TextStyle{ color: 0 }
	border := ui.BoxStyle{ transparent: true, border_left: 1 }
	light := render_element(ui.screen(0xffffff, [
		ui.label('ink', 'ink', ui.rect(0, 0, 8, 1), ink),
		ui.view('edge', ui.rect(0, 1, 8, 1), border, []),
	]), opts)!
	assert light.cell_at(0, 0) == Cell{ ch: `i`, fg: 0, bg: 0xffffff }
	assert light.cell_at(0, 1) == Cell{ ch: `│`, fg: 0, bg: 0xffffff }
	dark := render_element(ui.screen(0, []), opts)!
	assert dark.cell_at(0, 0) == Cell{ bg: 0 } && dark.cell_at(0, 0) != Cell{}
	assert render_full_ansi(light, false)!.contains('38;2;0;0;0')
	assert render_full_ansi(dark, false)!.contains('\x1b[48;2;0;0;0m')
	assert !render_full_ansi(dark, true)!.contains('m')
	mut screen := new_vt_screen(8, 3)!
	screen.feed(render_full_ansi(light, false)!)
	require_screen_cells(screen, light)
	screen.feed(diff_ansi(light, dark, false)!)
	require_screen_cells(screen, dark)
	screen.feed(diff_ansi(dark, light, false)!)
	require_screen_cells(screen, light)
	// Without a fill the terminal's own background stays.
	bare := render_element(ui.label('bare', 'a', ui.rect(0, 0, 8, 1), ink), opts)!
	assert bare.cell_at(0, 0) == Cell{ ch: `a`, fg: 0 }
	assert !render_full_ansi(bare, false)!.contains('48;')
}

fn wide_frame(text string, x int, width int) !Frame {
	return render_element(ui.screen(0x102030, [
		ui.label('wide', text, ui.rect(x, 0, width, 1), ui.TextStyle{ color: 0x405060 }),
	]), RenderOptions{ width: 10, height: 1, cell_px_w: 1, cell_px_h: 1 })
}

fn test_wide_and_zero_width_runes_keep_columns() {
	f := wide_frame('日本🙂x', 0, 10)!
	assert f.line_text(0) == '日本🙂x   '
	assert f.cell_at(0, 0).ch == `日` && f.cell_at(1, 0) == Cell{ ...f.cell_at(0, 0), ch: wide_tail }
	assert f.cell_at(6, 0).ch == `x`
	y := wide_frame('日本🙂y', 0, 10)!
	assert diff_ansi(f, y, true)! == '\x1b[1;7Hy'
	assert diff_ansi(f, wide_frame('月木🙂x', 0, 10)!, true)! == '\x1b[1;1H月木'
	// A wide rune cut by either edge leaves a blank, and so does one half covered by a sibling.
	assert wide_frame('a日b', 0, 2)!.line_text(0) == 'a         '
	assert wide_frame('日ab', -1, 10)!.line_text(0) == ' ab       '
	covered := render_element(ui.screen(0, [
		ui.label('under', '日本', ui.rect(0, 0, 6, 1), ui.TextStyle{}),
		ui.label('over', 'ab', ui.rect(1, 0, 2, 1), ui.TextStyle{}),
	]), RenderOptions{ width: 6, height: 1, cell_px_w: 1, cell_px_h: 1 })!
	assert covered.line_text(0) == ' ab   '
	// Marks, joiners, bidi controls and emoji modifiers take no cell; flags show their letters.
	assert wide_frame('a\u200b\u202eb\u0301\u2028c', 0, 10)!.line_text(0) == 'ab c      '
	assert wide_frame('👍\U0001f3fd\u200d❤\ufe0f🇫🇷', 0, 10)!.line_text(0) == '👍❤FR     '
	mut prev := f
	for no_color in [false, true] {
		mut screen := new_vt_screen(10, 1)!
		screen.feed(render_full_ansi(prev, no_color)!)
		for next in [y, wide_frame('a日本🙂x', 0, 10)!, wide_frame('ab', 1, 10)!,
			wide_frame('日本語日本', 0, 10)!, wide_frame('x日本語日本', 0, 10)!, f] {
			screen.feed(diff_ansi(prev, next, no_color)!)
			for col in 0 .. next.width {
				assert screen.cell_at(col, 0).ch == next.cell_at(col, 0).ch
				assert no_color || screen.cell_at(col, 0) == next.cell_at(col, 0)
			}
			prev = next
		}
	}
	// The encoders blank the stray halves and unsized runes a caller's own frame may hold.
	stray := Frame{
		width:  6
		height: 1
		cells:  [Cell{ ch: wide_tail }, Cell{ ch: `日` }, Cell{ ch: `a` }, Cell{ ch: `\u202e` },
			Cell{ ch: `b` }, Cell{ ch: `本` }]
	}
	assert render_full_ansi(stray, true)! == '\x1b[2J\x1b[1;1H  a b '
}

fn test_vt_wide_runes() {
	mut screen := new_vt_screen(5, 2)!
	screen.feed('日本語')
	assert screen.text() == '日本 \n語   '
	assert screen.cursor_x() == 2 && screen.cursor_y() == 1
	screen.feed('\x1b[1;2Ha')
	assert screen.line(0) == ' a本 '
	screen.feed('\x1b[1;4H\x1b[K')
	assert screen.line(0) == ' a   '
	screen.feed('\x1b[1;4H日\u200b!')
	assert screen.text() == ' a 日\n!    '
	mut narrow := new_vt_screen(1, 1)!
	narrow.feed('日a')
	assert narrow.text() == 'a'
}
