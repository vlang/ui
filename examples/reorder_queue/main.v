module main

import ui

const queue_width = 560
const queue_height = 470
const queue_id = 'queue'
const queue_frame = ui.rect(24, 84, 512, 300)
const queue_card_height = 52

// Each job is keyed, so the queue keeps a job's native state as the job moves.
pub struct PrintJob {
pub:
	key   string
	title string
	pages int
}

@[heap]
pub struct QueueDemo {
pub mut:
	jobs   []PrintJob
	state  ui.ReorderState
	offset f64
	status string
}

const queue_demo_state = &QueueDemo{}

fn initial_queue() QueueDemo {
	return QueueDemo{
		jobs:   [
			PrintJob{
				key:   'report'
				title: 'Quarterly report.pdf'
				pages: 24
			},
			PrintJob{
				key:   'invoice'
				title: 'Invoice 2041.pdf'
				pages: 2
			},
			PrintJob{
				key:   'poster'
				title: 'Summer poster.png'
				pages: 1
			},
			PrintJob{
				key:   'manual'
				title: 'Printer manual.pdf'
				pages: 96
			},
			PrintJob{
				key:   'agenda'
				title: 'Board agenda.docx'
				pages: 6
			},
			PrintJob{
				key:   'labels'
				title: 'Shipping labels.pdf'
				pages: 4
			},
			PrintJob{
				key:   'notes'
				title: 'Meeting notes.txt'
				pages: 3
			},
		]
		status: 'Drag a job to move it, or select it and press Alt+Up or Alt+Down.'
	}
}

fn job_card(job PrintJob) ui.Element {
	card := ui.view('card_${job.key}', ui.rect(0, 0, queue_frame.width, queue_card_height),
		ui.BoxStyle{
			bg:            0xffffff
			radius:        8
			border_color:  0xcbd5e1
			border_left:   1
			border_top:    1
			border_right:  1
			border_bottom: 1
		}, [
			ui.label('', job.title, ui.rect(16, 9, 340, 20), ui.TextStyle{
				color: 0x172033
				size:  14
				bold:  true
			}),
			ui.label('', '${job.pages} pages', ui.rect(16, 29, 340, 18), ui.TextStyle{
				color: 0x64748b
				size:  12
			}),
			ui.button('remove_${job.key}', 'Remove', ui.rect(412, 12, 84, 28), ui.BoxStyle{
				bg:     0xfee2e2
				radius: 6
			}, ui.TextStyle{
				color: 0xb91c1c
				size:  12
				align: .center
			}),
		])
	return ui.Element{
		...card
		key: job.key
	}
}

fn (app QueueDemo) config() ui.ReorderConfig {
	mut items := []ui.Element{cap: app.jobs.len}
	for job in app.jobs {
		items << job_card(job)
	}
	return ui.ReorderConfig{
		id:                  queue_id
		frame:               queue_frame
		items:               items
		state:               app.state
		gap:                 8
		padding:             4
		offset:              app.offset
		accessibility_label: 'Print queue'
	}
}

fn (app QueueDemo) title_of(key string) string {
	for job in app.jobs {
		if job.key == key {
			return job.title
		}
	}
	return key
}

fn (mut app QueueDemo) remove(key string) {
	for index, job in app.jobs {
		if job.key == key {
			app.jobs.delete(index)
			app.status = 'Removed ${job.title}.'
			if app.state.active == key {
				app.state = ui.ReorderState{}
			}
			return
		}
	}
}

// apply stores a step from the queue. The caller rebuilds afterwards.
fn (mut app QueueDemo) apply(step ui.ReorderStep) {
	app.state = step.state
	if step.moved {
		app.jobs = ui.reorder_move(app.jobs, step.from, step.to)
		app.status = 'Moved ${app.title_of(step.state.active)} to position ${step.to + 1}.'
	} else if step.clicked.len > 0 {
		app.status = 'Selected ${app.title_of(step.clicked)}. Alt+Up and Alt+Down move it.'
	}
}

fn (mut app QueueDemo) handle_event(event string) {
	if event.starts_with('remove_') {
		app.remove(event['remove_'.len..])
		return
	}
	if step := ui.reorder_update(app.config(), event) {
		app.apply(step)
	}
}

fn (mut app QueueDemo) handle_key(event ui.KeyEvent) ?ui.ReorderStep {
	step := ui.reorder_key(app.config(), event)?
	app.apply(step)
	return step
}

fn build_queue_screen() ui.Element {
	app := unsafe { queue_demo_state }
	container := ui.reorder_container(app.config()) or {
		eprintln('queue failed: ${err}')
		return ui.screen(0xf1f5f9, [])
	}
	return ui.screen(0xf1f5f9, [
		ui.label('title', 'Print queue', ui.rect(24, 20, 512, 28), ui.TextStyle{
			color: 0x172033
			size:  20
			bold:  true
		}),
		ui.label('hint', 'Drag a job to reorder it. Remove takes it out of the queue.',
			ui.rect(24, 52, 512, 20), ui.TextStyle{
				color: 0x64748b
				size:  12
			}),
		container,
		ui.label('status', app.status, ui.rect(24, 402, 512, 20), ui.TextStyle{
			color: 0x172033
			size:  13
		}),
	])
}

fn handle_queue_event(event string) {
	mut app := unsafe { queue_demo_state }
	app.handle_event(event)
	ui.refresh()
}

fn handle_queue_key(event ui.KeyEvent) {
	mut app := unsafe { queue_demo_state }
	step := app.handle_key(event) or { return }
	ui.consume_key()
	if step.reveal {
		if offset := ui.reorder_reveal_offset(app.config(), app.state.active) {
			ui.scroll_to_offset(ui.reorder_scroll_id(queue_id), offset)
		}
	}
	ui.refresh()
}

fn handle_queue_scroll(id string) {
	if id == ui.reorder_scroll_id(queue_id) {
		mut app := unsafe { queue_demo_state }
		app.offset = ui.scroll_offset(id)
	}
}

fn main() {
	mut app := unsafe { queue_demo_state }
	unsafe {
		*app = initial_queue()
	}
	ui.on_scroll(handle_queue_scroll)
	ui.on_key_event(handle_queue_key)
	ui.run_window('Print Queue', queue_width, queue_height, build_queue_screen,
		handle_queue_event)
}
