# `ui.formula`

Opt-in integer formulas in A1 notation for a spreadsheet grid or a data table (`import ui.formula`). It has no imports, no global state and no floating point, and it draws nothing: the application shows its cells and calls `evaluate` or `evaluate_all` after a change.

```v
import ui.formula

mut sheet := formula.new_sheet()!
a1 := formula.parse_ref('A1')!
sheet.set_number(a1, 40)!
sheet.set_number(formula.parse_ref('A2')!, 2)!
sheet.set_formula(formula.parse_ref('B1')!, '=SUM(A1:A2) * 2 - avg(a1, A2)')!
assert sheet.evaluate(formula.parse_ref('B1')!)!.value == 63
assert sheet.dependents(a1)!.map(it.str()) == ['B1']
sheet.set_formula(a1, '=B1 + 1')!
assert sheet.evaluate(a1)!.status == .err_cycle
```

## Semantics

- **Cells**: references run from `A1` to `ZZ999`, with letters in either case and no leading zero in the row, and `CellRef` counts rows and columns from 0. A sheet holds at most `max_cells` set cells, 512 by default and 1 to 4096. `set_number`, `set_formula` and `clear_cell` change one cell. A failed call changes nothing, and a copy made with `mut b := a` never shares cells.
- **Formulas**: a formula starts with `=` and has at most 256 bytes of ASCII. It has `+ - * /` with the usual precedence, left to right, unary `+` and `-`, parentheses, integer literals up to `max_i64`, references, and `SUM`, `MIN`, `MAX`, `COUNT` and `AVG` in either case. The ranges of one formula cover at most 256 cells, and overlapping ranges count again.
- **Spaces**: spaces and tabs are allowed between tokens, except before the `(` of a function call and around the `:` of a range (`=SUM (1)`, `=SUM(A1 :A1)` and `=SUM(A1:\tA1)` are refused).
- **Nesting**: the formula itself is level 1, and each nested parenthesis, function call argument (expression or range) or unary sign adds one level, up to `max_expr_depth` (32). So 31 nested parentheses, unary signs or calls are accepted and 32 are refused.
- **Values**: arithmetic is checked `i64`, so a result outside `i64`, such as `min_i64 / -1` or `-min_i64`, is `.err_overflow`, and division by zero is `.err_div_zero`. Division truncates toward zero. A literal above `max_i64` is refused, so `-9223372036854775807-1` writes `min_i64`. An unset cell reads as 0, and `evaluate` returns it as `.ok` with `has_cell: false`.
- **Functions**: each argument is a range, such as `B3:A1` with either corner first, or an expression. A range adds its set cells row by row, and an expression adds one value even when it reads an unset cell. Over no values, `SUM` and `COUNT` give 0 and `MIN`, `MAX` and `AVG` give `.err_empty_agg`. `AVG` divides the sum by the count, and the sum is checked after each value, so summing `max_i64`, 1 and -1 overflows. An error in any argument wins over an overflow of the sum.
- **Errors**: the first error from the left wins, and a formula that reads an error cell gets its error. `set_formula` accepts a formula that closes a cycle, so a cycle can be fixed one cell at a time. A cell in a cycle, or reading one, evaluates to `.err_cycle` whatever other errors it has, so results do not depend on the order cells are evaluated in.
- **Inspection**: `evaluate_all` returns every set cell keyed by its A1 name. `precedents` lists the cells a formula reads, every cell of its ranges included, and `dependents` lists the set cells whose formulas read a cell directly, both in row, then column order. Errors never repeat the formula. On `Sheet{}` and a `Sheet` decoded from JSON, every call that can fail returns an error, and `is_initialized`, `len` and `raw_formula` return false, 0 and `''`.
