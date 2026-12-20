module ui

import os
import time

struct VmlHotReloadTestModel {
pub mut:
	title string
	count int
}

// vml_hot_reload_test_dir creates a folder no earlier run can have left behind;
// os.mkdir fails when it already exists.
fn vml_hot_reload_test_dir(name string) string {
	dir := os.join_path(os.vtmp_dir(), 'ui_vml_hot_reload_${os.getpid()}_${time.sys_mono_now()}_${name}')
	os.mkdir(dir) or { panic(err) }
	return dir
}

fn vml_hot_reload_first_label_text(el Element) string {
	if el.kind == .label {
		return el.text
	}
	for child in el.children {
		found := vml_hot_reload_first_label_text(child)
		if found.len > 0 {
			return found
		}
	}
	return ''
}

// vml_hot_reload_same_tree reports whether two templates have the same tags, ids,
// paths, properties and children.
fn vml_hot_reload_same_tree(a &VNode, b &VNode) bool {
	if a.tag != b.tag || a.id != b.id || a.path != b.path || a.props != b.props
		|| a.children.len != b.children.len {
		return false
	}
	for index, child in a.children {
		if !vml_hot_reload_same_tree(child, b.children[index]) {
			return false
		}
	}
	return true
}

fn test_vml_hot_reload_interval_clamp_and_parse() {
	assert clamp_vml_hot_reload_interval_ms(-5) == vml_hot_reload_default_interval_ms
	assert clamp_vml_hot_reload_interval_ms(0) == vml_hot_reload_default_interval_ms
	assert clamp_vml_hot_reload_interval_ms(1) == vml_hot_reload_min_interval_ms
	assert clamp_vml_hot_reload_interval_ms(15) == vml_hot_reload_min_interval_ms
	assert clamp_vml_hot_reload_interval_ms(16) == 16
	assert clamp_vml_hot_reload_interval_ms(120) == 120
	assert clamp_vml_hot_reload_interval_ms(10_000) == 10_000
	assert clamp_vml_hot_reload_interval_ms(99_999) == vml_hot_reload_max_interval_ms

	assert parse_vml_hot_reload_interval_ms('') == vml_hot_reload_default_interval_ms
	assert parse_vml_hot_reload_interval_ms('   ') == vml_hot_reload_default_interval_ms
	assert parse_vml_hot_reload_interval_ms('-50') == vml_hot_reload_default_interval_ms
	assert parse_vml_hot_reload_interval_ms('50ms') == vml_hot_reload_default_interval_ms
	assert parse_vml_hot_reload_interval_ms('abc') == vml_hot_reload_default_interval_ms
	assert parse_vml_hot_reload_interval_ms('0') == vml_hot_reload_default_interval_ms
	assert parse_vml_hot_reload_interval_ms(' 5 ') == vml_hot_reload_min_interval_ms
	assert parse_vml_hot_reload_interval_ms(' 250 ') == 250
	assert parse_vml_hot_reload_interval_ms('999999999999999999999999') == vml_hot_reload_max_interval_ms
}

fn test_vml_hot_reload_root_edit_and_same_size_same_mtime_hash_detection() {
	dir := vml_hot_reload_test_dir('root_hash')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Alpha" }\n}\n') or { panic(err) }

	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{
		interval_ms: 4
	}) or { panic(err) }
	assert reloader.interval_ms() == vml_hot_reload_min_interval_ms
	assert reloader.reload_count() == 0
	assert reloader.watched_files().len == 1

	frame := rect(0, 0, 400, 300)
	el1 := reloader.build(frame) or { panic(err) }
	assert vml_hot_reload_first_label_text(el1) == 'Alpha'

	unchanged := reloader.poll()
	assert unchanged.status == .unchanged
	assert unchanged.changed_files.len == 0
	assert reloader.reload_count() == 0

	// An edit of equal length and equal modification time must still reload.
	before := os.file_last_mod_unix(main_path)
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Bravo" }\n}\n') or { panic(err) }
	os.utime(main_path, before, before) or { panic(err) }
	assert os.file_last_mod_unix(main_path) == before
	reloaded := reloader.poll()
	assert reloaded.status == .reloaded
	assert reloaded.changed_files == [os.abs_path(main_path)]
	assert reloaded.reload_count == 1
	assert reloader.reload_count() == 1
	assert reloader.last_error() == ''

	el2 := reloader.build(frame) or { panic(err) }
	assert vml_hot_reload_first_label_text(el2) == 'Bravo'
}

