"""Reference and the Swift CLI on a fixture HOME: one Claude session switches opus-5-5 -> sonnet-5-5 mid-session.
The miss on the switch is model_switch (tokens and USD by the blended-rate rule), not cold_start."""
import json, os, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import fixture_home
home = fixture_home.make()
env = dict(os.environ, HOME=home); [env.pop(k, None) for k in ('RARAKU_CLAUDE_DIR', 'RARAKU_CODEX_DIR', 'RARAKU_PRICES')]
o = json.loads(subprocess.run([sys.executable, 'reference/analyze.py'], env=env, capture_output=True, text=True, check=True).stdout)
c, w = o['claude'], o['windows']['all']['claude']
want_usd = 51000 * ((10 * 2 + 51000 * 4) / 51010 - 0.10) / 1e6      # sonnet-5-5: in 2, cw1 4, cr 0.10 per MTok
ok = c.get('model_switch') == 51000 and c.get('cold_start') == 50000 and abs(w.get('usd_model_switch', 0) - want_usd) < 1e-4 \
     and w.get('usd_unread_tail_write', 0) == 0 and o['top_sessions_usd']['all']['claude'][0]['cause'] == 'model_switch'
print('model_switch', c.get('model_switch'), 'cold_start', c.get('cold_start'), 'usd', w.get('usd_model_switch'), 'want', round(want_usd, 6))
# the Swift CLI (reads logs under $HOME) must give the same tokens and USD on the same fixture
cli = subprocess.run(['.build/release/raraku', '--json'], env=env, capture_output=True, text=True)
if cli.returncode != 0: print('cli failed', cli.stderr[-300:]); sys.exit(1)
s_ = json.loads(cli.stdout); sc, sw = s_.get('claude', {}), s_.get('windows', {}).get('all', {}).get('claude', {})
cli_ok = sc.get('model_switch') == 51000 and sc.get('cold_start') == 50000 and abs(sw.get('usd_model_switch', 0) - want_usd) < 1e-4
print('cli model_switch', sc.get('model_switch'), 'cold_start', sc.get('cold_start'), 'usd', sw.get('usd_model_switch'))
sys.exit(0 if ok and cli_ok else 1)
