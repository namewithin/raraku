"""Reference and the Swift CLI on a fixture HOME: a Claude session with three compact_boundary entries.
- auto compact, prompt stays at 80%+ (105k -> 145k, 60k read): the 45k miss is compact_loop (waste)
- auto compact, prompt shrinks below 80%: the 10k miss stays compaction (info)
- manual compact, prompt stays: the 25k miss stays invalidated
compact_loop USD follows the blended-rate rule (claude-opus-5-5: in 4, cw1 8, cr 0.2 per MTok)."""
import json, os, subprocess, sys, tempfile, time
home = tempfile.mkdtemp(); d = os.path.join(home, '.claude/projects/-cx'); os.makedirs(d)
t0 = time.time() - 900
iso = lambda t: time.strftime('%Y-%m-%dT%H:%M:%S.000Z', time.gmtime(t))
def req(i, t, read, write, fresh=10):
    return {'type': 'assistant', 'timestamp': iso(t), 'requestId': f'r{i}', 'cwd': '/cx/proj', 'message': {'id': f'm{i}',
            'model': 'claude-opus-5-5', 'usage': {'input_tokens': fresh, 'cache_read_input_tokens': read, 'cache_creation_input_tokens': write,
            'cache_creation': {'ephemeral_1h_input_tokens': write, 'ephemeral_5m_input_tokens': 0}, 'output_tokens': 50}}}
def cb(t, trig):
    return {'type': 'system', 'subtype': 'compact_boundary', 'content': 'Conversation compacted', 'timestamp': iso(t),
            'compactMetadata': {'trigger': trig, 'preTokens': 150000, 'postTokens': 40000}}
rows = [req(1, t0, 0, 100000), req(2, t0 + 60, 100000, 5000),
        cb(t0 + 100, 'auto'), req(3, t0 + 102, 60000, 85000),          # loop: loss 105000-60000
        req(4, t0 + 150, 145000, 2000),
        cb(t0 + 200, 'auto'), req(5, t0 + 202, 20000, 10000),          # shrink: compaction, loss 30010-20000
        cb(t0 + 300, 'manual'), req(6, t0 + 302, 5000, 30000)]         # manual: invalidated, loss 30000-5000
open(os.path.join(d, 'cx.jsonl'), 'w').write('\n'.join(json.dumps(r) for r in rows) + '\n')
env = dict(os.environ, HOME=home); [env.pop(k, None) for k in ('RARAKU_CLAUDE_DIR', 'RARAKU_CODEX_DIR', 'RARAKU_PRICES')]
want = {'compact_loop': 45000, 'compaction': 10010, 'invalidated': 25000, 'expired': 0}
want_usd = 45000 * ((10 * 4 + 85000 * 8) / 85010 - 0.2) / 1e6
bad = 0
for name, cmd in (('ref', [sys.executable, 'reference/analyze.py']), ('cli', ['.build/release/raraku', '--json'])):
    p = subprocess.run(cmd, env=env, capture_output=True, text=True)
    if p.returncode != 0: print(name, 'failed', p.stderr[-300:]); bad += 1; continue
    o = json.loads(p.stdout); c = o.get('claude', {}); w = o.get('windows', {}).get('all', {}).get('claude', {})
    got = {k: c.get(k, 0) for k in want}; usd = w.get('usd_compact_loop', 0)
    top = ((o.get('top_sessions_usd') or {}).get('all') or {}).get('claude') or [{}]
    ok = got == want and abs(usd - want_usd) < 1e-4 and top[0].get('cause') == 'compact_loop' and abs(w.get('usd_waste', 0) - sum(w.get('usd_' + k, 0) for k in ('expired', 'invalidated', 'model_switch', 'unread_tail_write', 'compact_loop'))) < 1e-4
    print(name, got, 'usd', usd, 'want', round(want_usd, 6), 'cause', top[0].get('cause'), 'OK' if ok else 'BAD')
    bad += not ok
sys.exit(1 if bad else 0)
