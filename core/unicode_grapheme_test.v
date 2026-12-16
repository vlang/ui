module ui

// Generated from Unicode 18.0.0 GraphemeBreakTest.txt.
// Source: https://www.unicode.org/Public/18.0.0/ucd/auxiliary/GraphemeBreakTest.txt
//
// UNICODE LICENSE V3
//
// COPYRIGHT AND PERMISSION NOTICE
//
// Copyright (c) 1991-2026 Unicode, Inc.
//
// NOTICE TO USER: Carefully read the following legal agreement. BY
// DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
// SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
// TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
// DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.
//
// Permission is hereby granted, free of charge, to any person obtaining a
// copy of data files and any associated documentation (the "Data Files") or
// software and any associated documentation (the "Software") to deal in the
// Data Files or Software without restriction, including without limitation
// the rights to use, copy, modify, merge, publish, distribute, and/or sell
// copies of the Data Files or Software, and to permit persons to whom the
// Data Files or Software are furnished to do so, provided that either (a)
// this copyright and permission notice appear with all copies of the Data
// Files or Software, or (b) this copyright and permission notice appear in
// associated Documentation.
//
// THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
// KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
// MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
// THIRD PARTY RIGHTS.
//
// IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
// BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
// OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
// WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
// ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
// FILES OR SOFTWARE.
//
// Except as contained in this notice, the name of a copyright holder shall
// not be used in advertising or otherwise to promote the sale, use or other
// dealings in these Data Files or Software without prior written
// authorization of the copyright holder.