fn test_vml_hot_reload_transitive_imports_and_watch_set_updates() {
	dir := vml_hot_reload_test_dir('transitive')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	header_path := os.join_path(dir, 'header_bar.vml')
	badge_path := os.join_path(dir, 'status_badge.vml')
	footer_path := os.join_path(dir, 'footer_bar.vml')

	os.write_file(badge_path, 'module StatusBadge\n\nLabel { text: "Ready" }\n') or { panic(err) }
	os.write_file(header_path, 'module HeaderBar\nimport StatusBadge\n\nColumn {\n\tStatusBadge {}\n}\n') or {
		panic(err)
	}
	os.write_file(main_path, 'import HeaderBar\n\nScreen {\n\tHeaderBar {}\n}\n') or { panic(err) }

	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{}) or { panic(err) }
	assert reloader.watched_files().len == 3
	frame := rect(0, 0, 400, 300)
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Ready'

	// Editing the second-hop imported file triggers reload.
	os.write_file(badge_path, 'module StatusBadge\n\nLabel { text: "Live!" }\n') or { panic(err) }
	p1 := reloader.poll()
	assert p1.status == .reloaded
	assert p1.changed_files == [os.abs_path(badge_path)]
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Live!'

	// Adding a new import expands the watched set; removing it shrinks it back.
	os.write_file(footer_path, 'module FooterBar\n\nLabel { text: "Foot" }\n') or { panic(err) }
	os.write_file(main_path, 'import HeaderBar\nimport FooterBar\n\nScreen {\n\tHeaderBar {}\n\tFooterBar {}\n}\n') or {
		panic(err)
	}
	p2 := reloader.poll()
	assert p2.status == .reloaded
	assert reloader.watched_files().len == 4
	assert os.abs_path(footer_path) in reloader.watched_files()

	os.write_file(main_path, 'Screen {\n\tLabel { text: "Solo" }\n}\n') or { panic(err) }
	p3 := reloader.poll()
	assert p3.status == .reloaded
	assert reloader.watched_files() == [os.abs_path(main_path)]
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Solo'
}

fn test_vml_hot_reload_retains_last_good_on_error_dedupes_and_recovers_on_undo() {
	dir := vml_hot_reload_test_dir('error_recovery')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	child_path := os.join_path(dir, 'child_part.vml')
	good_main := 'import ChildPart\n\nScreen {\n\tChildPart {}\n}\n'
	good_child := 'module ChildPart\n\nLabel { text: "Good" }\n'
	os.write_file(child_path, good_child) or { panic(err) }
	os.write_file(main_path, good_main) or { panic(err) }

	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{}) or { panic(err) }
	frame := rect(0, 0, 400, 300)
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Good'

	// Introduce a syntax error mid-save.
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Broken"\n') or { panic(err) }
	fail1 := reloader.poll()
	assert fail1.status == .failed
	assert fail1.error.len > 0
	assert reloader.error_count() == 1
	assert reloader.last_error().len > 0
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Good'

	// Polling again while broken bytes are unchanged must not spam .failed.
	quiet := reloader.poll()
	assert quiet.status == .unchanged
	assert quiet.error.len > 0
	assert reloader.error_count() == 1

	// Undoing back to the exact original pre-error bytes must recover cleanly.
	os.write_file(main_path, good_main) or { panic(err) }
	rec1 := reloader.poll()
	assert rec1.status == .reloaded
	assert rec1.error == ''
	assert reloader.last_error() == ''
	assert reloader.reload_count() == 1

	// Deleting a watched import fails cleanly, deduplicates, and recovers on restore.
	os.rm(child_path) or { panic(err) }
	del_fail := reloader.poll()
	assert del_fail.status == .failed
	assert reloader.error_count() == 2
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Good'
	quiet2 := reloader.poll()
	assert quiet2.status == .unchanged

	os.write_file(child_path, 'module ChildPart\n\nLabel { text: "Restored" }\n') or { panic(err) }
	rec2 := reloader.poll()
	assert rec2.status == .reloaded
	assert reloader.last_error() == ''
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Restored'
}

