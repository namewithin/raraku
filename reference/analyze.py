#!/usr/bin/env python3
"""Reference analyzer (prototype) for cache waste in Claude Code and Codex logs."""
import json, os, re, sys, glob, collections
from datetime import datetime

MIN_LOSS = 2048          # ignore drops smaller than this (Codex lag noise)
SHRINK = 0.8             # prompt below 80% of previous = compaction
CLAUDE_TTL_5M, CLAUDE_TTL_1H = 300, 3600   # Claude cache lifetime: 5 minutes unless the request wrote 1-hour entries
CODEX_TTL = 1800         # seconds; from data: Codex misses <3% below 30 min idle, 43% at 30-60 min

def ts(s):
    return datetime.fromisoformat(s.replace('Z', '+00:00')).timestamp()

def claude_requests(path):
    out = []
    with open(path, 'rb') as f:
        for raw in f:
            if b'"usage"' not in raw or b'"assistant"' not in raw:
                continue
            try: d = json.loads(raw)
            except Exception: continue
            if d.get('type') != 'assistant': continue
            m = d.get('message') or {}
            u = m.get('usage') or {}
            if not u: continue
            try: t = ts(d['timestamp'])
            except Exception: continue
            key = (m.get('id') or None, d.get('requestId'))
            its = [i for i in (u.get('iterations') or []) if i.get('type') == 'message'] or [u]
            for n, it in enumerate(its):
                cc = it.get('cache_creation') or {}
                out.append(dict(key=(key, n), t=t, model=m.get('model'),
                    read=it.get('cache_read_input_tokens') or 0,
                    write=it.get('cache_creation_input_tokens') or 0,
                    fresh=it.get('input_tokens') or 0,
                    w1h=cc.get('ephemeral_1h_input_tokens') or 0,
                    w5m=cc.get('ephemeral_5m_input_tokens') or 0,
                    out=it.get('output_tokens') or 0, speed=u.get('speed'), cwd=d.get('cwd')))
    return out

def claude_compacts(path):
    """Times of automatic compactions ('compact_boundary' entries with trigger auto) in a session file."""
    out = []
    with open(path, 'rb') as f:
        for raw in f:
            if b'compact_boundary' not in raw: continue
            try: d = json.loads(raw)
            except Exception: continue
            if d.get('subtype') == 'compact_boundary' and (d.get('compactMetadata') or {}).get('trigger') == 'auto':
                try: out.append(ts(d['timestamp']))
                except Exception: continue
    return sorted(out)

def codex_requests(path):
    """Requests of one Codex log. Newer logs have token_usage_record lines. A file with none is read as the
    older format: one request per token_count event whose running total changed."""
    out, cwd, meta_id, saw, old = [], None, None, False, []
    with open(path, 'rb') as f:
        for raw in f:
            if cwd is None and b'"session_meta"' in raw:
                try:
                    d = json.loads(raw)
                    if d.get('type') == 'session_meta':
                        pl = d.get('payload') or {}
                        cwd = pl.get('cwd') or ''
                        meta_id = pl.get('id')
                except Exception: pass
            if b'token_count' in raw or b'turn_context' in raw: old.append(raw)
            if b'token_usage_record' not in raw: continue
            try: d = json.loads(raw)
            except Exception: continue
            if d.get('type') != 'token_usage_record': continue
            saw = True
            p = d.get('payload')
            if not isinstance(p, dict): continue
            try: t = ts(d['timestamp'])
            except Exception: continue
            u = p.get('usage') or {}
            inp = u.get('input_tokens') or 0
            if inp <= 0: continue
            cached = u.get('cached_input_tokens') or 0
            out.append(dict(key=p.get('response_id') or None, chain=p.get('thread_id') or '', t=t,
                model=p.get('model'), read=cached, write=u.get('cache_write_input_tokens') or 0,
                fresh=inp - cached, total=inp, out=u.get('output_tokens') or 0, cwd=None))
    if not saw:
        out = legacy_codex(old, meta_id or os.path.basename(path)[:-6])
    for r in out: r['cwd'] = cwd or ''
    return out

TOTAL_FIELDS = ('input_tokens', 'cached_input_tokens', 'cache_write_input_tokens', 'output_tokens',
                'reasoning_output_tokens', 'total_tokens')

