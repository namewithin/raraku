# Changelog

## Unreleased

- New app icon (a stone head over an hourglass) and a matching glyph in the menu bar, drawn in code as a template image.

## 0.1.0

First release.

- Menu-bar app and `raraku` command-line tool; both read Claude Code and Codex logs and never write to them.
- Categories: `expired`, `invalidated`, `model_switch`, `unread_tail_write`, `compact_loop`, and the
  information-only `compaction` and `cold_start`.
- Dollars at API list prices, built into the program (as of 2026-12-22); price files are merged per
  model; later wins: built-in, then the Application Support file, then `--prices` / `RARAKU_PRICES`.
- Requests without a message or response id are never merged with others.
- Claude cache lifetime defaults to 5 minutes when a request has no 1h/5m breakdown.
- Legacy Codex logs (`token_count` events) are read.
- The `scan` section of the JSON output counts files read, skipped lines and legacy Codex files.
- Log folders can be set with `--claude-dir` / `--codex-dir` or `RARAKU_CLAUDE_DIR` / `RARAKU_CODEX_DIR`.
- Models without a price are listed as unpriced in the JSON (`unpriced_models`) and in the menu.
- Every window reports a request count per category (`n_*` keys).
- `raraku --version` prints the version.
- Apple silicon (arm64) ad-hoc signed app bundle.