fn test_vml_hot_reload_model_validation_retains_last_good() {
	dir := vml_hot_reload_test_dir('model_validation')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	os.write_file(main_path, 'Screen {\n\tLabel { text: app.title }\n}\n') or { panic(err) }

	model := VmlHotReloadTestModel{
		title: 'Hello'
		count: 7
	}
	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{}) or { panic(err) }
	frame := rect(0, 0, 400, 300)
	assert vml_hot_reload_first_label_text(reloader.build_model(model, frame) or { panic(err) }) == 'Hello'

	// Valid VML syntax but invalid model binding must be rejected before swapping.
	os.write_file(main_path, 'Screen {\n\tLabel { text: app.missing_field }\n}\n') or { panic(err) }
	bad := reloader.poll_for_model(model)
	assert bad.status == .failed
	assert bad.error.len > 0
	assert vml_hot_reload_first_label_text(reloader.build_model(model, frame) or { panic(err) }) == 'Hello'

	// Every field exists here, so only evaluating the template finds these two.
	os.write_file(main_path, 'Screen {\n\tLabel { id: twice text: "a" }\n\tLabel { id: twice text: "b" }\n}\n') or {
		panic(err)
	}
	twice := reloader.poll_for_model(model)
	assert twice.status == .failed
	assert twice.error.contains('duplicate element id')
	os.write_file(main_path, 'Screen {\n\tScroll { scroll_mode: sideways }\n}\n') or { panic(err) }
	sideways := reloader.poll_for_model(model)
	assert sideways.status == .failed
	assert sideways.error.contains('sideways')
	assert vml_hot_reload_first_label_text(reloader.build_model(model, frame) or { panic(err) }) == 'Hello'

	// Fixing the template swaps cleanly.
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Count: \${app.count}" }\n}\n') or {
		panic(err)
	}
	good := reloader.poll_for_model(model)
	assert good.status == .reloaded
	assert vml_hot_reload_first_label_text(reloader.build_model(model, frame) or { panic(err) }) == 'Count: 7'

	// A binding error in a newly imported file is fixed by saving that file alone.
	title_path := os.join_path(dir, 'title_bar.vml')
	os.write_file(title_path, 'module TitleBar\n\nLabel { text: app.missing_field }\n') or {
		panic(err)
	}
	os.write_file(main_path, 'import TitleBar\n\nScreen {\n\tTitleBar {}\n}\n') or { panic(err) }
	bad_import := reloader.poll_for_model(model)
	assert bad_import.status == .failed
	quiet := reloader.poll_for_model(model)
	assert quiet.status == .unchanged
	os.write_file(title_path, 'module TitleBar\n\nLabel { text: app.title }\n') or { panic(err) }
	fixed := reloader.poll_for_model(model)
	assert fixed.status == .reloaded
	assert fixed.changed_files == [os.abs_path(title_path)]
	assert vml_hot_reload_first_label_text(reloader.build_model(model, frame) or { panic(err) }) == 'Hello'
}

fn test_vml_hot_reload_failed_reload_watches_files_only_the_edit_imports() {
	dir := vml_hot_reload_test_dir('new_imports')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	side_path := os.join_path(dir, 'side_panel.vml')
	note_path := os.join_path(dir, 'footer_note.vml')
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Main" }\n}\n') or { panic(err) }
	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{
		max_file_bytes: 120
	}) or { panic(err) }
	frame := rect(0, 0, 400, 300)

	// The newly imported file exists but cannot be read within the byte limit.
	long_text := 'x'.repeat(120)
	os.write_file(side_path, 'module SidePanel\n\nLabel { text: "${long_text}" }\n') or { panic(err) }
	os.write_file(main_path, 'import SidePanel\n\nScreen {\n\tSidePanel {}\n}\n') or { panic(err) }
	too_big := reloader.poll()
	assert too_big.status == .failed
	assert too_big.error.contains('byte limit')
	quiet_big := reloader.poll()
	assert quiet_big.status == .unchanged

	// Saving only that file retries, and a parse error there is reported once.
	os.write_file(side_path, 'module SidePanel\n\nLabel { text: "Side"\n') or { panic(err) }
	broken := reloader.poll()
	assert broken.status == .failed
	assert broken.changed_files == [os.abs_path(side_path)]
	assert reloader.error_count() == 2
	quiet_broken := reloader.poll()
	assert quiet_broken.status == .unchanged

	os.write_file(side_path, 'module SidePanel\n\nLabel { text: "Side" }\n') or { panic(err) }
	fixed := reloader.poll()
	assert fixed.status == .reloaded
	assert fixed.changed_files == [os.abs_path(side_path)]
	assert reloader.watched_files() == [os.abs_path(main_path), os.abs_path(side_path)]
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Side'

	// An import written before its file exists reloads once the file is created.
	os.write_file(main_path, 'import FooterNote\n\nScreen {\n\tFooterNote {}\n}\n') or {
		panic(err)
	}
	missing := reloader.poll()
	assert missing.status == .failed
	assert missing.error.contains('could not find VML import')
	quiet_missing := reloader.poll()
	assert quiet_missing.status == .unchanged
	os.write_file(note_path, 'module FooterNote\n\nLabel { text: "Note" }\n') or { panic(err) }
	created := reloader.poll()
	assert created.status == .reloaded
	assert created.changed_files == [os.abs_path(note_path)]
	assert reloader.watched_files() == [os.abs_path(note_path), os.abs_path(main_path)]
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Note'
	assert reloader.error_count() == 3
	assert reloader.reload_count() == 2
}

