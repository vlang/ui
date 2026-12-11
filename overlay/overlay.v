// Module overlay tracks which modals, drawers, popovers and tooltips are open and in what
// order, and from that decides what Escape or a backdrop press closes, where focus goes
// back to and what is inert. It draws nothing and has no imports and no global state.
module overlay

pub const max_layers = 64 // Open layers in one Stack.

// LayerKind says what a layer is, for the caller to draw. Only .modal affects the stack:
// it requires LayerSpec.modal.
pub enum LayerKind {
	modal
	drawer
	popover
	tooltip
}

// LayerSpec describes one open layer.
pub struct LayerSpec {
pub:
	id                  string
	kind                LayerKind
	modal               bool // Makes everything below the layer inert.
	dismiss_on_escape   bool = true
	dismiss_on_backdrop bool = true
	return_focus_id     string // What to focus once the layer closes; '' for nothing.
}

// DismissResult reports a closed layer. When dismissed is false nothing closed and both
// ids are empty.
pub struct DismissResult {
pub:
	dismissed       bool
	layer_id        string
	return_focus_id string
}

// Stack holds the open layers. Value copies are independent of each other. Construct with
// new_stack: Stack{} fails closed, and so does one decoded from JSON, which skips both fields.
pub struct Stack {
	initialized bool @[skip]
mut:
	layers []LayerSpec @[skip] // Bottom to top. Replaced rather than edited, since copies share it.
}

// new_stack creates a Stack with no open layers.
pub fn new_stack() Stack {
	return Stack{ initialized: true }
}

// open puts a layer on top of the stack. A rejected spec leaves the stack unchanged.
pub fn (mut s Stack) open(spec LayerSpec) ! {
	s.check_initialized()!
	if spec.id == '' {
		return error('overlay: id must not be empty')
	}
	check_id('id', spec.id)!
	check_id('return_focus_id', spec.return_focus_id)!
	if spec.kind == .modal && !spec.modal {
		return error('overlay: a layer of kind .modal must set modal')
	}
	if s.contains(spec.id) {
		return error('overlay: id is already open')
	}
	if s.layers.len >= max_layers {
		return error('overlay: at most ${max_layers} layers can be open')
	}
	mut next := s.layers.clone()
	next << spec
	s.layers = next
}

// close removes an open layer wherever it is in the stack, whatever its dismiss flags say.
// Layers above it stay open.
pub fn (mut s Stack) close(id string) !DismissResult {
	s.check_initialized()!
	index := s.index_of(id)
	if index < 0 {
		return error('overlay: layer is not open')
	}
	return s.remove(index)
}

// dismiss_escape closes the top layer if it allows Escape. It never reaches past the top
// layer, so one that refuses keeps the layers below it open too.
pub fn (mut s Stack) dismiss_escape() !DismissResult {
	s.check_initialized()!
	layer := s.top() or { return DismissResult{} }
	if !layer.dismiss_on_escape {
		return DismissResult{}
	}
	return s.remove(s.layers.len - 1)
}

// dismiss_backdrop closes the top layer if it allows a press outside it. Like
// dismiss_escape, it never reaches past the top layer.
pub fn (mut s Stack) dismiss_backdrop() !DismissResult {
	s.check_initialized()!
	layer := s.top() or { return DismissResult{} }
	if !layer.dismiss_on_backdrop {
		return DismissResult{}
	}
	return s.remove(s.layers.len - 1)
}

// dismiss_top_non_modals closes every layer above the top-most modal one, or every layer
// when none is modal, whatever their dismiss flags say. Results run from the top down, so
// the last one holds the focus target of the lowest layer closed.
pub fn (mut s Stack) dismiss_top_non_modals() ![]DismissResult {
	s.check_initialized()!
	barrier := s.top_modal_index()
	mut closed := []DismissResult{}
	for s.layers.len - 1 > barrier {
		closed << s.remove(s.layers.len - 1)
	}
	return closed
}

// clear closes every layer, modal ones included.
pub fn (mut s Stack) clear() ! {
	s.check_initialized()!
	s.layers = []LayerSpec{}
}

// top returns the top-most open layer.
pub fn (s &Stack) top() ?LayerSpec {
	if s.layers.len == 0 {
		return none
	}
	return s.layers[s.layers.len - 1]
}

// active_modal_id returns the id of the top-most modal layer, or '' when none is open.
pub fn (s &Stack) active_modal_id() string {
	index := s.top_modal_index()
	return if index < 0 { '' } else { s.layers[index].id }
}

// is_inert reports whether a layer is below the top-most modal one and so must not take
// input. An empty layer_id asks about the base content under all layers. A layer that is
// not open is an error, whether or not a modal one is.
pub fn (s &Stack) is_inert(layer_id string) !bool {
	s.check_initialized()!
	index := s.index_of(layer_id)
	if index < 0 && layer_id != '' {
		return error('overlay: layer is not open')
	}
	// Base content is at -1, below every modal layer but not below "no modal layer".
	return index < s.top_modal_index()
}

// count returns the number of open layers.
pub fn (s &Stack) count() int {
	return s.layers.len
}

// contains reports whether a layer is open.
pub fn (s &Stack) contains(id string) bool {
	return s.index_of(id) >= 0
}

// ids returns the ids of the open layers from bottom to top, which is also draw order.
pub fn (s &Stack) ids() []string {
	return s.layers.map(it.id)
}

fn (s &Stack) check_initialized() ! {
	if !s.initialized {
		return error('overlay: construct the stack with new_stack')
	}
}

fn (s &Stack) index_of(id string) int {
	for i, layer in s.layers {
		if layer.id == id { return i }
	}
	return -1
}

fn (s &Stack) top_modal_index() int {
	for i := s.layers.len - 1; i >= 0; i-- {
		if s.layers[i].modal { return i }
	}
	return -1
}

fn (mut s Stack) remove(index int) DismissResult {
	layer := s.layers[index]
	mut rest := s.layers[..index].clone()
	rest << s.layers[index + 1..]
	s.layers = rest
	return DismissResult{
		dismissed:       true
		layer_id:        layer.id
		return_focus_id: layer.return_focus_id
	}
}

// check_id accepts UTF-8 (RFC 3629) without white space or control characters. Errors name
// the field through label and never repeat the rejected text.
fn check_id(label string, text string) ! {
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 {
			return error('overlay: ${label} must be valid UTF-8')
		}
		if code < 0x20 || (code >= 0x7f && code <= 0x9f) {
			return error('overlay: ${label} must not contain control characters')
		}
		// With the six control characters rejected above, these are all 25 of White_Space.
		if code == 0x20 || code == 0xa0 || code == 0x1680 || (code >= 0x2000 && code <= 0x200a)
			|| code == 0x2028 || code == 0x2029 || code == 0x202f || code == 0x205f
			|| code == 0x3000 {
			return error('overlay: ${label} must not contain white space')
		}
		i += width
	}
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || i + width > text.len {
		return 0, 0
	}
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) || code > 0x10ffff
		|| (code >= 0xd800 && code <= 0xdfff) {
		return 0, 0
	}
	return code, width
}
