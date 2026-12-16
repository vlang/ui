# ui.tui

Opt-in terminal UI building blocks for `ui`. Because `tui` is not listed in `v.mod`'s `subdirs`, desktop and mobile applications that do not import `ui.tui` pay zero compile-time or binary-size cost.

## Current surface

- `Style` (`tui/sgr.v`): canonical Select Graphic Rendition (`CSI ... m`) state model with bold, dim, italic, underline (single underline bit; `4:1..4:5` and `21` collapse to underline, `4:0` clears it), blink, rapid blink, reverse, hidden, and strike attributes, validated standard/bright/indexed/truecolor colors canonicalized across semicolon (`38;2;r;g;b`) and colon (`38:2::r:g:b`) spellings, clean consumption of unsupported underline-color parameters (`58`), semantic equality across supported forms, and canonical reset-prefixed sequence emission.
- `Mode`, `TermOps`, `ModeLedger` (`tui/modes.v`): fixed-size, non-allocating terminal mode lifecycle tracker (raw mode, bracketed paste, alternate screen, cursor visibility and shape, synchronized output mode 2026, Kitty keyboard protocol push/pop, autowrap DECAWM, and mintty reflow guard 7723) with LIFO teardown and `SIGTSTP`/`SIGCONT` suspend/resume; ledger bookkeeping and caret unparking allocate nothing, while callers supply async-signal-safe `TermOps` callbacks when invoking teardown from signal handlers.