fn test_unicode_18_extended_grapheme_conformance() {
	assert grapheme_boundaries([u8(13), 13].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(13), 204, 136, 13].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(13), 10].bytestr()) == [0, 2]
	assert grapheme_boundaries([u8(13), 204, 136, 10].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(13), 0].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(13), 204, 136, 0].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(13), 224, 165, 141].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 224, 165, 141].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(13), 204, 128].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(13), 204, 136, 204, 128].bytestr()) == [0, 1, 5]
	assert grapheme_boundaries([u8(13), 226, 128, 140].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 226, 128, 140].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(13), 226, 128, 141].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 226, 128, 141].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(13), 240, 159, 135, 166].bytestr()) == [0, 1, 5]
	assert grapheme_boundaries([u8(13), 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		1,
		3,
		7,
	]
	assert grapheme_boundaries([u8(13), 219, 157].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(13), 204, 136, 219, 157].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(13), 224, 164, 131].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 224, 164, 131].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(13), 225, 132, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 225, 132, 128].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(13), 225, 133, 160].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 225, 133, 160].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(13), 225, 134, 168].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 225, 134, 168].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(13), 234, 176, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 234, 176, 128].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(13), 234, 176, 129].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 234, 176, 129].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(13), 225, 179, 181].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 225, 179, 181].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(13), 224, 164, 149].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(13), 204, 136, 224, 164, 149].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(13), 194, 169].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(13), 204, 136, 194, 169].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(13), 32].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(13), 204, 136, 32].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(13), 205, 184].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(13), 204, 136, 205, 184].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(10), 13].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(10), 204, 136, 13].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(10), 10].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(10), 204, 136, 10].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(10), 0].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(10), 204, 136, 0].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(10), 224, 165, 141].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 224, 165, 141].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(10), 204, 128].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(10), 204, 136, 204, 128].bytestr()) == [0, 1, 5]
	assert grapheme_boundaries([u8(10), 226, 128, 140].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 226, 128, 140].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(10), 226, 128, 141].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 226, 128, 141].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(10), 240, 159, 135, 166].bytestr()) == [0, 1, 5]
	assert grapheme_boundaries([u8(10), 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		1,
		3,
		7,
	]
	assert grapheme_boundaries([u8(10), 219, 157].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(10), 204, 136, 219, 157].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(10), 224, 164, 131].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 224, 164, 131].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(10), 225, 132, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 225, 132, 128].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(10), 225, 133, 160].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 225, 133, 160].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(10), 225, 134, 168].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 225, 134, 168].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(10), 234, 176, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 234, 176, 128].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(10), 234, 176, 129].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 234, 176, 129].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(10), 225, 179, 181].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 225, 179, 181].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(10), 224, 164, 149].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(10), 204, 136, 224, 164, 149].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(10), 194, 169].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(10), 204, 136, 194, 169].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(10), 32].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(10), 204, 136, 32].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(10), 205, 184].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(10), 204, 136, 205, 184].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(0), 13].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(0), 204, 136, 13].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(0), 10].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(0), 204, 136, 10].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(0), 0].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(0), 204, 136, 0].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(0), 224, 165, 141].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 224, 165, 141].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(0), 204, 128].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(0), 204, 136, 204, 128].bytestr()) == [0, 1, 5]
	assert grapheme_boundaries([u8(0), 226, 128, 140].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 226, 128, 140].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(0), 226, 128, 141].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 226, 128, 141].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(0), 240, 159, 135, 166].bytestr()) == [0, 1, 5]
	assert grapheme_boundaries([u8(0), 204, 136, 240, 159, 135, 166].bytestr()) == [0, 1, 3, 7]
	assert grapheme_boundaries([u8(0), 219, 157].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(0), 204, 136, 219, 157].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(0), 224, 164, 131].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 224, 164, 131].bytestr()) == [0, 1, 6]
	assert grapheme_boundaries([u8(0), 225, 132, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 225, 132, 128].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(0), 225, 133, 160].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 225, 133, 160].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(0), 225, 134, 168].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 225, 134, 168].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(0), 234, 176, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 234, 176, 128].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(0), 234, 176, 129].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 234, 176, 129].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(0), 225, 179, 181].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 225, 179, 181].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(0), 224, 164, 149].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(0), 204, 136, 224, 164, 149].bytestr()) == [0, 1, 3, 6]
	assert grapheme_boundaries([u8(0), 194, 169].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(0), 204, 136, 194, 169].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(0), 32].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(0), 204, 136, 32].bytestr()) == [0, 1, 3, 4]
	assert grapheme_boundaries([u8(0), 205, 184].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(0), 204, 136, 205, 184].bytestr()) == [0, 1, 3, 5]
	assert grapheme_boundaries([u8(224), 165, 141, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 224, 164, 149].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(224), 165, 141, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 165, 141, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 165, 141, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 13].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 13].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(204), 128, 10].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 10].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(204), 128, 0].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 0].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(204), 128, 224, 165, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 204, 128].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 204, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(204), 128, 226, 128, 140].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 226, 128, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 240, 159, 135, 166].bytestr()) == [0, 2, 6]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		4,
		8,
	]
	assert grapheme_boundaries([u8(204), 128, 219, 157].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 219, 157].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(204), 128, 224, 164, 131].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 225, 132, 128].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 225, 133, 160].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 225, 134, 168].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 234, 176, 128].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 234, 176, 129].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 225, 179, 181].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 224, 164, 149].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(204), 128, 194, 169].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 194, 169].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(204), 128, 32].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 32].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(204), 128, 205, 184].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(204), 128, 204, 136, 205, 184].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 140, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 140, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(226), 128, 140, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(226), 128, 141, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(226), 128, 141, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(226), 128, 141, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 13].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 13].bytestr()) == [
		0,
		6,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 10].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 10].bytestr()) == [
		0,
		6,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 0].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 0].bytestr()) == [0, 6, 7]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 224, 165, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 204, 128].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 226, 128, 140].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 226, 128, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 240, 159, 135, 166].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		6,
		10,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 219, 157].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 219, 157].bytestr()) == [
		0,
		6,
		8,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 224, 164, 131].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 225, 132, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 225, 133, 160].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 225, 134, 168].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 234, 176, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 234, 176, 129].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 225, 179, 181].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 224, 164, 149].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 194, 169].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 194, 169].bytestr()) == [
		0,
		6,
		8,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 32].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 32].bytestr()) == [
		0,
		6,
		7,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 205, 184].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 204, 136, 205, 184].bytestr()) == [
		0,
		6,
		8,
	]
	assert grapheme_boundaries([u8(219), 157, 13].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 13].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(219), 157, 10].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 10].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(219), 157, 0].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 0].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(219), 157, 224, 165, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 204, 128].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 204, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(219), 157, 226, 128, 140].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 226, 128, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 240, 159, 135, 166].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		4,
		8,
	]
	assert grapheme_boundaries([u8(219), 157, 219, 157].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 219, 157].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(219), 157, 224, 164, 131].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 225, 132, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 225, 133, 160].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 225, 134, 168].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 234, 176, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 234, 176, 129].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 225, 179, 181].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 224, 164, 149].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(219), 157, 194, 169].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 194, 169].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(219), 157, 32].bytestr()) == [0, 3]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 32].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(219), 157, 205, 184].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(219), 157, 204, 136, 205, 184].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 131, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 131, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 164, 131, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 225, 132, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 225, 133, 160].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 234, 176, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 234, 176, 129].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 132, 128, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 132, 128, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 225, 133, 160].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 225, 134, 168].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 133, 160, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 133, 160, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 133, 160, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 225, 134, 168].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 134, 168, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 134, 168, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 134, 168, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 225, 133, 160].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 225, 134, 168].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 128, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(234), 176, 128, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 225, 134, 168].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(234), 176, 129, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(234), 176, 129, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 224, 164, 149].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(225), 179, 181, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 13].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 10].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 0].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 204, 128].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 219, 157].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		5,
		8,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 194, 169].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(224), 164, 149, 204, 136, 205, 184].bytestr()) == [
		0,
		5,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 13].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 13].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(194), 169, 10].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 10].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(194), 169, 0].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 0].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(194), 169, 224, 165, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 204, 128].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 204, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(194), 169, 226, 128, 140].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 226, 128, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 240, 159, 135, 166].bytestr()) == [0, 2, 6]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		4,
		8,
	]
	assert grapheme_boundaries([u8(194), 169, 219, 157].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 219, 157].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(194), 169, 224, 164, 131].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 225, 132, 128].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 225, 133, 160].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 225, 134, 168].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 234, 176, 128].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 234, 176, 129].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 225, 179, 181].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 224, 164, 149].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(194), 169, 194, 169].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 194, 169].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(194), 169, 32].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 32].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(194), 169, 205, 184].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(194), 169, 204, 136, 205, 184].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(32), 13].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(32), 204, 136, 13].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(32), 10].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(32), 204, 136, 10].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(32), 0].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(32), 204, 136, 0].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(32), 224, 165, 141].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 224, 165, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(32), 204, 128].bytestr()) == [0, 3]
	assert grapheme_boundaries([u8(32), 204, 136, 204, 128].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(32), 226, 128, 140].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 226, 128, 140].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(32), 226, 128, 141].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 226, 128, 141].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(32), 240, 159, 135, 166].bytestr()) == [0, 1, 5]
	assert grapheme_boundaries([u8(32), 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		3,
		7,
	]
	assert grapheme_boundaries([u8(32), 219, 157].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(32), 204, 136, 219, 157].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(32), 224, 164, 131].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 224, 164, 131].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(32), 225, 132, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 225, 132, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(32), 225, 133, 160].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 225, 133, 160].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(32), 225, 134, 168].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 225, 134, 168].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(32), 234, 176, 128].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 234, 176, 128].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(32), 234, 176, 129].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 234, 176, 129].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(32), 225, 179, 181].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 225, 179, 181].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(32), 224, 164, 149].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(32), 204, 136, 224, 164, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(32), 194, 169].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(32), 204, 136, 194, 169].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(32), 32].bytestr()) == [0, 1, 2]
	assert grapheme_boundaries([u8(32), 204, 136, 32].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(32), 205, 184].bytestr()) == [0, 1, 3]
	assert grapheme_boundaries([u8(32), 204, 136, 205, 184].bytestr()) == [0, 3, 5]
	assert grapheme_boundaries([u8(205), 184, 13].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 13].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(205), 184, 10].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 10].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(205), 184, 0].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 0].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(205), 184, 224, 165, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 224, 165, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 204, 128].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 204, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(205), 184, 226, 128, 140].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 226, 128, 140].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 226, 128, 141].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 226, 128, 141].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 240, 159, 135, 166].bytestr()) == [0, 2, 6]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 240, 159, 135, 166].bytestr()) == [
		0,
		4,
		8,
	]
	assert grapheme_boundaries([u8(205), 184, 219, 157].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 219, 157].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(205), 184, 224, 164, 131].bytestr()) == [0, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 224, 164, 131].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 225, 132, 128].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 225, 132, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 225, 133, 160].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 225, 133, 160].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 225, 134, 168].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 225, 134, 168].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 234, 176, 128].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 234, 176, 128].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 234, 176, 129].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 234, 176, 129].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 225, 179, 181].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 225, 179, 181].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 224, 164, 149].bytestr()) == [0, 2, 5]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 224, 164, 149].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(205), 184, 194, 169].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 194, 169].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(205), 184, 32].bytestr()) == [0, 2, 3]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 32].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(205), 184, 205, 184].bytestr()) == [0, 2, 4]
	assert grapheme_boundaries([u8(205), 184, 204, 136, 205, 184].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(13), 10, 97, 10, 204, 136].bytestr()) == [0, 2, 3, 4, 6]
	assert grapheme_boundaries([u8(97), 204, 136].bytestr()) == [0, 3]
	assert grapheme_boundaries([u8(32), 226, 128, 141, 217, 134].bytestr()) == [0, 4, 6]
	assert grapheme_boundaries([u8(217), 134, 226, 128, 141, 32].bytestr()) == [0, 5, 6]
	assert grapheme_boundaries([u8(225), 132, 128, 225, 132, 128].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(234), 176, 128, 225, 134, 168, 225, 132, 128].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(234), 176, 129, 225, 134, 168, 225, 132, 128].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 159, 135, 166, 240, 159, 135, 167, 240, 159, 135, 168,
		98].bytestr()) == [0, 8, 12, 13]
	assert grapheme_boundaries([u8(97), 240, 159, 135, 166, 240, 159, 135, 167, 240, 159, 135,
		168, 98].bytestr()) == [0, 1, 9, 13, 14]
	assert grapheme_boundaries([u8(97), 240, 159, 135, 166, 240, 159, 135, 167, 226, 128, 141,
		240, 159, 135, 168, 98].bytestr()) == [0, 1, 12, 16, 17]
	assert grapheme_boundaries([u8(97), 240, 159, 135, 166, 226, 128, 141, 240, 159, 135, 167,
		240, 159, 135, 168, 98].bytestr()) == [0, 1, 8, 16, 17]
	assert grapheme_boundaries([u8(97), 240, 159, 135, 166, 240, 159, 135, 167, 240, 159, 135,
		168, 240, 159, 135, 169, 98].bytestr()) == [0, 1, 9, 17, 18]
	assert grapheme_boundaries([u8(97), 226, 128, 141].bytestr()) == [0, 4]
	assert grapheme_boundaries([u8(97), 204, 136, 98].bytestr()) == [0, 3, 4]
	assert grapheme_boundaries([u8(97), 224, 164, 131, 98].bytestr()) == [0, 4, 5]
	assert grapheme_boundaries([u8(97), 216, 128, 98].bytestr()) == [0, 1, 4]
	assert grapheme_boundaries([u8(240), 159, 145, 182, 240, 159, 143, 191, 240, 159, 145, 182].bytestr()) == [
		0,
		8,
		12,
	]
	assert grapheme_boundaries([u8(97), 240, 159, 143, 191, 240, 159, 145, 182].bytestr()) == [
		0,
		5,
		9,
	]
	assert grapheme_boundaries([u8(97), 240, 159, 143, 191, 240, 159, 145, 182, 226, 128, 141,
		240, 159, 155, 145].bytestr()) == [0, 5, 16]
	assert grapheme_boundaries([u8(240), 159, 145, 182, 240, 159, 143, 191, 204, 136, 226, 128,
		141, 240, 159, 145, 182, 240, 159, 143, 191].bytestr()) == [0, 21]
	assert grapheme_boundaries([u8(240), 159, 155, 145, 226, 128, 141, 240, 159, 155, 145].bytestr()) == [
		0,
		11,
	]
	assert grapheme_boundaries([u8(97), 226, 128, 141, 240, 159, 155, 145].bytestr()) == [
		0,
		4,
		8,
	]
	assert grapheme_boundaries([u8(226), 156, 129, 226, 128, 141, 226, 156, 129].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(97), 226, 128, 141, 226, 156, 129].bytestr()) == [
		0,
		4,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 164, 164].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 165, 141, 224, 164, 164].bytestr()) == [
		0,
		9,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 165, 141, 224, 165, 141, 224, 164, 164].bytestr()) == [
		0,
		12,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 165, 141, 226, 128, 141, 224, 164, 164].bytestr()) == [
		0,
		12,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 164, 188, 226, 128, 141, 224, 165, 141,
		224, 164, 164].bytestr()) == [0, 15]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 164, 188, 224, 165, 141, 226, 128, 141,
		224, 164, 164].bytestr()) == [0, 15]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 165, 141, 224, 164, 164, 224, 165, 141,
		224, 164, 175].bytestr()) == [0, 15]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 165, 141, 97].bytestr()) == [
		0,
		6,
		7,
	]
	assert grapheme_boundaries([u8(97), 224, 165, 141, 224, 164, 164].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(63), 224, 165, 141, 224, 164, 164].bytestr()) == [
		0,
		7,
	]
	assert grapheme_boundaries([u8(224), 164, 149, 224, 165, 141, 224, 165, 141, 224, 164, 164].bytestr()) == [
		0,
		12,
	]
	assert grapheme_boundaries([u8(224), 170, 184, 224, 171, 187, 224, 171, 141, 224, 170, 184,
		224, 171, 187].bytestr()) == [0, 15]
	assert grapheme_boundaries([u8(225), 128, 153, 225, 128, 185, 225, 128, 152, 225, 128, 172,
		225, 128, 183].bytestr()) == [0, 9, 15]
	assert grapheme_boundaries([u8(225), 128, 132, 225, 128, 186, 225, 128, 185, 225, 128, 145,
		225, 128, 185, 225, 128, 145].bytestr()) == [0, 18]
	assert grapheme_boundaries([u8(225), 172, 146, 225, 172, 129, 225, 172, 178, 225, 173, 132,
		225, 172, 175, 225, 172, 178, 225, 173, 132, 225, 172, 162, 225, 173, 132, 225, 172, 172,
		225, 172, 178, 225, 173, 132, 225, 172, 162, 225, 172, 184].bytestr()) == [0, 6, 15, 30,
		42]
	assert grapheme_boundaries([u8(225), 158, 159, 225, 159, 146, 225, 158, 143, 225, 159, 146,
		225, 158, 154, 225, 158, 184].bytestr()) == [0, 18]
	assert grapheme_boundaries([u8(225), 172, 166, 225, 172, 151, 225, 173, 132, 225, 172, 147].bytestr()) == [
		0,
		3,
		12,
	]
	assert grapheme_boundaries([u8(225), 172, 167, 225, 172, 147, 225, 173, 132, 225, 172, 139,
		225, 172, 139, 225, 172, 132].bytestr()) == [0, 3, 12, 18]
	assert grapheme_boundaries([u8(225), 158, 149, 225, 159, 146, 225, 158, 175, 225, 158, 152].bytestr()) == [
		0,
		9,
		12,
	]
	assert grapheme_boundaries([u8(225), 158, 160, 225, 159, 146, 225, 158, 171, 225, 158, 145,
		225, 159, 144, 225, 158, 153].bytestr()) == [0, 9, 15, 18]
	assert grapheme_boundaries([u8(225), 172, 133, 225, 173, 132, 225, 172, 179, 225, 172, 131].bytestr()) == [
		0,
		12,
	]
	assert grapheme_boundaries([u8(224), 179, 177, 224, 178, 149].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 179, 178, 224, 178, 171].bytestr()) == [0, 3, 6]
	assert grapheme_boundaries([u8(224), 179, 177, 224, 178, 149, 224, 178, 191].bytestr()) == [
		0,
		3,
		9,
	]
	assert grapheme_boundaries([u8(225), 179, 181, 224, 166, 149].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 179, 182, 224, 166, 170].bytestr()) == [0, 6]
	assert grapheme_boundaries([u8(225), 179, 181, 226, 128, 140, 224, 166, 149].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(225), 179, 182, 226, 128, 140, 224, 166, 170].bytestr()) == [
		0,
		6,
		9,
	]
	assert grapheme_boundaries([u8(240), 145, 168, 186, 240, 145, 168, 139].bytestr()) == [
		0,
		8,
	]
}

