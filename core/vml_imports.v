module ui

import encoding.utf8
import os

const vml_max_file_bytes = 4 * 1024 * 1024
const vml_max_import_depth = 64
const vml_max_expanded_nodes = 100_000

struct VmlImportLimits {
	max_file_bytes     int = vml_max_file_bytes
	max_import_depth   int = vml_max_import_depth
	max_expanded_nodes int = vml_max_expanded_nodes
}

struct VmlExpandBudget {
	max_nodes int
mut:
	nodes int
}

struct CachedVmlModule {
	module_name   string
	root          &VNode = unsafe { nil }
	subtree_depth int
}

fn (mut b VmlExpandBudget) take() ! {
	b.nodes++
	if b.nodes > b.max_nodes {
		return error('VML document expansion exceeded ${b.max_nodes} nodes')
	}
}

$if !windows {
	fn C.fstat(fd i32, buf &C.stat) i32
}

fn read_bounded_vml_fd(fd int, file_path string, max_bytes int, initial_cap int) !string {
	mut out := []u8{cap: if initial_cap > 0 { initial_cap } else { 0 }}
	for {
		remaining := max_bytes - out.len
		read_len := if remaining < 65535 { remaining + 1 } else { 65536 }
		chunk, n := os.fd_read(fd, read_len)
		if n < 0 {
			return error('could not read VML file `${file_path}`')
		}
		if n == 0 {
			break
		}
		out << chunk.bytes()
		if out.len > max_bytes {
			return error('VML file `${file_path}` exceeds ${max_bytes} byte limit')
		}
	}
	return out.bytestr()
}

fn read_vml_regular_file(file_path string, max_bytes int) !string {
	if max_bytes < 0 {
		return error('VML file `${file_path}` exceeds ${max_bytes} byte limit')
	}
	$if !windows {
		// O_NONBLOCK keeps the open from waiting on a FIFO with no writer;
		// child processes must not inherit the descriptor, and a terminal
		// must not become the controlling terminal before fstat refuses it.
		flags := C.O_RDONLY | C.O_NONBLOCK | C.O_CLOEXEC | C.O_NOCTTY
		fd := C.open(&char(file_path.str), flags, 0)
		if fd < 0 {
			return error('could not read VML file `${file_path}`: ${os.posix_get_error_msg(C.errno)}')
		}
		defer {
			os.fd_close(fd)
		}
		mut st := C.stat{}
		if unsafe { C.fstat(fd, &st) } != 0 {
			return error('could not read VML file `${file_path}`: ${os.posix_get_error_msg(C.errno)}')
		}
		if (u32(st.st_mode) & u32(C.S_IFMT)) != u32(C.S_IFREG) {
			return error('VML file `${file_path}` is not a regular file')
		}
		if st.st_size < 0 || u64(st.st_size) > u64(max_bytes) {
			return error('VML file `${file_path}` exceeds ${max_bytes} byte limit')
		}
		return read_bounded_vml_fd(fd, file_path, max_bytes, int(st.st_size))
	} $else {
		meta := os.stat(file_path) or {
			return error('could not read VML file `${file_path}`: ${err}')
		}
		if meta.get_filetype() != .regular {
			return error('VML file `${file_path}` is not a regular file')
		}
		if meta.size > u64(max_bytes) {
			return error('VML file `${file_path}` exceeds ${max_bytes} byte limit')
		}
		mut file := os.open_file(file_path, 'rb') or {
			return error('could not read VML file `${file_path}`: ${err}')
		}
		defer {
			file.close()
		}
		return read_bounded_vml_fd(file.fd, file_path, max_bytes, int(meta.size))
	}
}

// VmlDocument is the parsed file-level wrapper around a VML root. File-backed
// documents may declare one module name and import sibling modules before the
// root element.
struct VmlDocument {
	module_name string
	imports     []string
	root        &VNode = unsafe { nil }
}

// parse_document recognizes the optional module declaration and imports that
// precede a VML document's single root node. It lives beside the file importer
// so ordinary string-backed parse_vml keeps its existing parser contract.
fn (mut p Parser) parse_document() !VmlDocument {
	mut module_name := ''
	mut imports := []string{}
	for p.at().kind == .ident && (p.at().val == 'module' || p.at().val == 'import') {
		directive := p.eat(.ident)!
		name := p.eat(.ident)!
		if directive.val == 'module' {
			if module_name != '' {
				return error('duplicate module declaration at line ${directive.line}')
			}
			module_name = name.val
		} else {
			if name.val in imports {
				return error('duplicate VML import `${name.val}` at line ${directive.line}')
			}
			imports << name.val
		}
	}
	root := p.parse_node()!
	p.eat(.eof)!
	return VmlDocument{
		module_name: module_name
		imports:     imports
		root:        root
	}
}