fn test_vml_hot_reload_template_matches_parse_vml_file() {
	dir := vml_hot_reload_test_dir('same_tree')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	card_path := os.join_path(dir, 'info_card.vml')
	tag_path := os.join_path(dir, 'tag_line.vml')
	os.write_file(tag_path, 'module TagLine\n\nLabel { text: "Tag" }\n') or { panic(err) }
	os.write_file(card_path, 'module InfoCard\nimport TagLine\n\nColumn {\n\tspacing: 4\n\tTagLine {}\n}\n') or {
		panic(err)
	}
	// TagLine is imported twice, and InfoCard gets an id, a property and a child.
	os.write_file(main_path, 'import InfoCard\nimport TagLine\n\nScreen {\n\tInfoCard { id: card spacing: 9 TagLine { text: "Passed" } }\n\tTagLine {}\n}\n') or {
		panic(err)
	}
	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{}) or { panic(err) }
	loaded := parse_vml_file(main_path) or { panic(err) }
	assert vml_hot_reload_same_tree(reloader.template(), loaded)
	card := reloader.template().children[0]
	assert card.id == 'card'
	assert card.prop('spacing') == '9'
	assert card.children.len == 2
	assert card.children[1].path == '0.0.1'

	// A file that is imported twice is watched by its contents all the same.
	os.write_file(tag_path, 'module TagLine\n\nLabel { text: "Two" }\n') or { panic(err) }
	twice := reloader.poll()
	assert twice.status == .reloaded
	assert twice.changed_files == [os.abs_path(tag_path)]
	good := parse_vml_file(main_path) or { panic(err) }
	assert vml_hot_reload_same_tree(reloader.template(), good)
	assert !vml_hot_reload_same_tree(loaded, good)

	// An imported file has to declare the module it is imported as.
	os.write_file(card_path, 'module OtherCard\n\nColumn {}\n') or { panic(err) }
	misnamed := reloader.poll()
	assert misnamed.status == .failed
	assert misnamed.error.contains('to declare `module InfoCard`')
	mut parse_err := ''
	parse_vml_file(main_path) or { parse_err = err.msg() }
	assert misnamed.error == parse_err
	assert vml_hot_reload_same_tree(reloader.template(), good)

	// The name is checked before the imports of that file are looked up, and for a
	// second import of a file that is already loaded.
	os.write_file(card_path, 'module OtherCard\nimport NoSuchPart\n\nColumn {}\n') or { panic(err) }
	before_imports := reloader.poll()
	assert before_imports.status == .failed
	parse_vml_file(main_path) or { parse_err = err.msg() }
	assert before_imports.error == parse_err
	os.write_file(main_path, 'import TagLine\nimport tag_line\n\nScreen {}\n') or { panic(err) }
	second_name := reloader.poll()
	assert second_name.status == .failed
	assert second_name.error.contains('to declare `module tag_line`')
	parse_vml_file(main_path) or { parse_err = err.msg() }
	assert second_name.error == parse_err
}

fn test_vml_hot_reload_refuses_a_component_that_contains_itself() {
	dir := vml_hot_reload_test_dir('own_tag')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	card_path := os.join_path(dir, 'card.vml')
	good_card := 'module Card\n\nColumn { Label { text: "Good" } }\n'
	os.write_file(card_path, good_card) or { panic(err) }
	os.write_file(os.join_path(dir, 'pane.vml'), 'module Pane\n\nColumn { Row { Card {} } }\n') or {
		panic(err)
	}
	os.write_file(main_path, 'import Card\nimport Pane\n\nScreen {\n\tCard {}\n}\n') or { panic(err) }
	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{}) or { panic(err) }

	// Expanding either of these bodies would never end.
	os.write_file(card_path, 'module Card\n\nColumn { Card {} }\n') or { panic(err) }
	itself := reloader.poll()
	assert itself.status == .failed
	assert itself.error.contains('contains itself (Card -> Card)')
	os.write_file(card_path, 'module Card\n\nColumn { Pane {} }\n') or { panic(err) }
	through := reloader.poll()
	assert through.status == .failed
	assert through.error.contains('contains itself (Card -> Pane -> Card)')
	frame := rect(0, 0, 400, 300)
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Good'

	// A component inside another use of it ends, and so does one nobody uses.
	os.write_file(card_path, good_card) or { panic(err) }
	os.write_file(main_path, 'import Card\n\nScreen {\n\tCard { Card {} }\n}\n') or { panic(err) }
	nested := reloader.poll()
	assert nested.status == .reloaded
	nested_tree := parse_vml_file(main_path) or { panic(err) }
	assert vml_hot_reload_same_tree(reloader.template(), nested_tree)
	os.write_file(card_path, 'module Card\n\nColumn { Card {} }\n') or { panic(err) }
	os.write_file(main_path, 'import Card\n\nScreen {\n\tLabel { text: "Unused" }\n}\n') or {
		panic(err)
	}
	unused := reloader.poll()
	assert unused.status == .reloaded
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Unused'
}

