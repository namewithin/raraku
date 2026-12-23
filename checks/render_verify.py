"""Verify the app-rendered menu images (OCR lines with boxes + per-column chart colour counts from ocr.swift)
against the reference. Values are matched inside their own row or session block, not anywhere in the image."""
import json, os, re, sys, time
out = sys.argv[1]
ref = json.load(open(f'{out}/ref.json'))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from spec import WASTE, LABEL, CAUSE, HINT, PRICE_NOTE, last_30_days
days30 = last_30_days()
bad = 0
def fail(m):
    global bad; bad += 1; print('BAD', m)
def dollars(text): return [float(x.replace(',', '')) for x in re.findall(r'\$\s?([0-9][0-9,]*\.[0-9]{2})', text)]
def pcts(text): return [float(x) for x in re.findall(r'([0-9]+\.[0-9])\s?%', text)]
def has_usd(text, v): return any(abs(x - v) <= max(0.02 * v, 0.05) for x in dollars(text))
def has_pct(text, v): return any(abs(x - v) <= max(0.5, 0.02 * v) for x in pcts(text))
def norm(s): return ' '.join(re.sub(r'(?<!\d)\.|\.(?!\d)|[^0-9a-z$%.]+', ' ', s.lower()).split())
def fold(s): return s.lower().translate(str.maketrans('oil|', '0111'))  # OCR confuses O/0, l/1/I
def shows(proj, t):  # the app cuts a long project name and ends it with an ellipsis: its first 12 characters are enough
    f, t = fold(proj), fold(t)
    return f in t or (len(f) > 12 and f[:12] in t)
def sq(s): return norm(s).replace(' ', '')  # OCR sometimes drops a space between words
def cy(l): return l['y'] + l['h'] / 2
def row(lines, l):
    return ' '.join(x['t'] for x in sorted(lines, key=lambda x: x['x']) if abs(cy(x) - cy(l)) <= 0.6 * max(l['h'], x['h']))

