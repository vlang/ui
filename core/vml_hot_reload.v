module ui

import encoding.utf8
import hash.fnv1a
import os

$if !windows {
	fn C.fstat(fd i32, buf &C.stat) i32
}

// vml_hot_reload_default_interval_ms keeps edit-to-preview polling under 100 ms
// without requiring callers to pick a platform-specific timer period.
pub const vml_hot_reload_default_interval_ms = 75
// vml_hot_reload_min_interval_ms bounds polling to roughly one 60 Hz frame.
pub const vml_hot_reload_min_interval_ms = 16
// vml_hot_reload_max_interval_ms caps the polling interval at 10 seconds.
pub const vml_hot_reload_max_interval_ms = 10_000

const vml_hot_reload_default_max_file_bytes = 4 * 1024 * 1024
const vml_hot_reload_default_max_import_depth = 64
const vml_hot_reload_default_max_watched_files = 256
const vml_hot_reload_max_node_copies = 1_000_000

// VmlHotReloadConfig configures bounds and polling cadence for VmlHotReloader.
// max_import_depth counts the files on an import chain, the root included. Whatever
// these settings, a load that would copy more than a million nodes to expand its
// imports is refused.
pub struct VmlHotReloadConfig {
pub:
	interval_ms       int = vml_hot_reload_default_interval_ms
	max_file_bytes    int = vml_hot_reload_default_max_file_bytes
	max_import_depth  int = vml_hot_reload_default_max_import_depth
	max_watched_files int = vml_hot_reload_default_max_watched_files
}

// VmlHotReloadStatus reports the outcome of a single poll cycle.
pub enum VmlHotReloadStatus {
	unchanged
	reloaded
	failed
}

// VmlHotReloadPoll summarizes one poll cycle over a watched VML graph.
pub struct VmlHotReloadPoll {
pub:
	status        VmlHotReloadStatus
	changed_files []string
	watched_files []string
	reload_count  int
	error         string
}

// VmlWatchKind tells what a load used of a path, so that only a change that can
// alter the outcome of the load counts as one.
enum VmlWatchKind {
	contents // a file whose text was used
	refused  // a file without usable text, with the reason in hash
	present  // a file a limit stopped the load at, so its text was not used
	absent   // no file, so the next lookup path is tried
}

struct VmlWatchStamp {
	kind VmlWatchKind
	size u64
	hash u64 // of the contents, or of the refusal message
}

// VmlHotReloader watches a root .vml document and its transitive imports,
// atomically swapping the parsed template on valid edits. A save that fails to
// load keeps the last good template, and poll_for_model also keeps it when the
// new one does not fit the model.
@[heap]
pub struct VmlHotReloader {
	root_path         string
	interval_ms       int = vml_hot_reload_default_interval_ms
	max_file_bytes    int = vml_hot_reload_default_max_file_bytes
	max_import_depth  int = vml_hot_reload_default_max_import_depth
	max_watched_files int = vml_hot_reload_default_max_watched_files
mut:
	current             &VNode = unsafe { nil }
	watched             map[string]VmlWatchStamp
	failed_stamps       map[string]VmlWatchStamp
	has_failed_snapshot bool
	reload_count        int
	error_count         int
	last_error          string
}

// VmlHotReloadHandle owns a main-thread timer loop driving a VmlHotReloader.
@[heap]
pub struct VmlHotReloadHandle {
mut:
	reloader &VmlHotReloader = unsafe { nil }
	active   bool
	timer_id TimerId
	on_event fn (VmlHotReloadPoll) = unsafe { nil }
}

// clamp_vml_hot_reload_interval_ms normalizes a requested polling interval into
// [vml_hot_reload_min_interval_ms, vml_hot_reload_max_interval_ms], treating
// non-positive values as the default interval.
pub fn clamp_vml_hot_reload_interval_ms(ms int) int {
	if ms <= 0 {
		return vml_hot_reload_default_interval_ms
	}
	if ms < vml_hot_reload_min_interval_ms {
		return vml_hot_reload_min_interval_ms
	}
	if ms > vml_hot_reload_max_interval_ms {
		return vml_hot_reload_max_interval_ms
	}
	return ms
}