const grapheme_stepper_samples = [
	'',
	'hello',
	'a\U0001f642b',
	'e\u0301clair',
	'A\r\nB\r\n',
	'\U0001f468\u200d\U0001f469\u200d\U0001f467\u200d\U0001f466',
	'\U0001f469\U0001f3fd\u200d\U0001f4bb',
	'\U0001f1fa\U0001f1f8\U0001f1ef\U0001f1f5\U0001f1eb\U0001f1f7',
	'\U0001f1fa\U0001f1f8\U0001f1fa',
	'\u0915\u094d\u0937',
	'\u0915\u094d\u200d\u0937',
	'\u0600ab',
	'\ud55c\uae00\u1100\u1161\u11a8',
	'a\u0301\u0327b\r\n\U0001f1fa\U0001f1f8\U0001f468\u200d\U0001f469\u200d\U0001f467\u200d\U0001f466\u0915\u094d\u0937z',
]!

// grapheme_rune_bounds converts the byte boundaries of a full-string scan into
// rune offsets, the reference for the rune steppers.
fn grapheme_rune_bounds(s string) []int {
	byte_bounds := grapheme_boundaries(s)
	mut bounds := []int{}
	mut byte_pos := 0
	mut bi := 0
	for ri, ch in s.runes() {
		if bi < byte_bounds.len && byte_bounds[bi] == byte_pos {
			bounds << ri
			bi++
		}
		byte_pos += ch.str().len
	}
	bounds << s.runes().len
	return bounds
}

