module ui

import os

pub struct VmlImportButtonApp {
pub mut:
	saved bool
}

// save records that the imported surface dispatched its tap action.
pub fn (mut app VmlImportButtonApp) save() {
	app.saved = true
}

fn vml_import_test_dir(name string) string {
	// The process ID keeps two test runs at once from deleting each other's
	// fixtures; os.temp_dir() can be the same folder for both.
	dir := os.join_path(os.temp_dir(), 'ui_vml_import_test', '${name}_${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir) or { panic(err) }
	return dir
}

fn test_parse_vml_file_expands_a_snake_case_imported_module() {
	dir := vml_import_test_dir('primary_screen')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'main.vml'), 'import PrimaryScreen

Screen {
	ScreenManager {
		PrimaryScreen {}
	}
}') or { panic(err) }
	os.write_file(os.join_path(dir, 'primary_screen.vml'), 'module PrimaryScreen

Screen {
	id: home
	Label { text: "Home" }
}') or { panic(err) }
	node := parse_vml_file(os.join_path(dir, 'main.vml')) or { panic(err) }
	assert node.tag == 'Screen'
	assert node.children[0].tag == 'ScreenManager'
	assert node.children[0].children[0].tag == 'Screen'
	assert node.children[0].children[0].id == 'home'
	assert node.children[0].children[0].children[0].prop('text') == 'Home'
}

fn test_imported_composite_button_accepts_children_and_dispatches_its_action() {
	dir := vml_import_test_dir('action_surface')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'app.vml'), 'import ActionSurface

Screen {
	ActionSurface {
		id: save_card
		on_tap: app.save()
		x: 20
		y: 20
		width: 180

		Label {
			text: "Save changes"
			x: 16
			y: 16
			width: save_card.width - 32
			height: 24
		}
	}
}') or { panic(err) }
	os.write_file(os.join_path(dir, 'action_surface.vml'), 'module ActionSurface

Rectangle {
	button_behavior: true
	height: 56
	background: #2563EB
	corner_radius: 8
}') or { panic(err) }

	mut app := new_vml_app_file(os.join_path(dir, 'app.vml'), VmlImportButtonApp{}) or {
		panic(err)
	}
	built := app.build(rect(0, 0, 320, 200)) or { panic(err) }
	assert built.children.len == 1
	surface := built.children[0]
	assert surface.kind == .view
	assert surface.button_behavior
	assert surface.accessibility_role == 'button'
	assert surface.accessibility_label == 'Save changes'
	assert surface.children.len == 1
	assert surface.children[0].frame.width == 148
	app.handle(surface.action_id) or { panic(err) }
	assert app.state().saved
}

fn test_parse_vml_file_rejects_missing_or_mismatched_import_modules() {
	dir := vml_import_test_dir('invalid_module')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'main.vml'), 'import PrimaryScreen
Screen { PrimaryScreen {} }') or { panic(err) }
	if _ := parse_vml_file(os.join_path(dir, 'main.vml')) {
		assert false, 'a missing import must be rejected'
	}
	os.write_file(os.join_path(dir, 'primary_screen.vml'), 'module WrongName
Screen {}') or { panic(err) }
	if _ := parse_vml_file(os.join_path(dir, 'main.vml')) {
		assert false, 'an imported file must declare the imported module name'
	}
}

fn test_parse_vml_file_rejects_import_cycles() {
	dir := vml_import_test_dir('cycle')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'main.vml'), 'import First
Screen { First {} }') or { panic(err) }
	os.write_file(os.join_path(dir, 'first.vml'), 'module First
import Second
Screen { Second {} }') or { panic(err) }
	os.write_file(os.join_path(dir, 'second.vml'), 'module Second
import First
Screen { First {} }') or { panic(err) }
	if _ := parse_vml_file(os.join_path(dir, 'main.vml')) {
		assert false, 'cyclic imports must be rejected'
	}
}

fn test_parse_vml_file_keeps_component_body_lexically_scoped_and_expands_caller_children() {
	dir := vml_import_test_dir('lexical_scope')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'main.vml'), 'import Card
import Badge

Screen {
	Card {
		id: outer_card
		Badge { text: "New" }
		Card {
			id: inner_card
		}
	}
	Badge {}
}') or {
		panic(err)
	}
	// Card's body contains a literal Card tag and a literal Badge tag without
	// importing either module. Main's imports must not leak into Card's body
	// or cause self-recursion.
	os.write_file(os.join_path(dir, 'card.vml'), 'module Card

Rectangle {
	Card {}
	Badge { text: "BodyLiteral" }
}') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'badge.vml'), 'module Badge

Label {
	text: "DefaultBadge"
}') or {
		panic(err)
	}
	node := parse_vml_file(os.join_path(dir, 'main.vml')) or { panic(err) }
	assert node.children.len == 2
	outer := node.children[0]
	assert outer.tag == 'Rectangle'
	assert outer.id == 'outer_card'
	assert outer.children.len == 4
	assert outer.children[0].tag == 'Card'
	assert outer.children[1].tag == 'Badge'
	assert outer.children[1].prop('text') == 'BodyLiteral'
	assert outer.children[2].tag == 'Label'
	assert outer.children[2].prop('text') == 'New'
	assert outer.children[3].tag == 'Rectangle'
	assert outer.children[3].id == 'inner_card'
	// The earlier `text: "New"` override must not leak into the shared template.
	assert node.children[1].prop('text') == 'DefaultBadge'
}