def legacy_codex(lines, thread):
    """Older Codex logs: one request per token_count event whose total_token_usage changed; the
    request's own usage is last_token_usage and its model is the latest turn_context before it."""
    out, model, prev = [], None, None
    for raw in lines:
        try: d = json.loads(raw)
        except Exception: continue
        pl = d.get('payload')
        if not isinstance(pl, dict): continue
        if d.get('type') == 'turn_context':
            if isinstance(pl.get('model'), str): model = pl['model']
            continue
        if d.get('type') != 'event_msg' or pl.get('type') != 'token_count': continue
        try: t = ts(d['timestamp'])
        except Exception: continue
        info = pl.get('info')
        if not isinstance(info, dict): continue
        tot = info.get('total_token_usage')
        tot = tot if isinstance(tot, dict) else {}
        cur = tuple(tot.get(k) or 0 for k in TOTAL_FIELDS)
        if cur == prev: continue
        prev = cur
        u = info.get('last_token_usage')
        u = u if isinstance(u, dict) else {}
        inp = u.get('input_tokens') or 0
        if inp <= 0: continue
        cached = u.get('cached_input_tokens') or 0
        out.append(dict(key=None, chain=thread, t=t, model=model, read=cached,
            write=u.get('cache_write_input_tokens') or 0, fresh=inp - cached, total=inp,
            out=u.get('output_tokens') or 0, cwd=None))
    return out

import time as _time
_lt = _time.localtime()
NOW = _time.time()
WINDOWS = {'today': _time.mktime((_lt.tm_year, _lt.tm_mon, _lt.tm_mday, 0, 0, 0, 0, 0, -1)),
           '7d': NOW - 7 * 86400, '30d': NOW - 30 * 86400, 'all': 0}
WIN = {w: {'claude': collections.Counter(), 'codex': collections.Counter()} for w in WINDOWS}
SESS = {'claude': collections.Counter(), 'codex': collections.Counter()}
WASTE = ('expired', 'invalidated', 'model_switch', 'unread_tail_write', 'compact_loop')  # compaction and cold_start are info
PRICED = WASTE + ('compaction',)
DAILY = collections.defaultdict(lambda: {'claude': collections.Counter(), 'codex': collections.Counter()})
SINFO = {'claude': {}, 'codex': {}}   # session -> Counter(usd_*, waste_tokens, tokens per cat) + last t + cwd

# ---- prices: bundled Resources/prices.json, merged per model with the user files
HERE = os.path.dirname(os.path.abspath(__file__))
def load_prices():
    """Bundled table, then the Application Support file, then RARAKU_PRICES; a later file replaces whole models."""
    out = {'claude': {}, 'codex': {}}
    for p in (os.path.join(HERE, '..', 'Resources', 'prices.json'),
              os.path.expanduser('~/Library/Application Support/Raraku/prices.json'),
              os.environ.get('RARAKU_PRICES')):
        if p and os.path.isfile(p):
            try: d = json.load(open(p))
            except Exception: continue
            for prov in out: out[prov].update(d.get(prov) or {})
    return out
PRICES = load_prices()

def lookup(provider, model):
    """Exact name, or a name plus a date suffix (claude-haiku-4-5-20251001). Anything else is unpriced."""
    table = PRICES.get(provider) or {}
    if not model: return None
    if model in table: return table[model]
    m = re.match(r'^(.*)-\d{8}$', model)
    return table.get(m.group(1)) if m else None

def rates(provider, r):
    p = lookup(provider, r['model'])
    if p is None: return None
    rt = dict(p)
    lg = p.get('long')
    if lg and r['total'] > lg['above']: rt.update({k: v for k, v in lg.items() if k != 'above'})
    m = p.get('fast_mult', 1) if r.get('speed') == 'fast' else 1
    return {k: rt.get(k, 0) * m / 1e6 for k in ('in', 'cw5', 'cw1', 'cr', 'out')}

def split_write(r):
    w1 = min(r.get('w1h', 0), r['write'])
    return r['write'] - w1, w1          # (5m part, 1h part); no breakdown = all 5m

def nonread_rate(rt, r):
    """Blended price of the tokens this request did not read from cache (fresh + 5m write + 1h write)."""
    if provider_of(r) == 'codex': return rt['in']
    w5, w1 = split_write(r)
    n = r['fresh'] + w5 + w1
    return (r['fresh'] * rt['in'] + w5 * rt['cw5'] + w1 * rt['cw1']) / n if n else rt['in']

def write_rate(rt, r):
    w5, w1 = split_write(r)
    return (w5 * rt['cw5'] + w1 * rt['cw1']) / r['write'] if r['write'] else rt['in']

def provider_of(r): return 'codex' if 'chain' in r else 'claude'