fn test_grapheme_local_rune_steppers_match_full_boundaries_on_complex_clusters() {
	for s in grapheme_stepper_samples {
		runes := s.runes()
		expected_rune_bounds := grapheme_rune_bounds(s)
		for pos in 0 .. runes.len + 1 {
			mut exp_prev := 0
			for b in expected_rune_bounds {
				if b < pos {
					exp_prev = b
				}
			}
			mut exp_next := runes.len
			for b in expected_rune_bounds {
				if b > pos {
					exp_next = b
					break
				}
			}
			assert prev_grapheme_rune(s, pos) == exp_prev
			assert next_grapheme_rune(s, pos) == exp_next
		}
	}
	assert prev_grapheme_rune('abc', -5) == 0
	assert prev_grapheme_rune('abc', 99) == 2
	assert next_grapheme_rune('abc', -5) == 1
	assert next_grapheme_rune('abc', 99) == 3
}

fn test_grapheme_multi_cluster_steps_match_full_boundaries() {
	deltas := [min_int, -3, -2, 0, 2, 3, max_int]
	for s in grapheme_stepper_samples {
		runes := s.runes()
		bounds := grapheme_rune_bounds(s)
		for pos in 0 .. runes.len + 1 {
			after := bounds.filter(it > pos)
			before := bounds.filter(it < pos)
			for delta in deltas {
				expected := if delta > 0 {
					if delta > after.len { runes.len } else { after[delta - 1] }
				} else if delta < 0 {
					if delta < -before.len { 0 } else { before[before.len + delta] }
				} else {
					pos
				}
				assert step_grapheme_rune_in(runes, pos, delta) == expected
			}
		}
	}
	// No two neighbors in a run of Hangul syllables lack a grapheme property,
	// so these moves rescan the whole run; they still land on the right cluster.
	mut hangul := text_editor('\uac00'.repeat(3000))
	hangul.set_caret(0)
	hangul.move_caret(max_int, false)
	assert hangul.selection.caret == 3000
	hangul.move_caret(-1000, false)
	assert hangul.selection.caret == 2000
	hangul.move_caret(500, true)
	assert hangul.selection == TextSelection{
		anchor: 2000
		caret:  2500
	}
}

