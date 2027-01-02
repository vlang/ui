# `ui.tasktree`

Opt-in progress model for work with stages, steps and substeps, such as a build, an import or the plan of an AI agent (`import ui.tasktree`). The application reports what happens to the leaves, the steps without children, and every step above them gets a state, a weighted progress, times and counts. The module has no imports and no global state. It runs nothing, draws nothing and reads no clock.

## Usage

```v
import ui.tasktree

mut build := tasktree.new_tree(0)
build.add_step(tasktree.StepSpec{ id: 'compile', weight: 3 }, 0)!
build.add_step(tasktree.StepSpec{ id: 'test' }, 0)!
build.add_step(tasktree.StepSpec{ id: 'unit', parent_id: 'test' }, 0)!
build.add_step(tasktree.StepSpec{ id: 'browser', parent_id: 'test' }, 0)!
build.start('compile', false, 100)!
build.set_progress('compile', 5_000, 400)! // 50 percent.
assert build.summary().basis_points == 3_750 // (3 * 5000 + 1 * 0) / 4
build.skip('browser', 500)!
build.succeed('unit', 600)!
test := build.node('test')!
assert test.state == .succeeded && build.summary().basis_points == 6_250
```

- **Progress**: 10000 basis points are 100 percent, so `linear_progress` takes `f64(basis_points) / 100`. A parent has the mean of its children by `weight`, without the skipped ones and rounded down on each level, or 10000 if all are skipped. `summary` treats the top-level steps the same way. Running steps can have 10000 too, so check `state` to see whether work is finished.
- **State**: a parent is `running` if a child is, else `failed` if a child is, else `canceled` if a child is. Otherwise it is `skipped` if all children are. Without counting skipped children, it is `succeeded` or `pending` if all are, and `running` if some succeeded and some are pending. So a failed parent runs again when another child starts. It is `indeterminate` while a leaf below it is.
- **Changes**: `start` and `skip` need a pending leaf, `set_progress` and `set_indeterminate` a running one, and `succeed` and `fail` either. `cancel_subtree` cancels the pending and running leaves at or below a step and returns their number. Failed and canceled leaves keep their progress. `add_step` can go below any step except a leaf that has started or finished.
- **Times**: `now_ms` must not be less than in the last change. A parent starts with its earliest child. In a final state it has the latest finish of its children, even if some are still pending. A leaf that finishes without `start` starts at the same time.
- **Limits**: 256 steps, 16 levels, weights from 1 to 1000000, and ids of 1 to 128 bytes of UTF-8 without white space or control characters. Failed calls change nothing, and value copies are independent. On `TaskTree{}` and a tree decoded from JSON, every call that can fail returns an error, while `is_initialized` returns `false`, `len` 0, `summary` `TreeSummary{}` and `nodes` an empty array.