def request_usd(provider, r, rt):
    if provider == 'codex':
        return (r['total'] - r['read']) * rt['in'] + r['read'] * rt['cr'] + r['out'] * rt['out']
    w5, w1 = split_write(r)
    return r['fresh'] * rt['in'] + r['read'] * rt['cr'] + w5 * rt['cw5'] + w1 * rt['cw1'] + r['out'] * rt['out']

def waste_usd(provider, cat, n, r, rt):
    """Extra paid because n tokens were not served from cache.
    Miss: n tokens paid at the request's blended non-read rate instead of the read rate.
    Unread tail: the write premium over plain input, only on the part of the write not already charged as a miss."""
    if rt is None: return 0.0
    if cat == 'unread_tail_write':
        return max(0, n - r.get('loss', 0)) * max(0.0, write_rate(rt, r) - rt['in'])
    return n * (nonread_rate(rt, r) - rt['cr'])

def day(t): return _time.strftime('%Y-%m-%d', _time.localtime(t))

def sess(provider, session, r):
    s = SINFO[provider].get(session)
    if s is None:
        s = SINFO[provider][session] = {'c': collections.Counter(), 'last': 0, 'cwd': ''}
    s['last'] = max(s['last'], r['t'])
    if not s['cwd'] and r.get('cwd'): s['cwd'] = r['cwd']
    return s['c']

def add(provider, key, n, t, session, usd=None, count=False):
    for w, since in WINDOWS.items():
        if t >= since:
            WIN[w][provider][key] += n
            if count: WIN[w][provider]['n_' + key] += 1
            if usd is not None: WIN[w][provider]['usd_' + key] += usd
    if key in WASTE: SESS[provider][session] += n
    if usd is not None: DAILY[day(t)][provider]['usd_' + key] += usd

def classify(chain, provider, stats, gaps, session=None, compacts=()):
    prev, ttl = None, CLAUDE_TTL_5M
    for r in chain:
        total = r.get('total', r['read'] + r['write'] + r['fresh'])
        r['total'] = total
        sid = session or r.get('chain')
        sc = sess(provider, sid, r)
        rt = rates(provider, r)
        if prev is None:
            v = r['write'] if provider == 'claude' else r['total'] - r['read']; stats['cold_start'] += v; add(provider, 'cold_start', v, r['t'], sid)
        else:
            gap = r['t'] - prev['t']
            exp = prev['total'] if provider == 'codex' else prev['read'] + prev['write']
            loss = max(0, min(exp, total) - r['read'])
            if provider == 'codex' and loss > 0: gaps.append((gap, loss, exp))
            if loss >= MIN_LOSS:
                if r['model'] != prev['model']: cat = 'model_switch'
                elif total < SHRINK * exp: cat = 'compaction'
                # an auto-compact between the two requests that left the prompt at 80%+ of its size:
                # the rebuilt prompt is written to cache again and the next compact comes soon
                elif any(prev['t'] < c <= r['t'] for c in compacts): cat = 'compact_loop'
                elif gap > (ttl if provider == 'claude' else CODEX_TTL): cat = 'expired'
                else: cat = 'invalidated'
                usd = waste_usd(provider, cat, loss, r, rt)
                r['loss'] = loss; r['loss_usd'] = usd
                stats[cat] += loss
                stats['n_' + cat] += 1
                add(provider, cat, loss, r['t'], sid, usd, count=True)
                sc['usd_' + cat] += usd; sc['tok_' + cat] += loss
        if provider == 'claude':
            if r['w1h'] + r['w5m'] > 0: ttl = CLAUDE_TTL_1H if r['w1h'] >= r['w5m'] else CLAUDE_TTL_5M
            elif r['write'] > 0: ttl = CLAUDE_TTL_5M
        stats['input_total'] += total
        add(provider, 'input_total', total, r['t'], sid)
        if rt is None:
            add(provider, 'unpriced_tokens', total + r['out'], r['t'], sid)
        else:
            u = request_usd(provider, r, rt)
            assert r.get('loss_usd', 0) <= u + 1e-9, r
            add(provider, 'total', 0, r['t'], sid, u)
            sc['usd_total'] += u
        prev = r
    if provider == 'claude' and prev is not None:
        stats['unread_tail_write'] += prev['write']
        rt = rates(provider, prev)
        usd = waste_usd(provider, 'unread_tail_write', prev['write'], prev, rt)
        if rt is not None: assert usd + prev.get('loss_usd', 0) <= request_usd(provider, prev, rt) + 1e-9, prev
        add(provider, 'unread_tail_write', prev['write'], prev['t'], session, usd)
        sc = sess(provider, session, prev)
        sc['usd_unread_tail_write'] += usd; sc['tok_unread_tail_write'] += prev['write']

