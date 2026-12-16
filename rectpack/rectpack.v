module rectpack

// Pure-integer skyline bottom-left rectangle packer: no floats, so layouts
// match on every platform. An item reserves [x, x + width + padding) x
// [y, y + height + padding), which must lie inside the bin. Limits are
// inclusive: sides 1 through max_bin_dim, padding 0 through max_padding.
pub const max_bin_dim = 16_384
pub const max_items_limit = 4_096
pub const max_padding = 64
pub const max_id_bytes = 64

// Options configures a bin.
pub struct Options {
pub:
	bin_width    int
	bin_height   int
	padding      int
	allow_rotate bool
}

pub struct Request {
pub:
	id     string
	width  int
	height int
}

// Placement is a packed rectangle. width and height are the oriented sizes
// without padding; rotated reports that they were swapped.
pub struct Placement {
pub:
	id      string
	x       int
	y       int
	width   int
	height  int
	rotated bool
}

// PackResult is the outcome of pack_batch. placed is in packing order.
pub struct PackResult {
pub:
	placed        []Placement
	overflow      []string
	used_area     i64
	bin_area      i64
	fill_permille int
}

struct SkyNode {
mut:
	x     int @[skip]
	y     int @[skip]
	width int @[skip]
}

// Packer fields are skipped by decoders, so the zero value and any decoded
// value are uninitialized and fail closed. `b := a` shares slice storage until
// a mutator runs; mutators build new slices and never write into shared ones.
pub struct Packer {
mut:
	initialized bool        @[skip]
	opts        Options     @[skip]
	skyline     []SkyNode   @[skip]
	items       []Placement @[skip]
	used        i64         @[skip]
}

// new validates opts and returns an empty packer.
pub fn new(opts Options) !Packer {
	if opts.bin_width < 1 || opts.bin_width > max_bin_dim {
		return error('rectpack: bin_width is out of range')
	}
	if opts.bin_height < 1 || opts.bin_height > max_bin_dim {
		return error('rectpack: bin_height is out of range')
	}
	if opts.padding < 0 || opts.padding > max_padding {
		return error('rectpack: padding is out of range')
	}
	return Packer{
		initialized: true
		opts:        opts
		skyline:     [SkyNode{ x: 0, y: 0, width: opts.bin_width }]
		items:       []Placement{}
	}
}

// insert places req on the skyline. On any error the packer is unchanged.
pub fn (mut p Packer) insert(req Request) !Placement {
	if !p.initialized {
		return error('rectpack: packer is not initialized')
	}
	check_request(req)!
	n := p.items.len
	for i in 0 .. n {
		if p.items[i].id == req.id {
			return error('rectpack: duplicate id')
		}
	}
	if n >= max_items_limit {
		return error('rectpack: too many items')
	}
	s := p.place(req.id, req.width, req.height)
	if s.width == 0 {
		return error('rectpack: no space left')
	}
	p.commit(s)
	return p.items[n]
}

// clear removes every item.
pub fn (mut p Packer) clear() ! {
	if !p.initialized {
		return error('rectpack: packer is not initialized')
	}
	p.skyline = [SkyNode{ x: 0, y: 0, width: p.opts.bin_width }]
	p.items = []Placement{}
	p.used = 0
}

// len is the number of placed items.
pub fn (p &Packer) len() int {
	return p.items.len
}

// placements returns a copy of the placements in insertion order.
pub fn (p &Packer) placements() []Placement {
	return p.items.clone()
}

// used_area sums width * height of placed items, without padding.
pub fn (p &Packer) used_area() i64 {
	return p.used
}

// fill_permille is used_area * 1000 / bin_area, rounded down, 0 through 1000.
pub fn (p &Packer) fill_permille() int {
	if !p.initialized {
		return 0
	}
	return int(p.used * 1000 / (i64(p.opts.bin_width) * i64(p.opts.bin_height)))
}

// hit_test returns the id whose unpadded rectangle contains (x, y).
pub fn (p &Packer) hit_test(x int, y int) ?string {
	n := p.items.len
	for i in 0 .. n {
		r := p.items[i]
		// Each placement lies inside a bin of at most max_bin_dim per side, so
		// r.x + r.width and r.y + r.height cannot overflow any int.
		if x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height {
			return r.id
		}
	}
	return none
}

// pack_batch validates everything first, then packs the requests largest
// side first (then larger area, then smaller id). Items that do not fit are
// listed in overflow instead of failing the whole batch.
pub fn pack_batch(reqs []Request, opts Options) !PackResult {
	mut p := new(opts)!
	n := reqs.len
	if n > max_items_limit {
		return error('rectpack: too many items')
	}
	for i in 0 .. n {
		check_request(reqs[i])!
		for j in 0 .. i {
			if reqs[j].id == reqs[i].id {
				return error('rectpack: duplicate id')
			}
		}
	}
	mut order := reqs.clone()
	order.sort_with_compare(compare_requests)
	mut overflow := []string{}
	for i in 0 .. n {
		s := p.place(order[i].id, order[i].width, order[i].height)
		if s.width > 0 {
			p.commit(s)
		} else {
			overflow << order[i].id
		}
	}
	return PackResult{ placed: p.items, overflow: overflow.map(it), used_area: p.used, bin_area: i64(opts.bin_width) * i64(opts.bin_height), fill_permille: p.fill_permille() }
}

