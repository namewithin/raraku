import json, os, sys, time
from PIL import Image, ImageDraw, ImageFont
S = sys.argv[1]; ref = json.load(open(f'{S}/ref.json'))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from spec import WASTE as W, LABEL, CAUSE, HINT, COLOR as COL
WRAP = lambda s, n=60: [s[i:i+n] for i in range(0, len(s), n)] if False else __import__('textwrap').wrap(s, n)
f = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf', 22)
big = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf', 60)
SW, SWC, CX = 20, {}, 0
def nm(s):  # like the app: a long name is cut and ends with an ellipsis
    b = os.path.basename(s['project'].rstrip('/')) or s['project'] or s['id'][:8]
    return b if len(b) <= 24 else b[:24] + '...'
import datetime as _dt  # whole calendar days (DST-safe)
days = [(_dt.date.today() - _dt.timedelta(days=i)).isoformat() for i in range(29, -1, -1)]
for p in ('claude', 'codex'):
  for w in ('today', '30d'):
    R = ref['windows'][w].get(p, {'usd_waste': 0, 'usd_total': 0}); im = Image.new('RGB', (1000, 1700), 'white'); d = ImageDraw.Draw(im); y = 20
    t = lambda s: d.text((20, y), s, fill='black', font=f)
    tx = lambda x, s, ft=f: d.text((x, y), s, fill='black', font=ft)
    tx(20, f"${R['usd_waste']:,.2f}", big); tx(300, f"wasted - {100*R['usd_waste']/(R['usd_total'] or 1):.1f}% of ${R['usd_total']:,.2f}"); y += 70
    for k in W:
      v = R.get('usd_'+k, 0); d.rectangle([SW, y + 2, SW + 19, y + 21], fill=COL[SWC.get(k, k)]); tx(50, f"{LABEL[k]}   ${v:,.2f}   {100*v/(R['usd_total'] or 1):.1f}%"); y += 36
    y += 10; top = 300; base = y + top
    dv = {dd: ref.get('daily', {}).get(dd, {}).get(p, {}) for dd in days}
    mx = max(sum(v.get('usd_'+k, 0) for k in W) for v in dv.values()) or 1
    for i, dd in enumerate(days):
      x = 30 + i * 23; yy = base
      for k in W:
        h = dv[dd].get('usd_'+k, 0) / mx * top
        if h >= 0.5: d.rectangle([x, yy - round(h), x + 14, yy - 1], fill=COL[k])
        yy -= round(h)
    small = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf', 22)
    d.text((30 + 7 - 22, base + 14), days[0][5:], fill='black', font=small); d.text((30 + 29*23 + 7 - 22, base + 14), days[-1][5:], fill='black', font=small)
    y = base + 60
    tops = (ref.get('top_sessions_usd', {}).get(w, {}).get(p) or [])[:10]
    for i, s in enumerate(tops):
      tx(20, f"{nm(s)}  {time.strftime('%Y-%m-%d', time.localtime(s['last']))}  ${s['usd_waste']:,.2f} of ${s['usd_total']:,.2f} ({100*s['usd_waste']/(s['usd_total'] or 1):.1f}%)")
      tx(780 + CX * i, CAUSE[s['cause']]); y += 30
    y += 12
    for c in sorted({s['cause'] for s in tops}):
      for ln in WRAP(CAUSE[c] + ': ' + HINT[c], 70): t(ln); y += 28
      y += 10
    if R.get('unpriced_tokens'): t('Unpriced tokens: ' + str(R['unpriced_tokens'])); y += 30
    t('API list prices, not your subscription bill')
    im.save(f'{S}/{p}-{w}.png')