fn test_vml_hot_reload_limits_the_work_of_an_expansion() {
	dir := vml_hot_reload_test_dir('expanded')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.abs_path(os.join_path(dir, 'main.vml'))
	os.write_file(os.join_path(dir, 'twin.vml'), 'module Twin\n\nRow { Label {} Label {} }\n') or {
		panic(err)
	}
	// Expanding twin.vml copies its 2 labels once. In main.vml the 2 uses of Twin
	// each copy a row with 2 labels and then the labels again, and the label in a
	// column is copied with the column and again by itself: 2 + 2 * 5 + 1 + 2.
	os.write_file(main_path, 'import Twin\n\nScreen { Twin {} Twin {} Column { Label {} } }\n') or {
		panic(err)
	}
	for limit, fits in {
		15: true
		14: false
	} {
		mut graph := VmlHotReloadGraph{
			max_file_bytes:    1000
			max_import_depth:  2
			max_watched_files: 2
			max_node_copies:   limit
		}
		mut msg := ''
		graph.load_root(main_path) or { msg = err.msg() }
		assert (msg == '') == fits
		assert fits || msg.contains('more than 14 node copies')
	}
}

fn test_vml_hot_reload_follows_import_lookup_order() {
	dir := vml_hot_reload_test_dir('lookup_order')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	snake_path := os.join_path(dir, 'part_view.vml')
	camel_path := os.join_path(dir, 'PartView.vml')
	frame := rect(0, 0, 400, 300)
	os.write_file(snake_path, 'module PartView\n\nLabel { text: "Snake" }\n') or { panic(err) }
	os.write_file(main_path, 'import PartView\n\nScreen {\n\tPartView {}\n}\n') or { panic(err) }
	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{
		max_file_bytes: 80
	}) or { panic(err) }
	assert reloader.watched_files() == [os.abs_path(main_path), os.abs_path(snake_path)]
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Snake'

	// A folder at the preferred path is passed over, as parse_vml_file does.
	os.mkdir(camel_path) or { panic(err) }
	folder := reloader.poll()
	assert folder.status == .unchanged
	os.rmdir(camel_path) or { panic(err) }

	// PartView.vml comes before part_view.vml, so creating it changes the import.
	os.write_file(camel_path, 'module PartView\n\nLabel { text: "Camel" }\n') or { panic(err) }
	created := reloader.poll()
	assert created.status == .reloaded
	assert created.changed_files == [os.abs_path(camel_path)]
	assert reloader.watched_files() == [os.abs_path(camel_path), os.abs_path(main_path)]
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Camel'

	// An oversized file there is refused, and removing it falls back again.
	os.write_file(camel_path, 'x'.repeat(81)) or { panic(err) }
	too_big := reloader.poll()
	assert too_big.status == .failed
	assert too_big.error.contains('byte limit')
	os.rm(camel_path) or { panic(err) }
	removed := reloader.poll()
	assert removed.status == .reloaded
	assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Snake'
}

