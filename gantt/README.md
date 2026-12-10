# gantt

Opt-in, pure-integer critical-path scheduling for Gantt charts, milestone timelines, and build or release planners, with no imports and no floating-point numbers.

A `Schedule` holds tasks (integer duration, optional earliest-start floor) and typed links (finish-to-start, start-to-start, finish-to-finish, start-to-finish) with zero, positive or negative lag; links that would create a cycle are refused when added. `solve` returns the makespan plus per-task early and late start and finish, total and free float, and a critical flag.

Ids (1 to 64 bytes) and titles (up to 256 bytes) are strict UTF-8 without control or bidirectional-control code points, U+2028 or U+2029, and ids also refuse white space. Durations and floors run from 0 to 1,000,000,000 and lags up to 1,000,000,000 either way. A schedule holds at most 512 tasks and 2,048 links (256 and 1,024 by default). Copies never alias. On a zero or decoded `Schedule`, `tasks()` and `links()` return empty arrays and every other call returns an error.

```v
import ui.gantt

fn main() {
	mut s := gantt.new()!
	for t in [gantt.TaskSpec{id: 'design', duration: 3}, gantt.TaskSpec{id: 'build', duration: 5},
		gantt.TaskSpec{id: 'docs', duration: 2}, gantt.TaskSpec{id: 'ship'}] {
		s.add_task(t)!
	}
	s.add_link(gantt.Link{from_id: 'design', to_id: 'build'})!
	s.add_link(gantt.Link{from_id: 'design', to_id: 'docs', kind: .start_to_start, lag: 1})!
	s.add_link(gantt.Link{from_id: 'build', to_id: 'ship'})!
	s.add_link(gantt.Link{from_id: 'docs', to_id: 'ship'})!
	plan := s.solve()!
	assert plan.makespan == 8
	assert plan.critical_ids == ['design', 'build', 'ship']
	assert plan.tasks[2].total_float == 5
}
```
