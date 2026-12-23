# Raraku

A macOS menu-bar app that shows how many tokens, and how many dollars at API list prices, you lost to
prompt-cache problems in Claude Code and Codex. It reads the session logs already on your disk. Nothing
is sent anywhere.

## Build locally

There is no prebuilt download: build it on your Mac. You need Apple silicon (arm64), macOS 14 or newer,
and a Swift 6 toolchain (Xcode 16 or newer, or the matching Command Line Tools).

```sh
git clone https://github.com/namewithin/raraku.git
cd raraku
./scripts/bundle.sh
open build/Raraku.app
```

`./scripts/bundle.sh` builds and signs (ad hoc) `build/Raraku.app` and the command-line tool `build/raraku`.
To use the command line from anywhere, copy it to a folder on your `PATH`, for example
`cp build/raraku /usr/local/bin/`. To keep the app, drag `build/Raraku.app` to `/Applications`.

Run the tests with `swift test`, or every check with `./checks/run.sh`.

The app sits in the menu bar (a small stone-head glyph and the title), rescans every 5 minutes and writes `snapshot.json` to
`~/Library/Application Support/Raraku/`. Parsed files are cached under `~/Library/Caches/Raraku/index`,
so only changed log files are read again.

## Command line

```sh
raraku --version
raraku --json
raraku --json --claude-dir ~/.claude/projects --codex-dir ~/.codex/sessions
raraku --json --prices ~/prices.json
```

Options: `--json` prints the full analysis. `--prices` uses an extra price file. `--claude-dir` and `--codex-dir`
replace the default log folders (`~/.claude/projects`; `~/.codex/sessions` and `~/.codex/archived_sessions`).
The same settings can come from the environment variables `RARAKU_PRICES`, `RARAKU_CLAUDE_DIR` and
`RARAKU_CODEX_DIR`; a flag wins over its variable. The app reads the same variables.

## What is counted

Every request is compared with the one before it in the same chain. Tokens the earlier request had in the
cache but this one did not read back are a loss. Losses under 2048 tokens are ignored as noise. The rules are
in [docs/METHOD.md](docs/METHOD.md).

Waste (counted in the wasted total and in the chart):

| key | meaning |
|---|---|
| `expired` | The cache was gone because you were idle longer than its lifetime (Claude 5 minutes, or 1 hour when its 1-hour writes are at least its 5-minute writes; Codex 30 minutes). |
| `invalidated` | The cache was lost inside its lifetime: the start of the prompt changed (CLAUDE.md, tools, MCP servers, settings). |
| `model_switch` | The model changed inside a chain, so the new model started with an empty cache. |
| `unread_tail_write` | Tokens the last request of a Claude chain wrote to the cache and nobody read. |
| `compact_loop` | An automatic compaction left the prompt at 80% of its old size or more, so the rebuilt prompt was written to the cache again. |

Information only (not waste):

| key | meaning |
|---|---|
| `compaction` | The prompt shrank to under 80% of the previous one, usually a compaction. |
| `cold_start` | The first request of a chain; there was no cache to read. |

## How money is computed

Dollars use list prices per million tokens. A request costs fresh input, cache reads, cache writes (5 minute
and 1 hour rates for Claude) and output at the model's rates. A missed token costs the request's blended
non-read rate minus its cache-read rate. For `unread_tail_write` the cost is the write premium over plain
input. These are API list prices, not your subscription bill.

## Prices

Prices are built into the program, as of 2026-12-22 (sources are in `Resources/prices.json`). To change or add
models, put a `prices.json` in `~/Library/Application Support/Raraku/`, or pass `--prices PATH`, or set
`RARAKU_PRICES`. Files are merged per model, in this order: built-in, then the Application Support file, then
the `--prices` / `RARAKU_PRICES` file. A model with no price is counted in tokens, left out of dollars, and
listed as unpriced in the menu. After editing `Resources/prices.json`, run `scripts/gen_prices.sh`.

## Privacy

Raraku only reads your Claude Code and Codex logs on this Mac and never writes to them. It writes its own
snapshot and cache under `~/Library/Application Support/Raraku` and `~/Library/Caches/Raraku`. The code
contains no network code at all: no URL requests, no sockets, no telemetry.

## Limitations

- Models without a price are unpriced. This includes gpt-5.x models other than gpt-5.3-codex, and older Claude Opus 4 and Sonnet 4 releases.
- gpt-5.3-codex Fast mode is not modelled; it is priced at the standard rate.
- The 1.1x multiplier some providers add for US-only regional processing is not modelled.
- The Codex cache lifetime (30 minutes) comes from observed logs, not from a published figure.
- Only the folders listed above are read.

## License

MIT, see [LICENSE](LICENSE).
