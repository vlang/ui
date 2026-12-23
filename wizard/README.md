# wizard
An opt-in state model for conditional multi-step forms. It renders nothing: pass its active steps and current index to `stepper` to show the position, or draw your own step views. `stepper` marks every item before the current one as completed, so use `StepState.completed` to show validation status.

```v
import ui.wizard

fn main() {
	mut w := wizard.new()!
	w.add_step(id: 'plan', title: 'Choose a plan', depends_on: ['plan'])!
	team := [wizard.Condition{'plan', .eq, 'team'}]
	w.add_step(id: 'team', title: 'Name your team', conditions: team)!
	w.add_step(id: 'confirm', title: 'Confirm', depends_on: ['plan'])!
	w.set_answer('plan', 'team')!
	w.mark_complete('plan', true)!
	w.next()! // moves to "team"
	w.set_answer('plan', 'solo')! // closes "team" and reopens "plan"
	assert w.progress().current_id == 'confirm'
	w.mark_complete('plan', true)!
	w.mark_complete('confirm', true)!
	w.submit()!
}
```

Declaration order is navigation order. A step is active when all of its conditions hold, and `neq` also holds while the key is unanswered. Answers given in a branch that later closes are kept. Changing an answer clears the completion of every step that lists its key in `depends_on`. If the current step closes, the cursor moves to the next active step, or else to the previous one.

`next` requires a required current step to be complete. `back` retraces the last 256 moves. Among active steps, `jump_to` reaches visited or completed ones, and any other with no unfinished required active step before it.

After `submit`, every other mutator fails until `reopen`. Zero and JSON-decoded values reject all changes, so create instances with `new`. IDs and keys are 1 to 128 bytes of UTF-8 without whitespace, control, or bidi control characters. Titles and values are at most 512 bytes of UTF-8 and may contain spaces, but no tabs, line breaks, other control characters or bidi controls.
