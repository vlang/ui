# navstack

`import ui.navstack` adds bounded multi-tab navigation state and a shared modal stack for desktop, mobile, and IDE apps. Callers handle rendering and I/O.

- A `Nav` holds 1 through 32 tabs. `max_depth` accepts 1 through 128 (default 64) and `max_modals` accepts 1 through 16 (default 8). Tab IDs range from 1 through 64 bytes and routes from 1 through 256 bytes.
- IDs and routes must be strict RFC 3629 UTF-8. Validation rejects C0, DEL, and C1 controls, all 25 Unicode `White_Space` code points, and all 12 bidirectional controls.
- Failed calls leave state unchanged and return fixed ASCII errors. Methods check initialization, input text, and state limits in that order. `new` checks the tab count and both options first, then checks each tab's ID, its uniqueness, and its root route in turn.
- `Nav{}` and JSON-decoded values start uninitialized because every private field is `@[skip]`. Fallible methods return `navstack: not initialized`. `tab_ids()` and `modals()` return empty slices, and `active_tab()` returns `''`.
- Modals stay open across tab switches because all tabs share the modal stack. `back()` closes the top modal when one is open, otherwise pops the active tab, and returns an error at the root with no modal open. `pop_to_root()` and `clear_modals()` return the number removed, including zero. `Entry.seq` increases with each new entry and is unique within one `Nav`. A copy made with `mut b := a` starts with the same counter, so both copies can mint the same next value.
- Copies initially share slice storage. Mutators create fresh slices for the state they change, so each copy can evolve independently. Readers return fresh copies. Each stored or returned slice has capacity equal to its length.
- Tab mutations take O(depth + tabs), modal mutations take O(modals), and reads take at most O(size). The limits above bound these costs.

```v
module main

import ui.navstack

fn main() {
	mut n := navstack.new([navstack.TabSpec{'a', '/a'}, navstack.TabSpec{'b', '/b'}], navstack.Options{}) or { panic('new') }
	e := n.push('/a/1') or { panic('push') }
	n.push_modal('/dialog') or { panic('push_modal') }
	changed := n.switch_tab('b') or { panic('switch') }
	s := n.snapshot() or { panic('snapshot') }
	if !changed || e.seq != 3 || s.current_route != '/dialog' || s.modal_depth != 1 { panic('state') }
	n.back() or { panic('back') }
	n.pop() or { return }
	panic('pop at the root must fail')
}
```
