"""Precondition for the render check: on the real logs the reference has compact_loop as the cause of a
top Claude session in both rendered windows (so render_verify demands the 'Compact loop' cell and its full hint)
and a 30-day bar whose compact_loop part is at least 30% of the tallest bar (so the green segment is checked)."""
import json, subprocess, sys, datetime as dt
o = json.loads(subprocess.run([sys.executable, 'reference/analyze.py'], capture_output=True, text=True, check=True).stdout)
days = [(dt.date.today() - dt.timedelta(days=i)).isoformat() for i in range(29, -1, -1)]
W = ['expired', 'invalidated', 'model_switch', 'unread_tail_write', 'compact_loop']
dd = [o['daily'].get(d, {}).get('claude', {}) for d in days]
mx = max(sum(x.get('usd_' + k, 0) for k in W) for x in dd)
cl = max(x.get('usd_compact_loop', 0) for x in dd)
causes = {w: [s['cause'] for s in o['top_sessions_usd'][w]['claude'][:10]] for w in ('today', '30d')}
if not any('compact_loop' in c for c in causes.values()) and cl == 0:
    print('note: no compact loops in these logs, nothing to check'); sys.exit(0)
ok = all('compact_loop' in c for c in causes.values()) and mx > 0 and cl >= 0.3 * mx
print('compact_loop causes', {w: c.count('compact_loop') for w, c in causes.items()}, 'max day $', round(mx, 2), 'max compact_loop $', round(cl, 2), 'OK' if ok else 'BAD')
sys.exit(0 if ok else 1)
