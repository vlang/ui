// NSPasteboard only needs the Objective-C runtime bridge, so this file serves
// custom-rendered macOS windows as well as the AppKit backend.
module ui

import macos

#flag darwin -framework AppKit

const ns_pasteboard_type_string = 'public.utf8-plain-text'
const ns_pasteboard_type_tiff = 'public.tiff'

fn native_clipboard_supported() bool {
	return true
}

fn general_pasteboard() macos.Id {
	return macos.msg_id(macos.get_class('NSPasteboard'), 'generalPasteboard')
}

fn native_set_clipboard_text(text string) bool {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	pasteboard := general_pasteboard()
	if pasteboard == unsafe { nil } {
		return false
	}
	macos.msg_i64(pasteboard, 'clearContents')
	objects := macos.msg_id1(macos.get_class('NSArray'), 'arrayWithObject:', macos.nsstring(text))
	return darwin_msg_bool_id(pasteboard, 'writeObjects:', objects)
}

fn native_set_clipboard_image(path string) bool {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	return pasteboard_set_image(general_pasteboard(), path)
}

// pasteboard_set_image hands over finished TIFF data rather than the NSImage,
// which may be rendered lazily: the copy has to outlive a process that exits
// straight after it. The old contents go only once the image has decoded.
fn pasteboard_set_image(pasteboard macos.Id, path string) bool {
	if pasteboard == unsafe { nil } || path.len == 0 {
		return false
	}
	image := macos.msg_id1(macos.alloc('NSImage'), 'initWithContentsOfFile:', macos.nsstring(path))
	if image == unsafe { nil } {
		return false
	}
	defer {
		macos.release(image)
	}
	tiff := macos.msg_id(image, 'TIFFRepresentation')
	if tiff == unsafe { nil } || macos.msg_u64(tiff, 'length') == 0 {
		return false
	}
	item := macos.msg_id(macos.alloc('NSPasteboardItem'), 'init')
	defer {
		macos.release(item)
	}
	macos.msg_void2(item, 'setData:forType:', tiff, macos.nsstring(ns_pasteboard_type_tiff))
	macos.msg_i64(pasteboard, 'clearContents')
	objects := macos.msg_id1(macos.get_class('NSArray'), 'arrayWithObject:', item)
	return darwin_msg_bool_id(pasteboard, 'writeObjects:', objects)
}

fn native_clipboard_text() ?string {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	pasteboard := general_pasteboard()
	if pasteboard == unsafe { nil } {
		return none
	}
	value := macos.msg_id1(pasteboard, 'stringForType:', macos.nsstring(ns_pasteboard_type_string))
	if value == unsafe { nil } {
		return none
	}
	return macos.utf8_string(value)
}

// macOS has no X11-style primary selection; both halves answer unsupported.
fn native_set_primary_text(_ string) bool {
	return false
}

fn native_primary_text() ?string {
	return none
}
