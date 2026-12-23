#!/usr/bin/env python3
"""Compare analyzer output (Swift CLI, or an app snapshot JSON given as argv[1]) with the Python reference:
token totals and windows, money per window and category, the 30-day daily money series,
and top-10 sessions by money. (The menu itself is checked by the render checks and unit tests.)"""
import json, os, subprocess, sys, time
ref = json.loads(subprocess.run([sys.executable, 'reference/analyze.py'], capture_output=True, text=True, check=True).stdout)
if len(sys.argv) > 1:
    got = json.load(open(sys.argv[1]))
else:
    got = json.loads(subprocess.run(['.build/release/raraku', '--json'], capture_output=True, text=True, check=True).stdout)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from spec import KEYS, WASTE, INFO, USD, WINS, HINT as HINTS, last_30_days
bad = 0
def ok_tok(r, v): return abs(r - v) <= max(0.02 * abs(r), 20_000)
def ok_usd(r, v): return abs(r - v) <= max(0.02 * abs(r), 0.05)
def cmp(label, r, v, f=ok_tok):
    global bad
    if v is None or not f(r, v): bad += 1; print(f"BAD {label}: ref={r} got={v}")
def g(d, *ks):
    for k in ks:
        if not isinstance(d, dict) or k not in d: return None
        d = d[k]
    return d
def top_cmp(label, rt, gt, rkey, gkey, rid=lambda x: x['id'], gid=lambda x: x['id']):
    """Same length, values close position by position, ids equal except where the reference itself
    has a near-tie (adjacent values within tolerance), every clearly-in id present."""
    global bad
    tol = ok_usd if isinstance(rkey, str) and 'usd' in rkey else ok_tok
    if len(rt) != len(gt): bad += 1; print(f'BAD {label} length ref={len(rt)} got={len(gt)}'); return
    for i, (a, b) in enumerate(zip(rt, gt)):
        cmp(f'{label}[{i}].{rkey}', rkey(a) if callable(rkey) else a[rkey], gkey(b) if callable(gkey) else b.get(gkey), tol)
        rv = rkey(a) if callable(rkey) else a[rkey]
        tie = any(tol(rv, rkey(x) if callable(rkey) else x[rkey]) for j, x in enumerate(rt) if j != i)
        if not tie and rid(a) != gid(b): bad += 1; print(f'BAD {label}[{i}] order ref={rid(a)} got={gid(b)}')
    last = (rkey(rt[-1]) if callable(rkey) else rt[-1][rkey]) if rt else 0
    gids = {gid(b) for b in gt}
    for a in rt:
        v = rkey(a) if callable(rkey) else a[rkey]
        if not tol(v, last) and rid(a) not in gids: bad += 1; print(f'BAD {label} missing {rid(a)}')

for prov in ('claude', 'codex'):
    for k in KEYS:
        cmp(f'{prov}.{k}', ref[prov].get(k, 0), g(got, prov, k) or 0)
    for w in WINS:
        R, G = ref['windows'][w][prov], g(got, 'windows', w, prov) or {}
        for k in KEYS: cmp(f'{w}.{prov}.{k}', R.get(k, 0), G.get(k, 0))
        cmp(f'{w}.{prov}.unpriced_tokens', R.get('unpriced_tokens', 0), G.get('unpriced_tokens', 0))
        for k in USD: cmp(f'{w}.{prov}.{k}', R.get(k, 0), G.get(k), ok_usd)
    if (g(got, prov, 'input_total') or 0) <= 0: bad += 1; print('BAD empty', prov)
    if ref['windows']['all'][prov].get('usd_total', 0) <= 0: bad += 1; print('BAD reference has no money', prov)
    # top-10 by tokens (v1) and by money per window (v2)
    rt, gt = ref['top_sessions'][prov], g(got, 'top_sessions', prov) or []
    top_cmp(f'top.{prov}', rt, gt, lambda x: x[1], lambda x: x[1], lambda x: x[0], lambda x: x[0])
    for w in WINS:
        rt, gt = ref['top_sessions_usd'][w][prov], g(got, 'top_sessions_usd', w, prov) or []
        if w in ('30d', 'all') and not rt: bad += 1; print('BAD reference top empty', w, prov)
        top_cmp(f'top_usd.{w}.{prov}', rt, gt, 'usd_waste', 'usd_waste')
        byid = {x['id']: x for x in gt}
        for a in rt:
            b = byid.get(a['id'])
            if b is None: continue
            cmp(f'top_usd.{w}.{prov}.{a["id"]}.usd_total', a['usd_total'], b.get('usd_total'), ok_usd)
            cmp(f'top_usd.{w}.{prov}.{a["id"]}.waste_tokens', a['waste_tokens'], b.get('waste_tokens'))
            if a['cause'] != b.get('cause'): bad += 1; print(f'BAD cause {w}.{prov}.{a["id"]}: ref={a["cause"]} got={b.get("cause")}')

# daily money series: the last 30 local days
days = last_30_days()
for d in days:
    for prov in ('claude', 'codex'):
        R, G = g(ref, 'daily', d, prov) or {}, g(got, 'daily', d, prov) or {}
        for k in ['usd_total', 'usd_waste'] + ['usd_' + x for x in WASTE]:
            cmp(f'daily.{d}.{prov}.{k}', R.get(k, 0), G.get(k, 0), ok_usd)
if sorted(ref['unpriced_models']) != sorted(got.get('unpriced_models') or []):
    bad += 1; print('BAD unpriced_models', ref['unpriced_models'], got.get('unpriced_models'))

print('parity', 'FAIL' if bad else 'OK', bad)
sys.exit(1 if bad else 0)
