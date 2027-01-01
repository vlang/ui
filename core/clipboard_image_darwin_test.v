module ui

import macos
import os

const clipboard_test_gif = [u8(0x47), 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0, 0x80, 0, 0, 0xff,
	0, 0, 0, 0, 0, 0x2c, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 1, 0, 0x3b]

// A private pasteboard keeps the test away from what the user last copied.
fn test_pasteboard_set_image_replaces_contents_only_with_a_decoded_image() ! {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	dir := os.join_path(os.vtmp_dir(), 'ui-clipboard-image-${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	image := os.join_path(dir, 'pixel.gif')
	broken := os.join_path(dir, 'broken.png')
	os.write_file_array(image, clipboard_test_gif)!
	os.write_file(broken, 'not an image')!
	pasteboard := macos.msg_id(macos.get_class('NSPasteboard'), 'pasteboardWithUniqueName')
	defer {
		macos.msg_void(pasteboard, 'releaseGlobally')
	}
	tiff := macos.nsstring(ns_pasteboard_type_tiff)
	assert pasteboard_set_image(pasteboard, image)
	copied := macos.msg_id1(pasteboard, 'dataForType:', tiff)
	assert copied != unsafe { nil }
	assert macos.msg_u64(copied, 'length') > 0
	changes := macos.msg_i64(pasteboard, 'changeCount')
	assert !pasteboard_set_image(pasteboard, broken)
	assert !pasteboard_set_image(pasteboard, os.join_path(dir, 'missing.png'))
	assert !pasteboard_set_image(pasteboard, '')
	assert macos.msg_i64(pasteboard, 'changeCount') == changes
}