def r6(x): return round(x, 6)

def finish_windows():
    for w in WIN.values():
        for c in w.values():
            c['usd_waste'] = sum(c.get('usd_' + k, 0) for k in WASTE)
            c.pop('total', None)
    for d in DAILY.values():
        for c in d.values():
            c['usd_waste'] = sum(c.get('usd_' + k, 0) for k in WASTE)

def top_usd():
    out = {}
    for w, since in WINDOWS.items():
        out[w] = {}
        for p, ss in SINFO.items():
            rows = []
            for sid, s in ss.items():
                c = s['c']
                wt = sum(c.get('tok_' + k, 0) for k in WASTE)
                if wt <= 0 or s['last'] < since: continue
                uw = sum(c.get('usd_' + k, 0) for k in WASTE)
                cause = max(WASTE, key=lambda k: (c.get('usd_' + k, 0), c.get('tok_' + k, 0), -WASTE.index(k)))
                rows.append(dict(id=sid, project=s['cwd'], last=int(s['last']), waste_tokens=wt,
                                 usd_waste=r6(uw), usd_total=r6(c.get('usd_total', 0)), cause=cause))
            rows.sort(key=lambda x: (-x['usd_waste'], -x['waste_tokens'], x['id']))
            out[w][p] = rows[:10]
    return out

def main():
    home = os.path.expanduser('~')
    seen = set()
    stats = {'claude': collections.Counter(), 'codex': collections.Counter()}
    gaps = []
    claude_dir = os.environ.get('RARAKU_CLAUDE_DIR') or home + '/.claude/projects'
    codex_dirs = [os.environ['RARAKU_CODEX_DIR']] if os.environ.get('RARAKU_CODEX_DIR') else [home + '/.codex/sessions', home + '/.codex/archived_sessions']
    for p in glob.glob(claude_dir + '/**/*.jsonl', recursive=True):
        rs = []
        for r in claude_requests(p):
            # no message id = no proof two lines are the same call: never merge
            if r['key'][0][0] is not None:
                if r['key'] in seen: continue
                seen.add(r['key'])
            rs.append(r)
        # one chain per session file; a model change inside it is a model_switch miss.
        # '<synthetic>' entries are client-made messages, not API calls: skip them.
        c = sorted((r for r in rs if r['model'] != '<synthetic>'), key=lambda r: r['t'])
        if c: classify(c, 'claude', stats['claude'], gaps, os.path.basename(p)[:-6], claude_compacts(p))
    chains = collections.defaultdict(list)
    for p in [x for d in codex_dirs for x in glob.glob(d + '/**/*.jsonl', recursive=True)]:
        for r in codex_requests(p):
            if r['key'] is not None:       # no response id = never merged
                if r['key'] in seen: continue
                seen.add(r['key'])
            chains[r['chain']].append(r)
    for c in chains.values():
        c.sort(key=lambda r: r['t'])
        classify(c, 'codex', stats['codex'], gaps)
    finish_windows()
    out = {k: dict(v) for k, v in stats.items()}
    out['windows'] = {w: {p: {k: (r6(x) if k.startswith('usd_') else x) for k, x in c.items()} for p, c in v.items()} for w, v in WIN.items()}
    out['top_sessions'] = {p: [[k, n] for k, n in c.most_common(10)] for p, c in SESS.items()}
    out['top_sessions_usd'] = top_usd()
    out['daily'] = {d: {p: {k: r6(x) for k, x in c.items()} for p, c in v.items()} for d, v in sorted(DAILY.items())}
    out['unpriced_models'] = sorted({f'{p}:{m}' for p in ('claude', 'codex') for m in UNPRICED[p] if m != 'None'})
    json.dump(out, sys.stdout, indent=1)
    # codex gap calibration
    buckets = collections.Counter(); lossb = collections.Counter()
    for g, l, e in gaps:
        b = '<1m' if g < 60 else '<5m' if g < 300 else '<10m' if g < 600 else '<1h' if g < 3600 else '>1h'
        buckets[b] += 1; lossb[b] += l
    print('\ncodex loss by gap:', dict(buckets), dict(lossb), file=sys.stderr)

UNPRICED = {'claude': set(), 'codex': set()}
_rates = rates
def rates(provider, r):
    rt = _rates(provider, r)
    if rt is None: UNPRICED[provider].add(str(r['model']))
    return rt

main()
