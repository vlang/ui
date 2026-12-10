module main

import math
import ui

fn build_charts() ui.Element {
	return charts_screen(ui.bounds())
}

fn charts_screen(bounds ui.Rect) ui.Element {
	width := math.max(360.0, bounds.width)
	columns := if width >= 1000 {
		3
	} else if width >= 680 {
		2
	} else {
		1
	}
	card_width := (width - 16) / columns - 16
	mut children := []ui.Element{}
	for i, kind in [ui.ChartType.line, .bar, .scatter, .pie, .doughnut] {
		data := match kind {
			.scatter {
				ui.ChartData{
					datasets: [
						ui.ChartDataset{
							label:  'Observations'
							points: [ui.ChartPoint{1, 3}, ui.ChartPoint{2, 7}, ui.ChartPoint{3, 5},
								ui.ChartPoint{5, 12}, ui.ChartPoint{8, 9}]
						},
					]
				}
			}
			.pie, .doughnut {
				ui.ChartData{
					labels:   ['Desktop', 'Mobile', 'Tablet']
					datasets: [
						ui.ChartDataset{
							label: 'Visitors'
							data:  [f64(55), 35, 10]
						},
					]
				}
			}
			else {
				ui.ChartData{
					labels:   ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun']
					datasets: [
						ui.ChartDataset{
							label: 'Revenue'
							data:  [f64(12), 19, 15, 28, 22, 34]
						},
						ui.ChartDataset{
							label: 'Profit'
							data:  [f64(-3), 5, 2, 12, 8, 16]
						},
					]
				}
			}
		}

		children << ui.chart(
			id:      'chart_${kind}'
			frame:   ui.rect(16 + (i % columns) * (card_width + 16), 16 + (i / columns) * 330,
				card_width, 314)
			type:    kind
			data:    data
			options: ui.ChartOptions{
				title: '${kind} chart'
			}
		) or { panic(err) }
	}
	return ui.screen(0xf1f5f9, [
		ui.scroll('charts', ui.rect(0, 0, bounds.width, bounds.height), 0xf1f5f9, children),
	])
}

fn handle_chart_event(_event string) {}

fn main() {
	ui.run_window('UI Charts', 1080, 720, build_charts, handle_chart_event)
}