// parse_vml_file parses a VML document and expands its imports. An import maps
// a module name to a sibling .vml file; CamelCase names use snake_case file
// names, so `import PrimaryScreen` loads `primary_screen.vml`. A module file
// must start with the matching `module PrimaryScreen` declaration.
pub fn parse_vml_file(path string) !&VNode {
	return parse_vml_file_with_limits(path, VmlImportLimits{})
}

fn parse_vml_file_with_limits(path string, limits VmlImportLimits) !&VNode {
	mut stack := []string{}
	mut budget := VmlExpandBudget{
		max_nodes: limits.max_expanded_nodes
	}
	mut cache := map[string]CachedVmlModule{}
	mut node, _ := parse_vml_file_with_stack(path, '', mut stack, limits, mut budget, mut
		cache)!
	assign_vml_paths(mut node, '0')
	return node
}

fn parse_vml_file_with_stack(path string, expected_module string, mut stack []string, limits VmlImportLimits, mut budget VmlExpandBudget, mut cache map[string]CachedVmlModule) !(&VNode, int) {
	file_path := os.abs_path(path)
	if file_path in stack {
		mut cycle := stack.clone()
		cycle << file_path
		return error('cyclic VML import: ${cycle.join(' -> ')}')
	}
	if stack.len >= limits.max_import_depth {
		return error('VML import depth exceeded (${limits.max_import_depth}) at `${file_path}`')
	}
	if cached := cache[file_path] {
		if stack.len + cached.subtree_depth > limits.max_import_depth {
			return error('VML import depth exceeded (${limits.max_import_depth}) at `${file_path}`')
		}
		if expected_module != '' && cached.module_name != expected_module {
			return error('VML import `${expected_module}` requires `${file_path}` to declare `module ${expected_module}`')
		}
		return cached.root, cached.subtree_depth
	}
	source := read_vml_regular_file(file_path, limits.max_file_bytes)!
	if !utf8.validate_str(source) {
		return error('VML file `${file_path}` is not valid UTF-8')
	}
	tokens := tokenize(source) or {
		return error('could not parse VML file `${file_path}`: ${err}')
	}
	mut parser := Parser{
		tokens: tokens
	}
	document := parser.parse_document() or {
		return error('could not parse VML file `${file_path}`: ${err}')
	}
	if expected_module != '' && document.module_name != expected_module {
		return error('VML import `${expected_module}` requires `${file_path}` to declare `module ${expected_module}`')
	}
	mut next_stack := stack.clone()
	next_stack << file_path
	mut components := map[string]&VNode{}
	mut max_child_depth := 0
	for import_name in document.imports {
		import_path := vml_import_path(os.dir(file_path), import_name)!
		component, child_depth := parse_vml_file_with_stack(import_path, import_name, mut
			next_stack, limits, mut budget, mut cache)!
		components[import_name] = component
		if child_depth > max_child_depth {
			max_child_depth = child_depth
		}
	}
	mut root := document.root
	budget.take()!
	expand_vml_imports(mut root, components, mut budget)!
	subtree_depth := max_child_depth + 1
	cache[file_path] = CachedVmlModule{
		module_name:   document.module_name
		root:          root
		subtree_depth: subtree_depth
	}
	return root, subtree_depth
}

fn check_vml_import_name(module_name string) ! {
	if module_name == '' || module_name.contains('/') || module_name.contains('\\')
		|| module_name.split('.').any(it.len == 0) {
		return error('invalid VML import name `${module_name}`')
	}
}

fn vml_import_path(directory string, module_name string) !string {
	check_vml_import_name(module_name)!
	mut candidates := [os.join_path(directory, '${module_name}.vml')]
	snake_name := vml_module_file_name(module_name)
	if snake_name != module_name {
		candidates << os.join_path(directory, '${snake_name}.vml')
	}
	for candidate in candidates {
		if os.is_file(candidate) {
			return candidate
		}
	}
	return error('could not find VML import `${module_name}` (looked for ${candidates.join(', ')})')
}

fn vml_module_file_name(module_name string) string {
	mut out := ''
	for index, character in module_name {
		character_text := [u8(character)].bytestr()
		if character >= `A` && character <= `Z` {
			if index > 0 {
				out += '_'
			}
			out += character_text.to_lower()
		} else if character == `.` {
			out += os.path_separator
		} else {
			out += character_text
		}
	}
	return out
}