fn test_parse_vml_file_enforces_utf8_size_depth_and_node_bounds() {
	dir := vml_import_test_dir('bounds')
	defer {
		os.rmdir_all(dir) or {}
	}
	// Invalid UTF-8 bytes inside a string literal are rejected before tokenizing.
	bad_utf8 := os.join_path(dir, 'bad_utf8.vml')
	mut bad_bytes := 'Screen { Label { text: "'.bytes()
	bad_bytes << [u8(0xff), 0xfe]
	bad_bytes << '" } }'.bytes()
	os.write_file_array(bad_utf8, bad_bytes) or { panic(err) }
	if _ := parse_vml_file(bad_utf8) {
		assert false, 'invalid UTF-8 VML file must be rejected'
	} else {
		assert err.msg().contains('not valid UTF-8')
	}

	// File byte limit is enforced before parsing and independently inside the read loop,
	// while exact-size files pass both checks.
	sized := os.join_path(dir, 'sized.vml')
	sized_body := 'Screen { Label { text: "hello world" } }'
	os.write_file(sized, sized_body) or { panic(err) }
	if _ := parse_vml_file_with_limits(sized, VmlImportLimits{
		max_file_bytes: sized_body.len - 1
	}) {
		assert false, 'VML file exceeding byte limit must be rejected'
	}
	ok_size := parse_vml_file_with_limits(sized, VmlImportLimits{
		max_file_bytes: sized_body.len
	}) or { panic(err) }
	assert ok_size.children[0].prop('text') == 'hello world'
	if _ := parse_vml_file_with_limits(sized, VmlImportLimits{ max_file_bytes: -1 }) {
		assert false, 'a negative byte limit must reject every file'
	} else {
		assert err.msg().contains('byte limit')
	}

	mut raw_over := os.open_file(sized, 'rb') or { panic(err) }
	if _ := read_bounded_vml_fd(raw_over.fd, sized, sized_body.len - 1, 0) {
		raw_over.close()
		assert false, 'bounded fd reader must reject overflow independently of stat'
	} else {
		assert err.msg().contains('byte limit')
	}
	raw_over.close()
	mut raw_exact := os.open_file(sized, 'rb') or { panic(err) }
	exact_text := read_bounded_vml_fd(raw_exact.fd, sized, sized_body.len, 0) or { panic(err) }
	raw_exact.close()
	assert exact_text == sized_body

	// Import depth limit is enforced.
	os.write_file(os.join_path(dir, 'd0.vml'), 'import D1
Screen { D1 {} }') or { panic(err) }
	os.write_file(os.join_path(dir, 'd1.vml'), 'module D1
import D2
Screen { D2 {} }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'd2.vml'), 'module D2
Label { text: "leaf" }') or {
		panic(err)
	}
	if _ := parse_vml_file_with_limits(os.join_path(dir, 'd0.vml'), VmlImportLimits{
		max_import_depth: 2
	}) {
		assert false, 'import chain exceeding max_import_depth must be rejected'
	}
	ok_depth := parse_vml_file_with_limits(os.join_path(dir, 'd0.vml'), VmlImportLimits{
		max_import_depth: 3
	}) or { panic(err) }
	assert ok_depth.children[0].children[0].tag == 'Label'

	// Nested fan-out expansion exceeding max_expanded_nodes is rejected.
	os.write_file(os.join_path(dir, 'blowup.vml'), 'import Step1
Screen { Step1 {} Step1 {} Step1 {} }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'step1.vml'), 'module Step1
import Step2
Rectangle { Step2 {} Step2 {} Step2 {} }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'step2.vml'), 'module Step2
Rectangle { Label { text: "a" } Label { text: "b" } }') or {
		panic(err)
	}
	// Each module expands once and every materialized node counts: step2 takes
	// 3, step1 takes 1 + 3 * 3, and blowup takes 1 + 3 * 10, so 44 is exact.
	blowup := os.join_path(dir, 'blowup.vml')
	if _ := parse_vml_file_with_limits(blowup, VmlImportLimits{ max_expanded_nodes: 43 }) {
		assert false, 'expansion exceeding max_expanded_nodes must be rejected'
	} else {
		assert err.msg().contains('exceeded 43 nodes')
	}
	ok_nodes := parse_vml_file_with_limits(blowup, VmlImportLimits{ max_expanded_nodes: 44 }) or {
		panic(err)
	}
	assert ok_nodes.children.len == 3

	// Malformed dotted import names (empty segments) are rejected through parse_vml_file
	// even when a matching nested file exists on disk.
	nested_dir := os.join_path(dir, 'a')
	os.mkdir_all(nested_dir) or { panic(err) }
	os.write_file(os.join_path(nested_dir, 'b.vml'), 'module a..b
Label { text: "nested" }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'bad_dot.vml'), 'import a..b
Screen { Label { text: "ok" } }') or {
		panic(err)
	}
	if _ := parse_vml_file(os.join_path(dir, 'bad_dot.vml')) {
		assert false, 'malformed dotted import name must be rejected'
	} else {
		assert err.msg().contains('invalid VML import name')
	}

	// Direct vml_import_path calls also reject separators and empty segments as defense in depth.
	sub := os.join_path(dir, 'sub')
	os.mkdir_all(sub) or { panic(err) }
	os.write_file(os.join_path(dir, 'secret.vml'), 'module Secret
Label { text: "outside" }') or {
		panic(err)
	}
	for bad_name in ['', '..', '../secret', 'A..B', '.Lead', 'Trail.', 'a/b', 'a\\b'] {
		if _ := vml_import_path(sub, bad_name) {
			assert false, 'invalid import name `${bad_name}` must be rejected'
		} else {
			assert err.msg().contains('invalid VML import name'), bad_name
		}
	}

	$if !windows {
		// Non-regular files (device nodes and FIFOs) are rejected on the opened descriptor
		// without blocking.
		dev_link := os.join_path(dir, 'null_mod.vml')
		os.symlink('/dev/null', dev_link) or { panic(err) }
		if _ := parse_vml_file(dev_link) {
			assert false, 'non-regular VML file must be rejected'
		} else {
			assert err.msg().contains('not a regular file')
		}
		if mkfifo_bin := os.find_abs_path_of_executable('mkfifo') {
			fifo_path := os.join_path(dir, 'pipe_mod.vml')
			mk := os.exec([mkfifo_bin, fifo_path])
			assert mk.exit_code == 0
			if _ := parse_vml_file(fifo_path) {
				assert false, 'FIFO VML file must be rejected without blocking'
			} else {
				assert err.msg().contains('not a regular file')
			}
		}
	}
}

