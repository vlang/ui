// Module reconcile compares two orders of keyed siblings and plans the removals, moves and
// insertions that turn the old order into the new one, with as few moves as possible. It works on
// keys only: it draws nothing and has no imports and no global state.
module reconcile

pub const max_items = 4096 // Keys in one list.
pub const max_key_len = 128 // Bytes in one key.

// OpKind says what an Op does to its key.
pub enum OpKind {
	remove
	move
	insert
}

// Op is one step of a Plan. Both indexes are -1 where they do not apply.
pub struct Op {
pub:
	kind       OpKind
	key        string
	from_index int = -1 // For remove and move: the index in the old list.
	to_index   int = -1 // For move and insert: the index in the new list.
	// For move and insert: the key to put this one in front of, or '' for the end of the list. It
	// is in the list by then and no later op touches it, so a container needs no shifting index.
	before_key string
}

// Plan lists the steps in the order to carry them out: removals from the last old index to the
// first, then moves and insertions from the last new index to the first, with at most one op for
// each key. The other fields describe ops for the caller, and apply_plan does not read them.
pub struct Plan {
pub:
	ops            []Op
	kept_keys      []string // The keys that no op touches, in order.
	removed_count  int
	moved_count    int
	inserted_count int
	kept_count     int
	unchanged      bool // Both lists are equal and there are no ops.
}

// plan returns the steps from old_keys to new_keys. A key in both lists is never removed and
// inserted again, and the number of moves is the smallest possible: keys that stay put keep their
// relative order, so at most a longest increasing subsequence of old indexes can stay, and one
// does. The same lists always give the same plan.
pub fn plan(old_keys []string, new_keys []string) !Plan {
	old_index := index_keys(old_keys)!
	new_index := index_keys(new_keys)!
	mut ops := []Op{}
	for i := old_keys.len - 1; i >= 0; i-- {
		if old_keys[i] !in new_index {
			ops << Op{ kind: .remove, key: old_keys[i], from_index: i }
		}
	}
	removed := ops.len
	mut from := []int{cap: new_keys.len}
	for key in new_keys {
		index := old_index[key] or { -1 }
		from << index
	}
	stays := longest_increasing(from)
	mut kept := []string{}
	mut inserted := 0
	for i := new_keys.len - 1; i >= 0; i-- {
		if stays[i] {
			kept << new_keys[i]
			continue
		}
		if from[i] < 0 {
			inserted++
		}
		ops << Op{
			kind:       if from[i] < 0 { OpKind.insert } else { OpKind.move }
			key:        new_keys[i]
			from_index: from[i]
			to_index:   i
			before_key: if i + 1 < new_keys.len { new_keys[i + 1] } else { '' }
		}
	}
	return Plan{
		ops:            ops
		kept_keys:      kept.reverse()
		removed_count:  removed
		moved_count:    ops.len - removed - inserted
		inserted_count: inserted
		kept_count:     kept.len
		unchanged:      ops.len == 0
	}
}

// apply_plan carries out p.ops on a copy of old_keys and returns the result. A plan can come from
// anywhere, so every field of every op is checked, and so are the rules that Plan and Op state. An
// op that breaks one or does not hold for this list is an error. The number of moves does not have
// to be the smallest. Plan{} has no ops and returns the copy.
pub fn apply_plan(old_keys []string, p Plan) ![]string {
	index_keys(old_keys)!
	if p.ops.len > 2 * max_items {
		return error('reconcile: a plan must not have more than ${2 * max_items} ops')
	}
	mut chain := Chain{}
	chain.next[''] = ''
	chain.prev[''] = ''
	for key in old_keys {
		chain.put(key, '')
	}
	mut seen := map[string]bool{}
	mut anchors := map[string]bool{}
	mut placing := false
	mut last_remove := max_items
	mut last_to := max_items
	for op in p.ops {
		if op.kind == .insert {
			check_key(op.key)!
		} else if op.kind == .remove || op.kind == .move {
			if !holds(old_keys, op.from_index, op.key) {
				return error('reconcile: the key must be in the list and from_index its old index')
			}
		} else {
			return error('reconcile: unknown op kind')
		}
		// This also means that the key of a remove or move is still in the chain.
		if op.key in seen {
			return error('reconcile: a key must appear in at most one op')
		}
		seen[op.key] = true
		if op.kind == .remove {
			if op.to_index != -1 || op.before_key != '' {
				return error('reconcile: a remove must not have to_index or before_key')
			}
			if placing || op.from_index >= last_remove {
				return error('reconcile: removals must come first in descending old index order')
			}
			last_remove = op.from_index
			chain.take(op.key)
			continue
		}
		placing = true
		if op.key in anchors {
			return error('reconcile: a later op must not touch an earlier before_key')
		}
		if op.to_index < 0 || op.to_index >= last_to {
			return error('reconcile: moves and insertions must run in descending new index order')
		}
		last_to = op.to_index
		if op.kind == .move {
			chain.take(op.key)
		} else if op.key in chain.next || op.from_index != -1 {
			return error('reconcile: an insert needs a key not in the list and from_index -1')
		} else if chain.next.len > max_items { // The end of the list is an entry too.
			return error('reconcile: the list would have more than ${max_items} keys')
		}
		// A move in front of itself fails here as well, since its key was just taken out.
		if op.before_key !in chain.next {
			return error('reconcile: before_key is not in the list')
		}
		if op.before_key != '' {
			anchors[op.before_key] = true
		}
		chain.put(op.key, op.before_key)
	}
	mut keys := []string{cap: chain.next.len}
	for key := chain.next['']; key != ''; key = chain.next[key] {
		keys << key
	}
	for op in p.ops {
		if op.kind != .remove && !holds(keys, op.to_index, op.key) {
			return error('reconcile: to_index must be the new index of the key')
		}
	}
	return keys
}