fn test_grapheme_boundaries_handles_empty_and_invalid_utf8() {
	assert grapheme_boundaries('') == [0]
	invalid := [u8(`a`), 0xff, 0x80, 0xc0, 0xaf, `b`].bytestr()
	assert grapheme_boundaries(invalid) == [0, 1, 2, 3, 4, 5, 6]
	truncated := [u8(`a`), 0xe2, 0x82].bytestr()
	assert grapheme_boundaries(truncated) == [0, 1, 2, 3]
	// A bad byte is read as U+FFFD, the code point string.runes() gives the
	// editor, so a combining mark after it joins it (GB9) as after a real U+FFFD.
	bad_then_mark := [u8(0xff), 0xcc, 0x81].bytestr()
	assert bad_then_mark.runes() == [rune(0xfffd), 0x301]
	assert grapheme_boundaries(bad_then_mark) == [0, 3]
	assert grapheme_boundaries('\ufffd\u0301') == [0, 5]
	assert next_grapheme_rune(bad_then_mark, 0) == 2
	// Likewise a Prepend character before a bad byte joins it (GB9b).
	prepend_then_bad := [u8(0xd8), 0x80, 0xff].bytestr()
	assert prepend_then_bad.runes() == [rune(0x600), 0xfffd]
	assert grapheme_boundaries(prepend_then_bad) == [0, 3]
	assert grapheme_boundaries('\u0600\ufffd') == [0, 5]
	assert next_grapheme_rune(prepend_then_bad, 0) == 2
}