// parse_vml_hot_reload_interval_ms parses a positive ASCII decimal interval in
// milliseconds and clamps it safely without signed integer overflow.
pub fn parse_vml_hot_reload_interval_ms(value string) int {
	trimmed := value.trim_space()
	if trimmed.len == 0 {
		return vml_hot_reload_default_interval_ms
	}
	mut acc := 0
	for ch in trimmed {
		if ch < `0` || ch > `9` {
			return vml_hot_reload_default_interval_ms
		}
		digit := int(ch - `0`)
		if acc > (vml_hot_reload_max_interval_ms - digit) / 10 {
			acc = vml_hot_reload_max_interval_ms
		} else {
			acc = acc * 10 + digit
		}
	}
	return clamp_vml_hot_reload_interval_ms(acc)
}

// new_vml_hot_reloader loads root_path and records content stamps for root_path
// and all transitively imported regular .vml files.
pub fn new_vml_hot_reloader(root_path string, config VmlHotReloadConfig) !&VmlHotReloader {
	if root_path.trim_space().len == 0 {
		return error('VML hot reload root path cannot be empty')
	}
	abs_root := os.abs_path(root_path)
	max_bytes := if config.max_file_bytes > 0 {
		config.max_file_bytes
	} else {
		vml_hot_reload_default_max_file_bytes
	}
	max_depth := if config.max_import_depth > 0 {
		config.max_import_depth
	} else {
		vml_hot_reload_default_max_import_depth
	}
	max_files := if config.max_watched_files > 0 {
		config.max_watched_files
	} else {
		vml_hot_reload_default_max_watched_files
	}
	mut r := &VmlHotReloader{
		root_path:         abs_root
		interval_ms:       clamp_vml_hot_reload_interval_ms(config.interval_ms)
		max_file_bytes:    max_bytes
		max_import_depth:  max_depth
		max_watched_files: max_files
	}
	mut graph := r.new_graph()
	r.current = graph.load_root(abs_root)!
	r.watched = graph.stamps.clone()
	return r
}

// root_path returns the absolute path of the watched root .vml document.
pub fn (r &VmlHotReloader) root_path() string {
	return r.root_path
}

// interval_ms returns the clamped polling interval in milliseconds.
pub fn (r &VmlHotReloader) interval_ms() int {
	return clamp_vml_hot_reload_interval_ms(r.interval_ms)
}

// reload_count returns the number of successful hot reloads since creation.
pub fn (r &VmlHotReloader) reload_count() int {
	return r.reload_count
}

// error_count returns the number of failed reload attempts since creation.
pub fn (r &VmlHotReloader) error_count() int {
	return r.error_count
}

// last_error returns the error message from the most recent failed reload, or
// an empty string when the latest template is clean.
pub fn (r &VmlHotReloader) last_error() string {
	return r.last_error
}

// watched_files returns the sorted paths of the active template's import graph.
pub fn (r &VmlHotReloader) watched_files() []string {
	mut paths := []string{cap: r.watched.len}
	for path, stamp in r.watched {
		if stamp.kind != .absent {
			paths << path
		}
	}
	paths.sort()
	return paths
}

// template returns the currently active parsed VML root node.
pub fn (r &VmlHotReloader) template() &VNode {
	return r.current
}

// build evaluates the current loaded template into a styled Element tree.
pub fn (r &VmlHotReloader) build(frame Rect) !Element {
	if r.current == unsafe { nil } {
		return error('VML hot reloader has no loaded template')
	}
	return vml_styled_tree(node_to_element(r.current, frame)!)
}