fn test_vml_hot_reload_reports_each_new_refusal() {
	dir := vml_hot_reload_test_dir('refusals')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	note_path := os.join_path(dir, 'side_note.vml')
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Main" }\n}\n') or { panic(err) }
	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{
		max_file_bytes: 60
	}) or { panic(err) }
	os.write_file(main_path, 'import SideNote\n\nScreen {\n\tSideNote {}\n}\n') or { panic(err) }
	missing := reloader.poll()
	assert missing.status == .failed
	assert missing.error.contains('could not find VML import')

	// The file now exists but cannot be used, which is another error to report.
	os.write_file(note_path, 'x'.repeat(61)) or { panic(err) }
	too_big := reloader.poll()
	assert too_big.status == .failed
	assert too_big.error.contains('byte limit')
	os.write_file(note_path, 'y'.repeat(62)) or { panic(err) }
	still_too_big := reloader.poll()
	assert still_too_big.status == .unchanged

	os.write_file_array(note_path, [u8(0xff), 0xfe, 0x80]) or { panic(err) }
	not_utf8 := reloader.poll()
	assert not_utf8.status == .failed
	assert not_utf8.error.contains('UTF-8')

	$if !windows {
		// Neither a device nor a FIFO is read, and opening the FIFO does not wait
		// for a writer. Both give the same refusal, which is reported once.
		os.rm(note_path) or { panic(err) }
		os.symlink('/dev/null', note_path) or { panic(err) }
		device := reloader.poll()
		assert device.status == .failed
		assert device.error.contains('side_note.vml` is not a regular file')
		os.rm(note_path) or { panic(err) }
		made := os.exec(['mkfifo', note_path])
		assert made.exit_code == 0
		fifo := reloader.poll()
		assert fifo.status == .unchanged
		assert fifo.error.contains('side_note.vml` is not a regular file')
	}

	// Deleting the root file is an error like any other.
	os.rm(main_path) or { panic(err) }
	no_root := reloader.poll()
	assert no_root.status == .failed
	assert no_root.error.contains('is missing')
	assert vml_hot_reload_first_label_text(reloader.build(rect(0, 0, 400, 300)) or { panic(err) }) == 'Main'
}

fn test_vml_hot_reload_follows_symlinks() {
	$if !windows {
		dir := vml_hot_reload_test_dir('symlinks')
		defer {
			os.rmdir_all(dir) or {}
		}
		first_path := os.join_path(dir, 'first.vml')
		second_path := os.join_path(dir, 'second.vml')
		link_path := os.join_path(dir, 'link.vml')
		os.write_file(first_path, 'Screen {\n\tLabel { text: "First" }\n}\n') or { panic(err) }
		os.write_file(second_path, 'Screen {\n\tLabel { text: "Second" }\n}\n') or { panic(err) }
		os.symlink(first_path, link_path) or { panic(err) }
		frame := rect(0, 0, 400, 300)
		mut reloader := new_vml_hot_reloader(link_path, VmlHotReloadConfig{}) or { panic(err) }
		assert reloader.watched_files() == [os.abs_path(link_path)]
		assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'First'

		// Both an edit of the target and a link to another file are seen.
		os.write_file(first_path, 'Screen {\n\tLabel { text: "Edited" }\n}\n') or { panic(err) }
		edited := reloader.poll()
		assert edited.status == .reloaded
		assert edited.changed_files == [os.abs_path(link_path)]
		assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Edited'
		os.rm(link_path) or { panic(err) }
		os.symlink(second_path, link_path) or { panic(err) }
		moved := reloader.poll()
		assert moved.status == .reloaded
		assert vml_hot_reload_first_label_text(reloader.build(frame) or { panic(err) }) == 'Second'

		// A link to nothing is a missing file, which is reported once.
		os.rm(second_path) or { panic(err) }
		dangling := reloader.poll()
		assert dangling.status == .failed
		assert dangling.error.contains('is missing')
		os.rm(link_path) or { panic(err) }
		removed := reloader.poll()
		assert removed.status == .unchanged
	}
}

fn test_vml_hot_reload_reads_each_path_once_per_poll() {
	dir := vml_hot_reload_test_dir('one_read')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.abs_path(os.join_path(dir, 'main.vml'))
	first := 'Screen {}\n'
	os.write_file(main_path, first) or { panic(err) }
	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{
		max_file_bytes: 64
	}) or { panic(err) }

	// A save that lands after the scan must not reach the template.
	os.write_file(main_path, 'Row {}\n') or { panic(err) }
	mut graph, changed := reloader.scan()
	assert changed == [main_path]
	seen := graph.look(main_path)
	assert seen.source == 'Row {}\n'
	os.write_file(main_path, 'Column {}' + ' '.repeat(64)) or { panic(err) }
	template := graph.load_root(main_path) or { panic(err) }
	assert template.tag == 'Row'
	assert graph.stamps[main_path] == seen.stamp
	too_big := reloader.poll()
	assert too_big.status == .failed
	assert too_big.error.contains('byte limit')
}

