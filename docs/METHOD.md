# Method

This describes exactly what Raraku counts. The Python script `reference/analyze.py` and the Swift code in
`Sources/RarakuCore` implement the same rules and must give the same output.

## Input

- Claude Code: every `*.jsonl` file below `~/.claude/projects`. Each `assistant` line with `message.usage` is one request.
  Fields used: `input_tokens` (fresh), `cache_read_input_tokens`, `cache_creation_input_tokens`,
  `cache_creation.ephemeral_1h_input_tokens` and `ephemeral_5m_input_tokens`, `output_tokens`,
  `message.model`, `message.id`, `timestamp`, `cwd`, and `usage.speed`. Lines of other types are skipped.
  Entries whose model is `<synthetic>` are made by the client, not by the API, and are skipped.
- Codex: `~/.codex/sessions` and `~/.codex/archived_sessions`, every `*.jsonl` file below them. Each `token_usage_record`
  line is one request, with `input_tokens` (total prompt), `cached_input_tokens`, `output_tokens`, `model`,
  `response_id` and `thread_id`.
- Legacy Codex format: files with no `token_usage_record` lines but `event_msg` lines of type `token_count`.
  A `token_count` event is a new request only when its running total (`total_token_usage`) changed; repeated
  events with the same total are ignored. The model comes from the latest `turn_context`; the thread is the
  `id` in `session_meta`, or the file name when there is none.

A line that looks like a request but is not valid JSON, or has no usable timestamp, is skipped and counted
in `lines_skipped` in the `scan` section of the output. A Codex record with no payload is skipped and counted the same way. A Claude line without usage, and lines of other
types, are ignored without being counted. `legacy_files` counts Codex files read in the old format that
held at least one request.

## Iterations

A Claude `usage` can hold an `iterations` list (for example when an advisor model ran inside the call).
Entries of type `message` are the real requests: each one is counted as its own request, numbered in order
(a duplicate is matched on message id, request id and this number). If there are no `message` entries, the
`usage` itself is the one request. Other iteration types are not counted.

## Duplicates

The same request can appear in several files (resumed or forked sessions).

- Claude: two lines are the same request when `message.id` and `requestId` are equal. A line with no
  `message.id` is unique: without an id (missing or empty) there is no proof it repeats, so it is never merged.
- Codex: two records are the same request when `response_id` is equal. A record with no (or an empty) `response_id` is
  unique, never merged.

## Chains

A chain is the run of requests that share one cache.

- Claude: one chain per session file, in time order.
- Codex: one chain per `thread_id`, across files.

The first request of a chain has nothing to compare with. Its uncached part is `cold_start`
(information, not waste).

## Comparing a request with the one before

For request `r` after request `p` in the same chain:

- expected = what `p` left in the cache. Claude: `p.read + p.write`. Codex: `p.total`.
- loss = `max(0, min(expected, r.total) - r.read)`.
- A loss below `MIN_LOSS` = 2048 tokens is ignored (Codex shows small losses from cache lag).

Rule order for a loss of 2048 or more; the first rule that matches wins:

1. The model changed: `model_switch`.
2. `r.total` is below 0.8 times expected: `compaction` (information, not waste).
3. An automatic `compact_boundary` entry (`compactMetadata.trigger` is `auto`) lies in (`p.time`, `r.time`]:
   `compact_loop`. The prompt stayed at 80% or more, so the rebuilt prompt was written again.
4. The gap `r.time - p.time` is longer than the cache lifetime: `expired`.
5. Otherwise: `invalidated`.

After the last request of a Claude chain, what that request wrote to the cache is `unread_tail_write`
(waste), because no later request read it.

## Cache lifetime (TTL)

- Claude: the lifetime is 300 seconds (5 minutes), or 3600 seconds (1 hour) when the
  previous request wrote 1-hour entries and at least as many as 5-minute entries. A request with no 1h/5m
  breakdown that wrote anything counts as 5 minutes; one that wrote nothing leaves the value unchanged. The initial value is 300; this was a deliberate decision, and it changes
  nothing in practice because the first request of a chain sets the value before it is used.
- Codex: 1800 seconds (30 minutes). This comes from observed logs: under 30 minutes idle almost no misses,
  between 30 and 60 minutes many.

## Money

Prices are USD per million tokens. A request that is priced above its `long.above` size uses the `long`
rates. `fast_mult` multiplies all rates when `usage.speed` is `fast`.

- Request cost, Claude: fresh * in + read * cr + 5m write * cw5 + 1h write * cw1 + output * out.
- Request cost, Codex: (total - read) * in + read * cr + output * out.
- Miss (all categories except `unread_tail_write`): loss * (blended non-read rate - cr). The blended rate is the
  request's fresh input, 5m writes and 1h writes weighted by their own rates (Codex: `in`).
- `unread_tail_write`: the part of the write not already counted as a miss, times (write rate - `in`).
- Requests whose model has no price add to `unpriced_tokens` and are left out of dollars.

A model name matches a price entry exactly, or with a trailing 8-digit date (`-YYYYMMDD`). Nothing else.

## Windows and sessions

Windows are `today` (since local midnight), `7d`, `30d` and `all`. A request belongs to a window by its own
timestamp. Top sessions are ranked per window by wasted dollars among sessions last active in that window; the
named cause is the waste category with the most dollars in that session. The project name is the last folder of
the session's `cwd`.