// build_model evaluates the current loaded template against a typed model. Like
// element_from_vml_model_file it returns the tree alone, so two-way bindings and
// app actions in it are not connected to the model.
pub fn (r &VmlHotReloader) build_model[T](model T, frame Rect) !Element {
	if r.current == unsafe { nil } {
		return error('VML hot reloader has no loaded template')
	}
	return vml_hot_reload_model_tree[T](r.current, model, frame)
}

fn vml_hot_reload_model_tree[T](template &VNode, model T, frame Rect) !Element {
	v_validate_template[T](template, model)!
	resolved, _ := v_evaluate_template(template, model, frame)!
	element := element_from_vnode(resolved, frame)!
	validate_element_tree(element)!
	return element
}

// poll checks every watched file for changes and atomically reloads the VML
// graph when any file content changed. On error, the last good template stays
// active and repeated polls against the same broken bytes return .unchanged.
pub fn (mut r VmlHotReloader) poll() VmlHotReloadPoll {
	if r.root_path.len == 0 || r.current == unsafe { nil } {
		return VmlHotReloadPoll{
			status: .failed
			error:  'VML hot reloader is not initialized'
		}
	}
	mut graph, changed := r.scan()
	if changed.len == 0 {
		return r.unchanged_poll()
	}
	next_template := graph.load_root(r.root_path) or {
		return r.record_failure(changed, graph.stamps, err.msg())
	}
	return r.commit_reload(next_template, graph.stamps, changed)
}

// poll_for_model behaves like poll, and additionally validates and probe-evaluates
// the candidate template against model before swapping it in.
pub fn (mut r VmlHotReloader) poll_for_model[T](model T) VmlHotReloadPoll {
	if r.root_path.len == 0 || r.current == unsafe { nil } {
		return VmlHotReloadPoll{
			status: .failed
			error:  'VML hot reloader is not initialized'
		}
	}
	mut graph, changed := r.scan()
	if changed.len == 0 {
		return r.unchanged_poll()
	}
	next_template := graph.load_root(r.root_path) or {
		return r.record_failure(changed, graph.stamps, err.msg())
	}
	vml_hot_reload_model_tree[T](next_template, model, rect(0, 0, 1024, 768)) or {
		return r.record_failure(changed, graph.stamps, err.msg())
	}
	return r.commit_reload(next_template, graph.stamps, changed)
}

fn (r &VmlHotReloader) unchanged_poll() VmlHotReloadPoll {
	return VmlHotReloadPoll{
		status:        .unchanged
		watched_files: r.watched_files()
		reload_count:  r.reload_count
		error:         r.last_error
	}
}

fn (r &VmlHotReloader) new_graph() VmlHotReloadGraph {
	return VmlHotReloadGraph{
		max_file_bytes:    r.max_file_bytes
		max_import_depth:  r.max_import_depth
		max_watched_files: r.max_watched_files
	}
}

// start_vml_hot_reload schedules main-thread polling via ui.after. Call stop()
// on the returned handle to cancel polling cleanly. Each tick reads every watched
// file, and the window is rebuilt after it whether or not a file changed, as
// after any ui.after callback. A tick calls poll(), which knows no model: a
// template that parses but does not fit the app's model is swapped in and fails
// in build_model. An app with a model can call poll_for_model from its own
// ui.after callback instead.
pub fn start_vml_hot_reload(mut reloader &VmlHotReloader, on_event fn (VmlHotReloadPoll)) &VmlHotReloadHandle {
	mut handle := &VmlHotReloadHandle{
		reloader: reloader
		active:   true
		on_event: on_event
	}
	handle.schedule_next()
	return handle
}

// stop cancels any pending hot-reload timer tick.
pub fn (mut h VmlHotReloadHandle) stop() {
	h.active = false
	if u64(h.timer_id) != 0 {
		cancel_timer(h.timer_id)
		h.timer_id = TimerId(0)
	}
}

