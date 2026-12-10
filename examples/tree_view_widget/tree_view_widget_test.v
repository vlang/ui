module main

import ui

fn test_tree_view_widget_demo_expands_and_selects_nodes() {
	mut app := ui.new_vml_app(tree_view_widget_vml_source, TreeViewWidgetDemo{}) or {
		panic(err)
	}
	initial := app.build(ui.rect(0, 0, tree_view_widget_width, tree_view_widget_height)) or {
		panic(err)
	}
	mut tree := initial.children[1].children[0]
	assert tree.children.len == 2
	app.handle(tree.children[0].children[0].action_id) or { panic(err) }
	assert app.state().docs_open

	expanded := app.build(ui.rect(0, 0, tree_view_widget_width, tree_view_widget_height)) or {
		panic(err)
	}
	tree = expanded.children[1].children[0]
	assert tree.children.len == 4
	app.handle(tree.children[2].children[1].action_id) or { panic(err) }
	assert app.state().selected == 'installation'

	selected := app.build(ui.rect(0, 0, tree_view_widget_width, tree_view_widget_height)) or {
		panic(err)
	}
	assert selected.children[1].children[0].children[2].children[1].accessibility_value == 'selected'
}
