# `ui.capabilities`

Opt-in planner that resolves the UI kinds an application asks for against the capabilities of a target (`import ui.capabilities`). A custom renderer, a terminal or web target, a test or an agent can find out before drawing which kinds stay native, which need a custom renderer, which become another kind and which the target cannot show. It has no imports and no global state, and it reads no backend: the caller declares a target as a `Profile` and how each kind is handled as a `Rule`. Kinds and capabilities are plain strings, such as `'floating_panel'` or `'pointer'`.

## Usage

```v
import ui.capabilities

terminal := capabilities.new_profile('terminal', ['text', 'keyboard'])!
mut planner := capabilities.new_planner(capabilities.Config{})!
planner.add_rule(capabilities.Rule{ kind: 'floating_panel', required_caps: ['pointer'], resolution: .native, fidelity: .exact })!
planner.add_rule(capabilities.Rule{ kind: 'floating_panel', effective: 'dialog', resolution: .semantic_downgrade, fidelity: .fallback, reason: 'no pointer' })!
planner.add_rule(capabilities.Rule{ kind: 'dialog', required_caps: ['text'], resolution: .custom_render, fidelity: .custom })!
res := planner.resolve(terminal, 'floating_panel')!
assert res.effective == 'dialog' && res.resolution == .semantic_downgrade && res.fidelity == .fallback
assert res.chain == ['floating_panel', 'dialog'] && res.reason == 'no pointer'
summary := planner.audit(terminal, ['floating_panel', 'dialog', 'canvas'])!
assert summary.downgrade_count == 1 && summary.custom_count == 1 && summary.unsupported_count == 1
assert summary.resolutions[2].reason == 'no matching rule' && summary.worst_fidelity == .degraded
```

- **Rules**: a rule applies when the profile has every capability in its `required_caps`. For each kind, the first rule that applies wins, in the order the rules were added. `.native` and `.custom_render` keep the kind, so their `effective` is empty (filled in with `kind`) or equal to `kind`. `.semantic_downgrade` names another kind in `effective`. `.unsupported` has an empty `effective` and the fidelity `.degraded`.
- **Chains**: a downgrade goes on with the rules of its `effective` kind. `chain` lists the requested kind and each kind it was downgraded to. When the chain ends at a kind that a rule keeps, `resolution` is `.semantic_downgrade` after a downgrade and that of the rule without one, and `fidelity` is the lowest fidelity among the rules used. `reason` joins with `'; '` the non-empty reasons of the rules used, followed by the reason the planner gives below, if any.
- **Unsupported**: a chain can also end as `.unsupported` and `.degraded`, with an empty `effective`. That happens when a kind has no rule (`no matching rule`), when none of its rules applies (`missing required capabilities`) or when the rule that applies is `.unsupported` (the planner adds no reason). It also happens when a downgrade leads to a kind already in `chain` (`downgrade cycle detected`), or else would be downgrade number `max_chain + 1` (`downgrade chain limit exceeded`). `chain` ends at the last kind reached. `missing_caps` is empty, except when none of the rules applies: it then lists the capabilities required by the first rule for that kind that the profile lacks, in the order of that rule.
- **Audit**: `audit` resolves up to 4,096 kinds in order and counts the results by `resolution`. `worst_fidelity` is the lowest fidelity among the results, and `.exact` for an empty list. `resolve` is an audit of one kind. Both methods borrow the profile so it can be reused across calls in ownership mode.
- **Limits**: `new_profile` refuses a capability listed twice. `grant` returns `false` when the profile already has the capability, and `revoke` when it does not. `caps` returns the capabilities in the order they were added. `max_rules` is 1 to 2,048 (256 by default) and `max_chain` 1 to 16 (16 by default). A profile has at most 256 capabilities and a rule requires at most 16, none twice. Kinds, capabilities and profile names have 1 to 128 bytes of UTF-8 without controls, white space or the 12 bidirectional controls, such as U+202E. A `reason` has at most 256 bytes and may have spaces, but no controls, line breaks or bidirectional controls.
- **Safety**: failed calls change nothing, and errors never repeat the input. Value copies of a profile or a planner are independent, and `add_rule` keeps its own copy of `required_caps`. The first value of each enum is the worst one, so a field left out is `.unsupported` or `.degraded`, and `add_rule` refuses values outside each enum. On `Profile{}`, `Planner{}` and values decoded from JSON, `grant`, `revoke`, `add_rule`, `clear_rules`, `resolve` and `audit` return errors, while `is_initialized`, `name`, `has`, `caps`, `len` and `rule_count` return `false`, `''`, `false`, `[]`, 0 and 0.