fn test_text_editor_moves_and_deletes_by_extended_grapheme_cluster() {
	// Combining mark: e + combining acute accent is 2 runes, 1 grapheme cluster.
	mut combining := text_editor('Ae\u0301B')
	assert rune_len(combining.text) == 4
	combining.move_caret(-1, false)
	assert combining.selection.caret == 3
	combining.move_caret(-1, false)
	assert combining.selection.caret == 1
	combining.move_caret(1, false)
	assert combining.selection.caret == 3
	combining_deleted := combining.backspace()
	assert combining_deleted
	assert combining.text == 'AB'
	assert combining.selection.caret == 1

	// ZWJ emoji sequence: family emoji is 7 runes, 1 grapheme cluster.
	mut family := text_editor('x\U0001f468\u200d\U0001f469\u200d\U0001f467\u200d\U0001f466y')
	family.set_caret(rune_len(family.text) - 1)
	family_deleted := family.backspace()
	assert family_deleted
	assert family.text == 'xy'
	assert family.selection.caret == 1

	// Forward delete removes the entire cluster, including regional indicator flags and CRLF.
	mut flag := text_editor('\U0001f1fa\U0001f1f8!')
	flag.set_caret(0)
	flag_deleted := flag.delete_forward()
	assert flag_deleted
	assert flag.text == '!'
	assert flag.selection.caret == 0

	mut crlf := text_editor('A\r\nB')
	crlf.set_caret(1)
	crlf_deleted := crlf.delete_forward()
	assert crlf_deleted
	assert crlf.text == 'AB'
	assert crlf.selection.caret == 1

	// Indic conjunct (Devanagari ka + virama + ssa): 3 runes, 1 grapheme cluster.
	mut indic := text_editor('\u0915\u094d\u0937x')
	indic.set_caret(0)
	indic.move_caret(1, true)
	assert indic.selection == TextSelection{
		anchor: 0
		caret:  3
	}
	indic_deleted := indic.backspace()
	assert indic_deleted
	assert indic.text == 'x'
	assert indic.selection.caret == 0

	// Multi-step delta moves by grapheme clusters, not raw runes.
	mut multi := text_editor('e\u0301\U0001f1fa\U0001f1f8x')
	multi.set_caret(0)
	multi.move_caret(2, false)
	assert multi.selection.caret == 4
	multi.move_caret(-2, false)
	assert multi.selection.caret == 0
}

