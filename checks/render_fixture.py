"""Fixture HOME for the render check: fixture_home's sessions (today) plus older ones, so that the
'today' and '30d' windows differ and the 30-day chart has several bars. Usage: render_fixture.py HOME"""
import json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import fixture_home
home = fixture_home.make(sys.argv[1])
iso = lambda t: time.strftime('%Y-%m-%dT%H:%M:%S.000Z', time.gmtime(t))
def req(i, t, read, write, model='claude-opus-5-5'):
    return json.dumps({'type': 'assistant', 'timestamp': iso(t), 'requestId': f'o{i}', 'cwd': '/work/old-app', 'message': {'id': f'om{i}', 'model': model,
        'usage': {'input_tokens': 10, 'cache_read_input_tokens': read, 'cache_creation_input_tokens': write,
                  'cache_creation': {'ephemeral_1h_input_tokens': write, 'ephemeral_5m_input_tokens': 0}, 'output_tokens': 100}}})
rows = []
for day in (3, 8, 15):                       # one expired miss per day: the second request comes 2 h after the first
    t = time.time() - day * 86400
    rows += [req(day * 10, t, 0, 60000 + day * 1000), req(day * 10 + 1, t + 7200, 0, 62000 + day * 1000)]
open(os.path.join(home, '.claude/projects/-fx/old.jsonl'), 'w').write('\n'.join(rows) + '\n')
cx = []
for day in (4, 12):                          # codex: an expired miss on two older days
    t = time.time() - day * 86400
    for i, (dt, inp, cached) in enumerate(((0, 40000, 0), (60, 41000, 40000), (7200, 42000, 0))):
        cx.append(json.dumps({'type': 'token_usage_record', 'timestamp': iso(t + dt), 'payload': {'response_id': f'c{day}-{i}', 'thread_id': f'old-{day}',
            'model': 'gpt-6.1-sol', 'usage': {'input_tokens': inp, 'cached_input_tokens': cached, 'output_tokens': 100}}}))
open(os.path.join(home, '.codex/sessions/2026/01/01/rollout-old.jsonl'), 'w').write('\n'.join(cx) + '\n')
print(home)