fn expand_vml_imports(mut node VNode, components map[string]&VNode, mut budget VmlExpandBudget) ! {
	mut children := []&VNode{cap: node.children.len}
	for child in node.children {
		children << expand_vml_child(child, components, mut budget)!
	}
	node.children = children
}

fn expand_vml_child(child &VNode, components map[string]&VNode, mut budget VmlExpandBudget) !&VNode {
	if component := components[child.tag] {
		// Imported component bodies are already expanded in their own lexical
		// scope; only caller-supplied children expand in the caller's scope.
		mut replacement := clone_vml_import_node(component, mut budget)!
		for key, value in child.props {
			replacement.props[key] = value
			if expression := child.expressions[key] {
				replacement.expressions[key] = expression
			}
		}
		if child.id.len > 0 {
			replacement.id = child.id
		}
		for passed_child in child.children {
			replacement.children << expand_vml_child(passed_child, components, mut budget)!
		}
		return replacement
	}
	budget.take()!
	mut children := []&VNode{cap: child.children.len}
	for grandchild in child.children {
		children << expand_vml_child(grandchild, components, mut budget)!
	}
	return copy_vml_node(child, children)
}

fn clone_vml_import_node(node &VNode, mut budget VmlExpandBudget) !&VNode {
	budget.take()!
	mut children := []&VNode{cap: node.children.len}
	for child in node.children {
		children << clone_vml_import_node(child, mut budget)!
	}
	return copy_vml_node(node, children)
}

// copy_vml_node gives every expanded instance its own maps, so caller props
// applied to one instance never leak into the shared component template.
fn copy_vml_node(node &VNode, children []&VNode) &VNode {
	return &VNode{
		tag:            node.tag
		id:             node.id
		props:          node.props.clone()
		children:       children
		expressions:    node.expressions.clone()
		property_types: node.property_types.clone()
		property_order: node.property_order.clone()
		line:           node.line
		path:           node.path
	}
}

// element_from_vml_file is the file-backed counterpart to element_from_vml.
// Like element_from_vml it runs the cascade: in-document `Style` blocks
// always, the global sheet when one is set.
pub fn element_from_vml_file(path string, frame Rect) !Element {
	node := parse_vml_file(path)!
	return vml_styled_tree(node_to_element(node, frame)!)
}

// element_from_vml_model_file evaluates a file-backed VML document, including
// any modules imported relative to that file.
pub fn element_from_vml_model_file[T](path string, model T, frame Rect) !Element {
	template := parse_vml_file(path)!
	v_validate_template[T](template, model)!
	resolved, _ := v_evaluate_template(template, model, frame)!
	element := element_from_vnode(resolved, frame)!
	validate_element_tree(element)!
	return element
}

// new_vml_app_file creates an embeddable VML application from a file. Unlike
// new_vml_app, it can resolve imports declared by that document.
pub fn new_vml_app_file[T](path string, model T) !&VmlApp[T] {
	template := parse_vml_file(path)!
	v_validate_template[T](template, model)!
	probe := rect(0, 0, 1024, 768)
	resolved, _ := v_evaluate_template(template, model, probe)!
	validate_element_tree(element_from_vnode(resolved, probe)!)!
	return &VmlApp[T]{
		template: template
		model:    model
	}
}

// VmlFileRunConfig is the file-backed counterpart to VmlRunConfig. Keeping the
// path-based entry point separate lets run_vml retain its existing source-only
// config while imports get a stable directory for relative resolution.
pub struct VmlFileRunConfig[T] {
pub:
	source_path string
	model       T
	title       string = 'App'
	width       int    = 400
	height      int    = 800
}

// run_vml_file owns one typed model for a file-backed VML window and resolves
// imports relative to source_path before validation and rendering.
pub fn run_vml_file[T](config VmlFileRunConfig[T]) ! {
	template := parse_vml_file(config.source_path)!
	v_validate_template[T](template, config.model)!
	initial_frame := rect(0, 0, f64(config.width), f64(config.height))
	resolved, events := v_evaluate_template(template, config.model, initial_frame)!
	validate_element_tree(element_from_vnode(resolved, initial_frame)!)!
	mut controller := &VmlController[T]{
		template: template
		model:    config.model
		events:   events
	}
	mut runtime := vml_runtime()
	runtime.controller = voidptr(controller)
	$if macos || windows || linux {
		run_window(config.title, config.width, config.height, vml_controller_build[T],
			vml_controller_handle[T])
	} $else {
		run(vml_controller_build[T], vml_controller_handle[T])
	}
}