fn test_vml_hot_reload_limit_failures_ignore_files_that_were_not_loaded() {
	dir := vml_hot_reload_test_dir('limit_failures')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	panel_path := os.join_path(dir, 'side_panel.vml')
	for config in [VmlHotReloadConfig{
		max_watched_files: 1
	}, VmlHotReloadConfig{
		max_import_depth: 1
	}] {
		os.write_file(main_path, 'Screen {}\n') or { panic(err) }
		os.write_file(panel_path, 'module SidePanel\n\nLabel {}\n') or { panic(err) }
		mut reloader := new_vml_hot_reloader(main_path, config) or { panic(err) }
		os.write_file(main_path, 'import SidePanel\n\nScreen { SidePanel {} }\n') or { panic(err) }
		over := reloader.poll()
		assert over.status == .failed
		assert over.error.contains('exceeded')

		// Nothing in side_panel.vml can lift the limit, but removing it changes the error.
		os.write_file(panel_path, 'module SidePanel\n\nColumn {}\n') or { panic(err) }
		edited := reloader.poll()
		assert edited.status == .unchanged
		os.rm(panel_path) or { panic(err) }
		removed := reloader.poll()
		assert removed.status == .failed
		assert removed.changed_files == [os.abs_path(panel_path)]
		assert removed.error.contains('could not find VML import')
	}
}

fn test_vml_hot_reload_import_depth_holds_on_every_chain() {
	dir := vml_hot_reload_test_dir('depth_order')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	os.write_file(os.join_path(dir, 'leaf_part.vml'), 'module LeafPart\n\nLabel { text: "x" }\n') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'shared_part.vml'), 'module SharedPart\nimport LeafPart\n\nColumn { LeafPart {} }\n') or {
		panic(err)
	}
	os.write_file(os.join_path(dir, 'chain_part.vml'), 'module ChainPart\nimport SharedPart\n\nColumn { SharedPart {} }\n') or {
		panic(err)
	}
	// SharedPart is reached directly and through ChainPart, which makes the
	// longest chain 4 files whichever import comes first.
	for imports in ['import ChainPart\nimport SharedPart', 'import SharedPart\nimport ChainPart'] {
		os.write_file(main_path, '${imports}\n\nScreen { SharedPart {} ChainPart {} }\n') or {
			panic(err)
		}
		mut depth_err := ''
		new_vml_hot_reloader(main_path, VmlHotReloadConfig{ max_import_depth: 3 }) or {
			depth_err = err.msg()
		}
		assert depth_err.contains('depth exceeded 3')
		// The 4 files fit a depth and a file limit of 4: SharedPart counts once.
		fits := new_vml_hot_reloader(main_path, VmlHotReloadConfig{
			max_import_depth:  4
			max_watched_files: 4
		}) or { panic(err) }
		assert fits.watched_files().len == 4
	}
}