// is_active reports whether the handle is still scheduled to poll.
pub fn (h &VmlHotReloadHandle) is_active() bool {
	return h.active
}

fn (mut h VmlHotReloadHandle) schedule_next() {
	if !h.active || h.reloader == unsafe { nil } {
		return
	}
	delay_sec := f64(h.reloader.interval_ms()) / 1000.0
	h.timer_id = after(delay_sec, fn [mut h] () {
		if !h.active || h.reloader == unsafe { nil } {
			return
		}
		h.timer_id = TimerId(0)
		// No refresh request here: the timer driver rebuilds the window after
		// every callback it runs.
		poll := h.reloader.poll()
		if poll.status != .unchanged && voidptr(h.on_event) != unsafe { nil } {
			h.on_event(poll)
		}
		if h.active {
			h.schedule_next()
		}
	})
}

fn (mut r VmlHotReloader) commit_reload(next_template &VNode, next_watched map[string]VmlWatchStamp, changed []string) VmlHotReloadPoll {
	r.current = next_template
	r.watched = next_watched.clone()
	r.failed_stamps = map[string]VmlWatchStamp{}
	r.has_failed_snapshot = false
	r.last_error = ''
	r.reload_count++
	return VmlHotReloadPoll{
		status:        .reloaded
		changed_files: changed
		watched_files: r.watched_files()
		reload_count:  r.reload_count
	}
}

fn (mut r VmlHotReloader) record_failure(changed []string, candidate map[string]VmlWatchStamp, msg string) VmlHotReloadPoll {
	// Watch what the failed candidate used, not the last good graph: the save that
	// fixes it can land in a file only the candidate imports, or create a missing
	// import, and a file it never used cannot fix it.
	r.failed_stamps = candidate.clone()
	r.has_failed_snapshot = true
	r.last_error = msg
	r.error_count++
	return VmlHotReloadPoll{
		status:        .failed
		changed_files: changed
		watched_files: r.watched_files()
		reload_count:  r.reload_count
		error:         msg
	}
}

// scan looks at every watched path and returns the sorted paths that changed,
// with the graph that holds what it saw. Loading that graph uses the same bytes,
// so a save to one of these paths after the scan is left for the next poll.
fn (r &VmlHotReloader) scan() (VmlHotReloadGraph, []string) {
	baseline := if r.has_failed_snapshot { r.failed_stamps } else { r.watched }
	mut graph := r.new_graph()
	mut changed := []string{}
	for path, prev in baseline {
		stamp := graph.look(path).stamp
		// Compare size and content hash rather than mtime alone so edits within
		// the same filesystem timestamp tick still trigger a reload.
		same := if prev.kind == .present { stamp.kind != .absent } else { stamp == prev }
		if !same {
			changed << path
		}
	}
	changed.sort()
	return graph, changed
}

// VmlHotReloadRead is what one look at a path found: the text and its stamp, or
// why there is no text to use.
struct VmlHotReloadRead {
	source  string
	stamp   VmlWatchStamp
	refusal string
}

// VmlHotReloadFile is a loaded file of the import graph: its template with its
// imports expanded, and the file count of the longest import chain it starts.
struct VmlHotReloadFile {
	module_name string
	template    &VNode = unsafe { nil }
	depth       int    = 1
}

// VmlHotReloadGraph loads a root file with its imports the way parse_vml_file
// does, but looks at each path once. The template, the import lookups and the
// stamps then describe the same bytes, so only a change to a stamped path can
// change the outcome of a load, successful or not.
struct VmlHotReloadGraph {
	max_file_bytes    int
	max_import_depth  int
	max_watched_files int
	max_node_copies   int = vml_hot_reload_max_node_copies
mut:
	reads       map[string]VmlHotReloadRead // every path looked at
	stamps      map[string]VmlWatchStamp    // the paths the load used
	files       map[string]VmlHotReloadFile
	node_copies int
}