fn test_parse_vml_file_caches_shared_diamond_imports_and_preserves_depth_limits() {
	dir := vml_import_test_dir('diamond_cache')
	defer {
		os.rmdir_all(dir) or {}
	}
	levels := 16
	os.write_file(os.join_path(dir, 'main.vml'), 'import A1
import B1
Screen {}') or {
		panic(err)
	}
	for i in 1 .. levels + 1 {
		for prefix in ['A', 'B'] {
			imports := if i < levels { 'import A${i + 1}\nimport B${i + 1}\n' } else { '' }
			os.write_file(os.join_path(dir, '${prefix.to_lower()}${i}.vml'), 'module ${prefix}${i}
${imports}Screen {}') or {
				panic(err)
			}
		}
	}
	diamond := parse_vml_file(os.join_path(dir, 'main.vml')) or { panic(err) }
	assert diamond.tag == 'Screen'

	// Caching must still enforce max_import_depth when a cached subtree is later
	// imported deeper in the stack (main -> Shallow -> Leaf fits depth 3, while
	// main -> Wrapper -> Shallow -> Leaf needs depth 4).
	os.write_file(os.join_path(dir, 'leaf.vml'), 'module Leaf
Label { text: "ok" }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'shallow.vml'), 'module Shallow
import Leaf
Screen { Leaf {} }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'wrapper.vml'), 'module Wrapper
import Shallow
Screen { Shallow {} }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'depth_entry.vml'), 'import Shallow
import Wrapper
Screen { Shallow {} Wrapper {} }') or {
		panic(err)
	}
	if _ := parse_vml_file_with_limits(os.join_path(dir, 'depth_entry.vml'), VmlImportLimits{
		max_import_depth: 3
	}) {
		assert false, 'cached subtree exceeding max_import_depth must be rejected'
	}
	ok_cached_depth := parse_vml_file_with_limits(os.join_path(dir, 'depth_entry.vml'),
		VmlImportLimits{
			max_import_depth: 4
		}) or { panic(err) }
	assert ok_cached_depth.children.len == 2

	// `MyCard` and `my_card` both resolve to the same my_card.vml path on
	// every file system (case-insensitive ones included), so the second
	// import is a cache hit that must still check its module name.
	os.write_file(os.join_path(dir, 'my_card.vml'), 'module MyCard
Label { text: "card" }') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'alias_entry.vml'), 'import MyCard
import my_card
Screen { MyCard {} }') or {
		panic(err)
	}
	if _ := parse_vml_file(os.join_path(dir, 'alias_entry.vml')) {
		assert false, 'a cached module must still match the expected module name'
	} else {
		assert err.msg().contains('declare `module my_card`')
	}
}
