"""Write a fixture HOME (argv[1], or a new temp dir) with one Claude session that switches
claude-opus-5-5 -> claude-sonnet-5-5 mid-session, and one Codex thread (gpt-6.1-sol) whose cache
expires after a 65-minute pause; print its path."""
import json, os, sys, tempfile, time
def make(home=None):
    home = home or tempfile.mkdtemp()
    d = os.path.join(home, '.claude/projects/-fx'); os.makedirs(d)
    t0 = time.time() - 600
    def iso(t): return time.strftime('%Y-%m-%dT%H:%M:%S.000Z', time.gmtime(t))
    def req(i, t, model, read, write, fresh=10, out=100):
        return {'type': 'assistant', 'timestamp': iso(t), 'requestId': f'req{i}', 'cwd': '/fx/proj',
                'message': {'id': f'msg{i}', 'model': model, 'usage': {'input_tokens': fresh, 'cache_read_input_tokens': read,
                'cache_creation_input_tokens': write, 'cache_creation': {'ephemeral_1h_input_tokens': write, 'ephemeral_5m_input_tokens': 0},
                'output_tokens': out}}}
    rows = [req(1, t0, 'claude-opus-5-5', 0, 50000), req(2, t0 + 60, 'claude-opus-5-5', 50000, 1000),
            req(3, t0 + 120, 'claude-sonnet-5-5', 0, 51000)]
    open(os.path.join(d, 'fx.jsonl'), 'w').write('\n'.join(json.dumps(r) for r in rows) + '\n')
    cd = os.path.join(home, '.codex/sessions/2026/01/01'); os.makedirs(cd)
    def crec(i, t, inp, cached):
        return {'type': 'token_usage_record', 'timestamp': iso(t), 'payload': {'response_id': f'resp{i}', 'thread_id': 'fx-thread',
                'model': 'gpt-6.1-sol', 'usage': {'input_tokens': inp, 'cached_input_tokens': cached, 'output_tokens': 100}}}
    crows = [{'type': 'session_meta', 'timestamp': iso(t0 - 4000), 'payload': {'cwd': '/fx/codexproj'}},
             crec(1, t0 - 4000, 40000, 0), crec(2, t0 - 3900, 41000, 40000), crec(3, t0, 42000, 0)]
    open(os.path.join(cd, 'rollout-fx.jsonl'), 'w').write('\n'.join(json.dumps(r) for r in crows) + '\n')
    return home
if __name__ == '__main__': print(make(sys.argv[1] if len(sys.argv) > 1 else None))