fn test_vml_hot_reload_bounds_and_safety_refusals() {
	dir := vml_hot_reload_test_dir('bounds')
	defer {
		os.rmdir_all(dir) or {}
	}

	// Zero-value struct must fail cleanly instead of panicking.
	mut zero := VmlHotReloader{}
	zero_poll := zero.poll()
	assert zero_poll.status == .failed
	mut zero_err := ''
	zero.build(rect(0, 0, 100, 100)) or { zero_err = err.msg() }
	assert zero_err.contains('no loaded template')

	// Empty path and directory path refused.
	mut empty_err := ''
	new_vml_hot_reloader('   ', VmlHotReloadConfig{}) or { empty_err = err.msg() }
	assert empty_err.contains('empty')
	mut dir_err := ''
	new_vml_hot_reloader(dir, VmlHotReloadConfig{}) or { dir_err = err.msg() }
	assert dir_err.contains('not a regular file')

	// A file of exactly max_file_bytes loads; one byte over is refused.
	big_path := os.join_path(dir, 'big.vml')
	big_src := 'Screen {\n\tLabel { text: "Too large for limit" }\n}\n'
	os.write_file(big_path, big_src) or { panic(err) }
	exact := new_vml_hot_reloader(big_path, VmlHotReloadConfig{ max_file_bytes: big_src.len }) or {
		panic(err)
	}
	assert exact.watched_files() == [os.abs_path(big_path)]
	mut big_err := ''
	new_vml_hot_reloader(big_path, VmlHotReloadConfig{ max_file_bytes: big_src.len - 1 }) or {
		big_err = err.msg()
	}
	assert big_err.contains('byte limit')

	// Invalid UTF-8 bytes refused.
	bad_utf8 := os.join_path(dir, 'bad_utf8.vml')
	os.write_file_array(bad_utf8, [u8(0xff), 0xfe, 0x80]) or { panic(err) }
	mut utf8_err := ''
	new_vml_hot_reloader(bad_utf8, VmlHotReloadConfig{}) or { utf8_err = err.msg() }
	assert utf8_err.contains('UTF-8')

	// Cyclic import refused.
	cyc_a := os.join_path(dir, 'cyc_a.vml')
	cyc_b := os.join_path(dir, 'cyc_b.vml')
	os.write_file(cyc_a, 'module CycA\nimport CycB\nScreen { CycB {} }\n') or { panic(err) }
	os.write_file(cyc_b, 'module CycB\nimport CycA\nScreen { CycA {} }\n') or { panic(err) }
	mut cyc_err := ''
	new_vml_hot_reloader(cyc_a, VmlHotReloadConfig{}) or { cyc_err = err.msg() }
	assert cyc_err.contains('cyclic')
	cycle := [os.abs_path(cyc_a), os.abs_path(cyc_b), os.abs_path(cyc_a)]
	assert cyc_err == 'cyclic VML import: ' + cycle.join(' -> ')

	// Depth limit enforced.
	d0 := os.join_path(dir, 'd0.vml')
	d1 := os.join_path(dir, 'd1.vml')
	d2 := os.join_path(dir, 'd2.vml')
	os.write_file(d2, 'module D2\nLabel { text: "Leaf" }\n') or { panic(err) }
	os.write_file(d1, 'module D1\nimport D2\nColumn { D2 {} }\n') or { panic(err) }
	os.write_file(d0, 'import D1\nScreen { D1 {} }\n') or { panic(err) }
	// Three files in a chain fit a depth and file limit of exactly 3.
	at_limit := new_vml_hot_reloader(d0, VmlHotReloadConfig{
		max_import_depth:  3
		max_watched_files: 3
	}) or { panic(err) }
	assert at_limit.watched_files().len == 3
	// Zero and negative settings fall back to the defaults instead of refusing.
	fallback := new_vml_hot_reloader(d0, VmlHotReloadConfig{
		interval_ms:       0
		max_file_bytes:    0
		max_import_depth:  0
		max_watched_files: -1
	}) or { panic(err) }
	assert fallback.watched_files().len == 3
	assert fallback.interval_ms() == vml_hot_reload_default_interval_ms
	mut depth_err := ''
	new_vml_hot_reloader(d0, VmlHotReloadConfig{ max_import_depth: 2 }) or { depth_err = err.msg() }
	assert depth_err.contains('depth exceeded')

	// Watched file limit enforced.
	mut files_err := ''
	new_vml_hot_reloader(d0, VmlHotReloadConfig{ max_watched_files: 2 }) or {
		files_err = err.msg()
	}
	assert files_err.contains('watched file limit')
}

fn test_vml_hot_reload_timer_handle_polls_and_stops() {
	dir := vml_hot_reload_test_dir('timer_handle')
	defer {
		os.rmdir_all(dir) or {}
	}
	main_path := os.join_path(dir, 'main.vml')
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Start" }\n}\n') or { panic(err) }

	mut reloader := new_vml_hot_reloader(main_path, VmlHotReloadConfig{
		interval_ms: 20
	}) or { panic(err) }

	mut events := []VmlHotReloadStatus{}
	mut events_ref := &events
	mut handle := start_vml_hot_reload(mut reloader, fn [mut events_ref] (ev VmlHotReloadPoll) {
		events_ref << ev.status
	})
	assert handle.is_active()

	// Edit file and drive due timers deterministically without wall-clock sleeps.
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Updated" }\n}\n') or { panic(err) }
	ran_first := run_due_timers(time.ticks() + 1000)
	assert ran_first
	assert events.len == 1
	assert events[0] == .reloaded
	assert reloader.reload_count() == 1

	// Each tick schedules the next one; an unchanged poll is not reported.
	ran_quiet := run_due_timers(time.ticks() + 1000)
	assert ran_quiet
	assert events.len == 1
	os.write_file(main_path, 'Screen {\n\tLabel { text: "Second" }\n}\n') or { panic(err) }
	ran_second := run_due_timers(time.ticks() + 1000)
	assert ran_second
	assert events.len == 2
	assert reloader.reload_count() == 2

	handle.stop()
	assert !handle.is_active()
	os.write_file(main_path, 'Screen {\n\tLabel { text: "AfterStop" }\n}\n') or { panic(err) }
	// stop() took the pending tick out of the timer table, so nothing is due.
	ran_stopped := run_due_timers(time.ticks() + 5000)
	assert !ran_stopped
	assert events.len == 2
	assert reloader.reload_count() == 2
}