// compare_requests sorts by longest side, then area (both descending), then
// id. The key packs both into one i64: area is below 2^29.
fn compare_requests(a &Request, b &Request) int {
	ka := sort_key(a)
	kb := sort_key(b)
	if ka != kb {
		return if ka > kb { -1 } else { 1 }
	}
	return compare_strings(&a.id, &b.id)
}

fn sort_key(r &Request) i64 {
	longest := if r.width > r.height { r.width } else { r.height }
	return i64(longest) * 0x2000_0000 + i64(r.width) * i64(r.height)
}

fn check_request(r Request) ! {
	if !valid_id(r.id) {
		return error('rectpack: id is invalid')
	}
	if r.width < 1 || r.width > max_bin_dim {
		return error('rectpack: width is out of range')
	}
	if r.height < 1 || r.height > max_bin_dim {
		return error('rectpack: height is out of range')
	}
}

// place prefers the lowest top, then the smaller x, then the natural
// orientation. Width 0 means no slot; padding cancels when comparing tops.
fn (p &Packer) place(id string, w int, h int) Placement {
	a := p.scan(id, w, h, false)
	if !p.opts.allow_rotate || w == h {
		return a
	}
	b := p.scan(id, h, w, true)
	if b.width > 0 && (a.width == 0 || b.y + b.height < a.y + a.height
		|| (b.y + b.height == a.y + a.height && b.x < a.x)) {
		return b
	}
	return a
}

// scan visits node starts in x order, so strict < keeps the smallest x on ties
// and the first start that overflows the bin width ends the search.
fn (p &Packer) scan(id string, w int, h int, rotated bool) Placement {
	pad := p.opts.padding
	n := p.skyline.len
	mut best := Placement{}
	for i in 0 .. n {
		x := p.skyline[i].x
		end := x + w + pad
		if end > p.opts.bin_width {
			break
		}
		mut y := 0
		mut j := i
		for j < n && p.skyline[j].x < end {
			y = if p.skyline[j].y > y { p.skyline[j].y } else { y }
			j++
		}
		top := y + h + pad
		if top <= p.opts.bin_height && (best.width == 0 || top < best.y + best.height + pad) {
			best = Placement{ id: id, x: x, y: y, width: w, height: h, rotated: rotated }
		}
	}
	return best
}

// commit builds new slices before touching the packer, so storage shared by
// an earlier copy is never written, and sizes them exactly: no spare capacity.
fn (mut p Packer) commit(s Placement) {
	mut items := []Placement{cap: p.items.len + 1}
	items << p.items
	items << s
	pad := p.opts.padding
	p.skyline = raise(p.skyline, s.x, s.width + pad, s.y + s.height + pad)
	p.items = items
	p.used += i64(s.width) * i64(s.height)
}

// raise returns a new skyline with [x, x + w) lifted to top. scan only tries
// node starts, so x starts a node, which emits the new segment; a node the
// span covers keeps only its part past the end.
fn raise(sky []SkyNode, x int, w int, top int) []SkyNode {
	end := x + w
	n := sky.len
	mut out := []SkyNode{cap: n + 2}
	for i in 0 .. n {
		s := sky[i]
		s_end := s.x + s.width
		if s_end <= x || s.x >= end {
			push_merged(mut out, s)
			continue
		}
		if s.x == x {
			push_merged(mut out, SkyNode{ x: x, y: top, width: w })
		}
		if s_end > end {
			push_merged(mut out, SkyNode{ x: end, y: s.y, width: s_end - end })
		}
	}
	return out.map(it)
}

fn push_merged(mut out []SkyNode, s SkyNode) {
	last := out.len - 1
	if last >= 0 && out[last].y == s.y {
		out[last].width += s.width
		return
	}
	out << s
}

// min_cp[size - 1] is the smallest code point a size-byte sequence may encode;
// anything lower is an overlong form.
const min_cp = [0, 0x80, 0x800, 0x10000]!

// forbidden_cp: C0, DEL and C1 controls, the 25 White_Space points, and the 12
// bidirectional controls (some points belong to more than one group).
fn forbidden_cp(c int) bool {
	return c <= 0x20 || (c >= 0x7F && c <= 0xA0) || c == 0x61C || c == 0x1680
		|| (c >= 0x2000 && c <= 0x200A) || c == 0x200E || c == 0x200F
		|| (c >= 0x2028 && c <= 0x202F) || c == 0x205F || (c >= 0x2066 && c <= 0x2069)
		|| c == 0x3000
}

// valid_id decodes strict UTF-8 by hand: shortest forms only, no surrogates,
// nothing above U+10FFFF.
fn valid_id(id string) bool {
	n := id.len
	if n == 0 || n > max_id_bytes {
		return false
	}
	mut i := 0
	for i < n {
		b0 := int(id[i])
		size := if b0 < 0x80 {
			1
		} else if b0 >= 0xC2 && b0 <= 0xDF {
			2
		} else if b0 >= 0xE0 && b0 <= 0xEF {
			3
		} else if b0 >= 0xF0 && b0 <= 0xF4 {
			4
		} else {
			0
		}
		if size == 0 || i + size > n {
			return false
		}
		mut cp := if size == 1 { b0 } else { b0 & (0xFF >> (size + 1)) }
		for k in 1 .. size {
			b := int(id[i + k])
			if b & 0xC0 != 0x80 {
				return false
			}
			cp = cp * 64 + (b & 0x3F)
		}
		if cp < min_cp[size - 1] || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) || forbidden_cp(cp) {
			return false
		}
		i += size
	}
	return true
}