fn test_text_editor_interior_caret_selection_collapse_and_extreme_deltas() {
	// Interior caret deletion removes the entire enclosing cluster without leaving orphans.
	for backwards in [true, false] {
		mut combining := text_editor('Ae\u0301B')
		combining.set_caret(2)
		deleted := if backwards { combining.backspace() } else { combining.delete_forward() }
		assert deleted
		assert combining.text == 'AB'
		assert combining.selection.caret == 1
	}

	mut family := text_editor('\U0001f468\u200d\U0001f469\u200d\U0001f467')
	family.set_caret(3)
	family_deleted := family.backspace()
	assert family_deleted
	assert family.text == ''
	assert family.selection.caret == 0

	// Deleting a separator joins two regional indicators into one flag; next backspace deletes both.
	mut joined := text_editor('\U0001f1faX\U0001f1f8')
	joined.set_caret(2)
	separator_deleted := joined.backspace()
	assert separator_deleted
	assert joined.text == '\U0001f1fa\U0001f1f8'
	flag_deleted := joined.backspace()
	assert flag_deleted
	assert joined.text == ''
	assert joined.selection.caret == 0

	// Collapsing a selection with an interior endpoint snaps outward to the enclosing boundary.
	mut collapse_right := text_editor('Ae\u0301B')
	collapse_right.set_selection(0, 2)
	collapse_right.move_caret(1, false)
	assert collapse_right.selection == TextSelection{
		anchor: 3
		caret:  3
	}

	mut collapse_left := text_editor('Ae\u0301B')
	collapse_left.set_selection(2, 4)
	collapse_left.move_caret(-1, false)
	assert collapse_left.selection == TextSelection{
		anchor: 1
		caret:  1
	}

	// Extreme deltas (including min_int) never overflow.
	mut extreme := text_editor('Ae\u0301B')
	extreme.set_caret(4)
	extreme.move_caret(min_int, false)
	assert extreme.selection.caret == 0
	extreme.move_caret(max_int, false)
	assert extreme.selection.caret == 4
}

