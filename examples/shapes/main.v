module main

import math
import ui

fn build() ui.Element {
	mut points := []ui.PathPoint{}
	for i in 0 .. 40 {
		x := f64(i) * 10
		points << ui.path_point(x, 80 + 50 * math.sin(f64(i) / 4) + f64(i % 3) * 6)
	}
	mut area := ui.path_smooth(points)
	area << ui.path_line_to(390, 160)
	area << ui.path_line_to(0, 160)
	area << ui.path_close()
	mut children := []ui.Element{}
	children << ui.shape('area', ui.rect(20, 20, 400, 160), area, ui.ShapeStyle{
		fill:         u32(0x3b82f6)
		fill_opacity: 0.25
	})
	children << ui.shape('line', ui.rect(20, 20, 400, 160), ui.path_smooth(points), ui.ShapeStyle{
		stroke:       u32(0x2563eb)
		stroke_width: 2.5
	})
	// Pie and doughnut slices.
	colors := [u32(0xef4444), 0xf59e0b, 0x10b981, 0x6366f1]
	mut a := -math.pi / 2
	for i, frac in [0.4, 0.25, 0.2, 0.15] {
		b := a + frac * 2 * math.pi
		children << ui.shape('pie${i}', ui.rect(450, 20, 160, 160), ui.path_sector(80, 80, 70, a, b), ui.ShapeStyle{
			fill:         colors[i]
			stroke:       u32(0xffffff)
			stroke_width: 2
		})
		children << ui.shape('ring${i}', ui.rect(630, 20, 160, 160), ui.path_annular_sector(80, 80, 40, 70, a + 0.02, b - 0.02), ui.ShapeStyle{
			fill: colors[i]
		})
		a = b
	}
	// Radar polygon, star (even-odd hole), rounded rect outline, polyline joins.
	mut radar := []ui.PathPoint{}
	for i, r in [60.0, 40, 70, 30, 55, 45] {
		t := -math.pi / 2 + f64(i) * math.pi / 3
		radar << ui.path_point(80 + r * math.cos(t), 80 + r * math.sin(t))
	}
	children << ui.shape('radar', ui.rect(20, 200, 160, 160), ui.path_polyline(radar, true), ui.ShapeStyle{
		fill:         u32(0x8b5cf6)
		fill_opacity: 0.35
		stroke:       u32(0x7c3aed)
		stroke_width: 2
	})
	mut star := []ui.PathPoint{}
	for i in 0 .. 5 {
		t := -math.pi / 2 + f64(i * 2) * 2 * math.pi / 5
		star << ui.path_point(80 + 70 * math.cos(t), 80 + 70 * math.sin(t))
	}
	children << ui.shape('star', ui.rect(200, 200, 160, 160), ui.path_polyline(star, true), ui.ShapeStyle{
		fill:      u32(0xf59e0b)
		fill_rule: .even_odd
	})
	children << ui.shape('rr', ui.rect(380, 200, 160, 160), ui.path_rounded_rect(ui.rect(10, 10, 140, 140), 24), ui.ShapeStyle{
		stroke:       u32(0x0f172a)
		stroke_width: 4
	})
	zig := [ui.path_point(10, 140), ui.path_point(50, 20), ui.path_point(90, 140),
		ui.path_point(130, 20)]
	children << ui.shape('zigm', ui.rect(560, 200, 140, 160), ui.path_polyline(zig, false), ui.ShapeStyle{
		stroke:       u32(0x0ea5e9)
		stroke_width: 10
		line_join:    .miter
		line_cap:     .butt
	})
	children << ui.shape('zigr', ui.rect(700, 200, 140, 160), ui.path_polyline(zig, false), ui.ShapeStyle{
		stroke:       u32(0x14b8a6)
		stroke_width: 10
	})
	// Candlesticks: a wick line and a body rect each.
	for i, c in [[40.0, 90, 30, 110], [90.0, 60, 50, 100], [60.0, 120, 40, 130], [120.0, 100, 90,
		140]] {
		x := 20 + f64(i) * 40
		up := c[1] > c[0]
		col := if up { u32(0x16a34a) } else { u32(0xdc2626) }
		children << ui.shape('wick${i}', ui.rect(20, 380, 200, 160), ui.path_polyline([
			ui.path_point(x, 160 - c[3]),
			ui.path_point(x, 160 - c[2]),
		], false), ui.ShapeStyle{
			stroke:       col
			stroke_width: 1.5
			line_cap:     .butt
		})
		top := 160 - math.max(c[0], c[1])
		children << ui.shape('body${i}', ui.rect(20, 380, 200, 160), ui.path_rect(ui.rect(x - 8, top, 16, math.abs(c[1] - c[0]))), ui.ShapeStyle{
			fill: col
		})
	}
	// A sankey ribbon.
	ribbon := [ui.path_move_to(0, 20), ui.path_cubic_to(100, 20, 100, 90, 200, 90),
		ui.path_line_to(200, 140), ui.path_cubic_to(100, 140, 100, 60, 0, 60), ui.path_close()]
	children << ui.shape('ribbon', ui.rect(260, 380, 200, 160), ribbon, ui.ShapeStyle{
		fill:         u32(0x06b6d4)
		fill_opacity: 0.4
	})
	return ui.screen(0xffffff, children)
}

fn on_event(_ string) {}

fn main() {
	ui.run_window('Shapes', 860, 560, build, on_event)
}
