# validate

`ui.validate` keeps the values of a form, runs rules that may read several fields, and decides when each error should be shown. It is opt-in, has zero imports, and keeps no global state.

## Example

```v
import ui.validate

fn check_match(values map[string]string) string {
	return if values['confirm'] == values['password'] { '' } else { 'Passwords do not match' }
}

fn main() {
	mut form := validate.new_form() // or new_form(policy: .on_edit)
	form.register_field('password', '')!
	form.register_field('confirm', '')!
	form.add_rule(id: 'match', target_field: 'confirm', depends_on: ['password'], check: check_match)!
	evaluated := form.set_value('password', 'hunter22')!
	assert evaluated == ['password', 'confirm'] && form.field_state('confirm')!.shown_error == ''
	result := form.submit()!
	assert result.first_invalid_id == 'confirm'
}
```

## Semantics

- `due_error` is the result of the latest evaluation and `shown_error` is what to draw. By default a new error appears on blur or submit; `.on_submit` waits for submit, and `.on_edit` also reveals while typing, except on dependents the user has not edited, blurred or submitted. Under every policy a shown error follows each edit and clears as soon as the value is valid; breaking the field again waits for the next event that may reveal it.
- `set_value` evaluates the edited field and the targets of rules depending on it, and returns their ids in registration order; setting the current value again does nothing. `blur` and `submit` evaluate only fields without a current result. `is_valid` checks such fields without recording anything. Rules run in the order added, up to the first error, and receive only the target and `depends_on` values. They must be pure: a result may depend on nothing else, because it is reused until one of those values changes.
- Limits are `max_fields` (256), `max_rules` (512), `max_deps` (32 per rule) and `max_errors` (16 rules per field). Ids must be non-empty UTF-8 without whitespace or controls, and messages single-line UTF-8 without controls. A refused call, including an edit whose rule returns a malformed message, leaves the form unchanged. Copies of a `Form` are independent, and a `Form{}` not made by `new_form` refuses every change.