fn test_text_editor_backspace_and_delete_widen_a_selection_to_whole_clusters() {
	// Up/Down keep a rune column and a click picks a code point, so a selection
	// end can land inside a cluster; Backspace and Delete take the whole cluster.
	for backwards in [true, false] {
		for anchor_first in [true, false] {
			mut tail := text_editor('abc\ne\u0301x')
			if anchor_first {
				tail.set_selection(1, 5)
			} else {
				tail.set_selection(5, 1)
			}
			tail_deleted := if backwards { tail.backspace() } else { tail.delete_forward() }
			assert tail_deleted
			assert tail.text == 'ax'
			assert tail.selection == TextSelection{
				anchor: 1
				caret:  1
			}

			mut both := text_editor('e\u0301\U0001f1fa\U0001f1f8y')
			if anchor_first {
				both.set_selection(1, 3)
			} else {
				both.set_selection(3, 1)
			}
			both_deleted := if backwards { both.backspace() } else { both.delete_forward() }
			assert both_deleted
			assert both.text == 'y'
			assert both.selection.caret == 0
		}
	}
	// A selection whose ends already sit on cluster boundaries is deleted as is.
	mut exact := text_editor('Ae\u0301B')
	exact.set_selection(1, 3)
	exact_deleted := exact.backspace()
	assert exact_deleted
	assert exact.text == 'AB'
	assert exact.selection.caret == 1
}