for p in ('claude', 'codex'):
    shown = {}
    for w in ('today', '30d'):
        J = json.load(open(f'{out}/{p}-{w}.json')); L = sorted(J['lines'], key=lambda l: (l['y'], l['x']))
        shown[w] = [x for l in L for x in dollars(l['t'])]
        if J['w'] < 320 or J['h'] < 400: fail(f'{p}-{w} too small {J["w"]}x{J["h"]}')
        R = ref['windows'][w][p]; tag = f'{p}-{w}'
        pct = 100 * R['usd_waste'] / R['usd_total'] if R['usd_total'] else 0
        if not any(has_usd(r, R['usd_waste']) and has_usd(r, R['usd_total']) and has_pct(r, pct) for r in (row(L, l) for l in L)):
            fail(f'{tag} no summary row with waste ${R["usd_waste"]:.2f}, total ${R["usd_total"]:.2f}, {pct:.1f}%')
        cat_y, cat_lines = 0, []
        for k in WASTE:
            rows = [row(L, l) for l in L if LABEL[k] in l['t'] and dollars(row(L, l))]
            if not rows: fail(f'{tag} no row for {LABEL[k]}'); continue
            v = R.get('usd_' + k, 0); r = rows[0]
            lab = next(l for l in L if LABEL[k] in l['t'] and dollars(row(L, l))); cat_lines.append(lab)
            # legend: a swatch of the category's own bar colour (at least 10x10 px) left of its label, in its row
            y0, y1 = lab['y'] - 4, lab['y'] + lab['h'] + 4
            sw = sum(1 for x in range(max(0, int(lab['x']) - 80), max(0, int(lab['x']) + 60))  # Vision may box the swatch with the text
                     if any(c == WASTE.index(k) and min(b, y1) - max(a, y0) + 1 >= 10 for a, b, c in J['runs'][x]))
            if sw < 10: fail(f'{tag} {k} row has no {LABEL[k]} colour swatch left of its label ({sw} px wide)')
            cat_y = max(cat_y, min(cy(l) for l in L if LABEL[k] in l['t'] and dollars(row(L, l))))
            if not has_usd(r, v): fail(f'{tag} {k} row {r!r} lacks ${v:.2f}')
            if R['usd_total'] and not has_pct(r, 100 * v / R['usd_total']): fail(f'{tag} {k} row {r!r} lacks {100*v/R["usd_total"]:.1f}%')
        # all top sessions (up to 10), in reference order below the category rows, one row each:
        # project, last date, waste $, session $, % of session, cause. Then a "what to do" part with
        # "<cause label>: <full hint>" for every cause among them.
        # hierarchy: the line with the window's waste $ is a headline, at least 1.8x the category text height
        if cat_lines:
            med = sorted(l['h'] for l in cat_lines)[len(cat_lines) // 2]
            hero = max((l['h'] for l in L if has_usd(l['t'], R['usd_waste'])), default=0)
            if hero < 1.8 * med: fail(f'{tag} waste headline {hero:.0f}px tall, not 1.8x the {med:.0f}px category text')
        top = ref['top_sessions_usd'][w][p][:10]
        y, last, proj_x, cause_x, row_h = cat_y + 1, None, [], [], 0
        for i, s in enumerate(top):
            proj = os.path.basename(s['project'].rstrip('/')) or s['project'] or s['id'][:8]  # the app shows the short id when there is no path
            hit = next((l for l in L if cy(l) > y and shows(proj, l['t'])), None)
            if hit is None: fail(f'{tag} session {i} ({s["project"]}) not found in order'); break
            y = last = cy(hit) + 1; r = row(L, hit)
            # table: the project starts its row and the cause label is its own cell; both columns line up
            proj_x.append(hit['x']); row_h = max(row_h, hit['h'])
            cell = [x for x in L if abs(cy(x) - cy(hit)) <= 0.6 * max(hit['h'], x['h']) and sq(x['t']) == sq(CAUSE[s['cause']])]
            if cell: cause_x.append(cell[0]['x'])
            else: fail(f'{tag} session {i} cause {CAUSE[s["cause"]]!r} is not its own cell')
            day = time.strftime('%Y-%m-%d', time.localtime(s['last']))
            pc = 100 * s['usd_waste'] / s['usd_total'] if s['usd_total'] else 0
            for ok, what in ((has_usd(r, s['usd_waste']), f'waste ${s["usd_waste"]:.2f}'), (has_usd(r, s['usd_total']), f'total ${s["usd_total"]:.2f}'),
                             (has_pct(r, pc), f'{pc:.1f}%'), (day in r, day), (norm(CAUSE[s['cause']]) in norm(r), CAUSE[s['cause']])):
                if not ok: fail(f'{tag} session {i} row lacks {what}: {r!r}')
        # OCR boxes drift with the font size, so the tolerance follows the row height
        for name, xs in (('project', proj_x), ('cause', cause_x)):
            if xs and max(xs) - min(xs) > max(6, 0.4 * row_h): fail(f'{tag} session {name} column not aligned: x {min(xs):.0f}..{max(xs):.0f}')
        if last is not None:
            after = norm(' '.join(l['t'] for l in L if cy(l) > last))
            for c in sorted({s['cause'] for s in top}):
                if sq(CAUSE[c] + ': ' + HINT[c]) not in after.replace(' ', ''): fail(f'{tag} no "{CAUSE[c]}: <full hint>" after the sessions')
        if J['h'] > 1800 or J['w'] > 1400: fail(f'{tag} {J["w"]}x{J["h"]} px is taller/wider than a screen at 2x (max 1400x1800)')
        flat = norm(' '.join(l['t'] for l in L))
        if R.get('unpriced_tokens', 0) > 0 and 'unpriced' not in flat: fail(f'{tag} unpriced tokens not shown')
        if sq(PRICE_NOTE) not in flat.replace(' ', ''): fail(f'{tag} price note missing')
        if w != '30d': continue
        # chart: colours are used only by the bars. Bars = runs of coloured columns; fit them to 30 day slots.
        # chart: only pixels below the category rows (their legend swatches are not bars)
        cat_bottom = max((l['y'] + l['h'] for l in cat_lines), default=0) + 6
        runs = [[r for r in rr if r[0] > cat_bottom] for rr in J['runs']]
        cols = [[sum(b - a + 1 for a, b, k in rr if k == i) for i in range(len(WASTE))] for rr in runs]; bars, x = [], 0
        while x < len(cols):
            if not sum(cols[x]): x += 1; continue
            x0 = x
            while x < len(cols) and sum(cols[x]): x += 1
            mid = max(range(x0, x), key=lambda i: sum(cols[i]))
            rr = sorted(runs[mid])
            bars.append({'cx': (x0 + x - 1) / 2, 'h': sum(cols[mid]), 'c': cols[mid], 'top': rr[0][0], 'base': rr[-1][1],
                         'gaps': [b[0] - a[1] - 1 for a, b in zip(rr, rr[1:]) if b[0] - a[1] - 1 > 1]})
        dv = [sum(ref['daily'].get(d, {}).get(p, {}).get('usd_' + k, 0) for k in WASTE) for d in days30]
        maxv, maxh = max(dv), max([b['h'] for b in bars] or [0])
        if maxv <= 0: continue
        if maxh < 80: fail(f'{tag} tallest bar {maxh}px < 80px'); continue
        tol = max(3, 0.1 * maxh)
        # geometry: every bar's segments touch (no gap over 1 px) and all bars stand on one baseline
        if bars:
            base = max(b['base'] for b in bars)
            for b in bars:
                if b['gaps']: fail(f'{tag} bar at x={b["cx"]} has gaps {b["gaps"]}')
                if abs(b['base'] - base) > 2: fail(f'{tag} bar at x={b["cx"]} floats {base - b["base"]}px above the baseline')
        # x axis: the first and last day are labelled MM-dd under their bars; the 30 slots lie evenly between them
        lab = lambda d: d[5:]
        fl = [l for l in L if l['t'].strip() == lab(days30[0])]; ll = [l for l in L if l['t'].strip() == lab(days30[-1])]
        # Vision sometimes misses one pale label; then one found label is enough, and the day grid comes from the
        # bars of the days that have waste (every such day has exactly one bar).
        found = fl[-1:] + ll[-1:]
        if not found: fail(f'{tag} axis labels {lab(days30[0])} / {lab(days30[-1])} both missing'); continue
        if any(l['y'] <= base for l in found): fail(f'{tag} axis labels are not under the bars')
        if fl and ll:
            x0 = fl[-1]['x'] + fl[-1]['w'] / 2; x29 = ll[-1]['x'] + ll[-1]['w'] / 2; pitch = (x29 - x0) / 29
        else:
            # anchor on the found label, try pitches that fit every bar, and take the one whose bar days match the
            # reference: all bars on days with waste, and every day whose bar must be 3 px or taller has one
            xs = sorted(b['cx'] for b in bars); anchor, ai = (found[0]['x'] + found[0]['w'] / 2, 0 if fl else 29)
            some = [i for i, v in enumerate(dv) if v > 0]; must = {i for i, v in enumerate(dv) if v / maxv * maxh >= 3}
            ds = [b - a for a, b in zip(xs, xs[1:])]; near = sorted(d for d in ds if ds and d < 1.3 * min(ds))
            step = near[len(near) // 2] if near else 0; pitch = None   # median of the one-day gaps
            for k in range(1, 7):
                pt = step / k if step else 0
                if pt <= 3: break
                idx = [round((x - anchor) / pt) + ai for x in xs]
                if all(abs(x - anchor - (i - ai) * pt) <= 0.2 * pt for x, i in zip(xs, idx)) and set(idx) <= set(some) and must <= set(idx):
                    pitch = pt; break
            if pitch is None: fail(f'{tag} one axis label missing and the bars do not give the day grid'); continue
            x0 = anchor - ai * pitch; x29 = x0 + 29 * pitch
        got = [None] * 30
        for b in bars:
            i = round((b['cx'] - x0) / pitch)
            if not 0 <= i <= 29 or abs(b['cx'] - x0 - i * pitch) > 0.3 * pitch or got[i]: fail(f'{tag} bar at x={b["cx"]} off the day grid'); continue
            got[i] = b
        best = (0, got)
        for d, g, v in zip(days30, best[1], dv):
            h = g['h'] if g else 0
            if abs(h - v / maxv * maxh) > tol: fail(f'{tag} {d} bar {h}px vs ref {v/maxv*maxh:.0f}px')
            for i, k in enumerate(WASTE):
                e = ref['daily'].get(d, {}).get(p, {}).get('usd_' + k, 0) / maxv * maxh
                if abs((g['c'][i] if g else 0) - e) > tol: fail(f'{tag} {d} {k} {g["c"][i] if g else 0}px vs ref {e:.0f}px')
    if shown['today'] == shown['30d']: fail(f'{p} today and 30d show the same numbers')
print('render', 'FAIL' if bad else 'OK', bad)
sys.exit(1 if bad else 0)