fn holds(keys []string, index int, key string) bool {
	return index >= 0 && index < keys.len && keys[index] == key
}

// longest_increasing marks the positions of a longest increasing subsequence of from, leaving out
// negative values, which stand for new keys. The other values are distinct.
fn longest_increasing(from []int) []bool {
	// tails[n] is the position of the smallest value that ends an increasing run of n + 1 values,
	// so the values at tails ascend and can be searched by halving.
	mut tails := []int{}
	mut previous := []int{len: from.len, init: -1}
	for i, value in from {
		if value < 0 {
			continue
		}
		mut low := 0
		mut high := tails.len
		for low < high {
			middle := (low + high) / 2
			if from[tails[middle]] < value {
				low = middle + 1
			} else {
				high = middle
			}
		}
		if low > 0 {
			previous[i] = tails[low - 1]
		}
		if low == tails.len {
			tails << i
		} else {
			tails[low] = i
		}
	}
	mut marked := []bool{len: from.len}
	mut at := if tails.len > 0 { tails[tails.len - 1] } else { -1 }
	for at >= 0 {
		marked[at] = true
		at = previous[at]
	}
	return marked
}

// Chain is a linked list of keys, so that an op costs the same wherever its key is. The end of the
// list is the entry '', which is also what before_key says for it.
struct Chain {
mut:
	next map[string]string
	prev map[string]string
}

fn (mut c Chain) put(key string, before_key string) {
	after_key := c.prev[before_key]
	c.next[after_key] = key
	c.prev[before_key] = key
	c.next[key] = before_key
	c.prev[key] = after_key
}

fn (mut c Chain) take(key string) {
	after_key := c.prev[key]
	before_key := c.next[key]
	c.next[after_key] = before_key
	c.prev[before_key] = after_key
	c.next.delete(key)
	c.prev.delete(key)
}

// index_keys checks a list and returns the index of each key. Errors never repeat a key.
fn index_keys(keys []string) !map[string]int {
	if keys.len > max_items {
		return error('reconcile: a list must not have more than ${max_items} keys')
	}
	mut index := map[string]int{}
	for i, key in keys {
		check_key(key)!
		if key in index {
			return error('reconcile: a list must not have the same key twice')
		}
		index[key] = i
	}
	return index
}

fn check_key(key string) ! {
	if key == '' || key.len > max_key_len {
		return error('reconcile: a key must have 1 to ${max_key_len} bytes')
	}
	mut i := 0
	for i < key.len {
		code, width := decode_at(key, i)
		if width == 0 {
			return error('reconcile: a key must be valid UTF-8')
		}
		if is_space_or_control(code) {
			return error('reconcile: a key must not contain white space or control characters')
		}
		i += width
	}
}

// is_space_or_control covers the 25 code points with the Unicode property White_Space and the
// C0, DEL and C1 controls, which overlap.
fn is_space_or_control(code u32) bool {
	return code <= 0x20 || (code >= 0x7f && code <= 0xa0) || code == 0x1680
		|| (code >= 0x2000 && code <= 0x200a) || code == 0x2028 || code == 0x2029
		|| code == 0x202f || code == 0x205f || code == 0x3000
}

// decode_at returns the code point at byte i and its width, or width 0 when it is not valid
// UTF-8 (RFC 3629).
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 {
		return lead, 1
	}
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i {
		return 0, 0
	}
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 {
			return 0, 0
		}
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) || code > 0x10ffff
		|| (code >= 0xd800 && code <= 0xdfff) {
		return 0, 0
	}
	return code, width
}