fn (mut g VmlHotReloadGraph) load_root(abs_root string) !&VNode {
	mut template := g.load(abs_root, '', [])!.template
	assign_vml_paths(mut template, '0')
	return template
}

// load returns the file at abs_path with its imports expanded. module_name is the
// name it is imported by, which it has to declare, and is empty for the root.
fn (mut g VmlHotReloadGraph) load(abs_path string, module_name string, stack []string) !VmlHotReloadFile {
	mut chain := stack.clone()
	chain << abs_path
	if abs_path in stack {
		return error('cyclic VML import: ${chain.join(' -> ')}')
	}
	// A file that is already loaded brings its whole chain of imports along, so
	// reaching it again further from the root can still pass the limit.
	known := g.files[abs_path] or { VmlHotReloadFile{} }
	if stack.len + known.depth > g.max_import_depth {
		return error('VML import depth exceeded ${g.max_import_depth} at `${abs_path}`')
	}
	if abs_path in g.files {
		check_vml_hot_reload_module(abs_path, known.module_name, module_name)!
		return known
	}
	if g.files.len + stack.len >= g.max_watched_files {
		return error('VML hot reload watched file limit (${g.max_watched_files}) exceeded at `${abs_path}`')
	}
	read := g.look(abs_path)
	g.stamps[abs_path] = read.stamp
	if read.refusal.len > 0 {
		return error(read.refusal)
	}
	tokens := tokenize(read.source) or {
		return error('could not parse VML file `${abs_path}`: ${err}')
	}
	mut parser := Parser{
		tokens: tokens
	}
	document := parser.parse_document() or {
		return error('could not parse VML file `${abs_path}`: ${err}')
	}
	check_vml_hot_reload_module(abs_path, document.module_name, module_name)!
	mut components := map[string]&VNode{}
	mut depth := 1
	for import_name in document.imports {
		import_path := g.find_import(os.dir(abs_path), import_name)!
		imported := g.load(import_path, import_name, chain)!
		components[import_name] = imported.template
		if imported.depth >= depth {
			depth = imported.depth + 1
		}
	}
	mut template := document.root
	g.check_expansion(template, components, [], 1) or {
		return error('could not expand VML file `${abs_path}`: ${err}')
	}
	expand_vml_imports(mut template, components)!
	loaded := VmlHotReloadFile{
		module_name: document.module_name
		template:    template
		depth:       depth
	}
	g.files[abs_path] = loaded
	return loaded
}

// check_expansion refuses a tree that expand_vml_imports could not build in
// reasonable time, or at all. That function expands the body of a component again
// with the components of the file that uses it, so a component whose body holds
// its own tag, directly or through another component, would recurse until the
// stack overflows. It also copies a node once for every level above it, so the
// walk counts copies: each child of node costs level of them. inside lists the
// components whose bodies the walk is in.
fn (mut g VmlHotReloadGraph) check_expansion(node &VNode, components map[string]&VNode, inside []string, level int) ! {
	for child in node.children {
		g.node_copies += level
		if g.node_copies > g.max_node_copies {
			return error('more than ${g.max_node_copies} node copies')
		}
		if component := components[child.tag] {
			mut body := inside.clone()
			body << child.tag
			if child.tag in inside {
				return error('component `${child.tag}` contains itself (${body.join(' -> ')})')
			}
			// A body is copied whole for each use and then once more per level.
			g.check_expansion(component, components, body, 2)!
		}
		g.check_expansion(child, components, inside, level + 1)!
	}
}

// look reads path the first time it is asked for and repeats that answer for the
// rest of the poll.
fn (mut g VmlHotReloadGraph) look(path string) VmlHotReloadRead {
	if path !in g.reads {
		g.reads[path] = vml_hot_reload_read_file(path, g.max_file_bytes)
	}
	return g.reads[path]
}

// find_import resolves an import like vml_import_path and stamps the lookup paths
// it tried: a file created later at a path it passed over wins the import. The
// path it returns counts as present until load uses the contents.
fn (mut g VmlHotReloadGraph) find_import(directory string, module_name string) !string {
	candidates := vml_hot_reload_import_candidates(directory, module_name)
	for candidate in candidates {
		stamp := g.look(candidate).stamp
		if stamp.kind != .absent {
			if candidate !in g.stamps {
				g.stamps[candidate] = VmlWatchStamp{
					kind: .present
				}
			}
			return candidate
		}
		g.stamps[candidate] = stamp
	}
	return error('could not find VML import `${module_name}` (looked for ${candidates.join(', ')})')
}

fn check_vml_hot_reload_module(abs_path string, declared string, wanted string) ! {
	if wanted != '' && declared != wanted {
		return error('VML import `${wanted}` requires `${abs_path}` to declare `module ${wanted}`')
	}
}

// vml_hot_reload_import_candidates lists the paths vml_import_path tries, in
// its order.
fn vml_hot_reload_import_candidates(directory string, module_name string) []string {
	mut candidates := [os.join_path(directory, '${module_name}.vml')]
	snake_name := vml_module_file_name(module_name)
	if snake_name != module_name {
		candidates << os.join_path(directory, '${snake_name}.vml')
	}
	return candidates
}

// vml_hot_reload_read_file never fails. A path that vml_import_path passes over
// reads as absent: nothing there, a folder, or a symlink to nothing. On Windows
// os.is_file accepts that symlink, so an import stops at it and it reads as refused.
fn vml_hot_reload_read_file(file_path string, max_bytes int) VmlHotReloadRead {
	if !os.is_file(file_path) {
		return VmlHotReloadRead{
			stamp:   VmlWatchStamp{
				kind: .absent
			}
			refusal: 'VML file `${file_path}` is missing or not a regular file'
		}
	}
	contents := vml_hot_reload_read_contents(file_path, max_bytes) or {
		return VmlHotReloadRead{
			stamp:   VmlWatchStamp{
				kind: .refused
				hash: fnv1a.sum64_string(err.msg())
			}
			refusal: err.msg()
		}
	}
	return VmlHotReloadRead{
		source: contents
		stamp:  VmlWatchStamp{
			kind: .contents
			size: u64(contents.len)
			hash: fnv1a.sum64_string(contents)
		}
	}
}

// vml_hot_reload_read_contents follows symlinks, as parse_vml_file does, and
// refuses FIFOs, devices, oversized files and non-UTF-8 payloads before parsing.
fn vml_hot_reload_read_contents(file_path string, max_bytes int) !string {
	// Without `n` (O_NONBLOCK) a FIFO would hold the UI thread until it is written.
	mode := $if windows { 'rb' } $else { 'rbn' }
	mut file := os.open_file(file_path, mode) or {
		return error('could not open VML file `${file_path}`: ${err}')
	}
	defer {
		file.close()
	}
	$if !windows {
		// Ask the open file, because the path can lead elsewhere by now.
		mut st := C.stat{}
		if unsafe { C.fstat(file.fd, &st) } != 0 {
			return error('could not stat VML file `${file_path}`')
		}
		if u32(st.st_mode) & u32(C.S_IFMT) != u32(C.S_IFREG) {
			return error('VML file `${file_path}` is not a regular file')
		}
	}
	mut out := []u8{}
	mut buf := []u8{len: 8192}
	for {
		n := file.read(mut buf) or {
			if err is os.Eof {
				break
			}
			return error('could not read VML file `${file_path}`: ${err}')
		}
		if n <= 0 {
			break
		}
		if out.len + n > max_bytes {
			return error('VML file `${file_path}` exceeds ${max_bytes} byte limit')
		}
		out << buf[..n]
	}
	source := out.bytestr()
	if !utf8.validate_str(source) {
		return error('VML file `${file_path}` is not valid UTF-8')
	}
	return source
}
