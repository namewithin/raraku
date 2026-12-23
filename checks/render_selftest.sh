#!/bin/zsh
# Real logs and Pillow needed (run by checks/run.sh --real). The render verifier passes a correct synthetic menu and fails each wrong one
# (bars shifted a day, two category values swapped, sessions reversed, only 3 of 10 sessions, a session total off,
# a hint under the wrong cause, an image taller than a screen,
# hint cut to its first sentence (no advice), bars shifted against unchanged axis labels,
# gaps inside stacked bars, a bar floating above the baseline, axis labels above the bars,
# no legend swatches, swatch colours swapped, a small waste headline, a ragged cause column).
set -e
S=$(mktemp -d); swiftc -O checks/ocr.swift -o $S/ocr 2>/dev/null
python3 reference/analyze.py > $S/ref.json 2>/dev/null
go() { PYTHONPATH=checks python3 $1 $S && for n in claude-today claude-30d codex-today codex-30d; do $S/ocr $S/$n.png > $S/$n.json; done && python3 checks/render_verify.py $S >/dev/null; }
go checks/synth_menu.py || { echo "verifier rejects the correct synthetic menu"; python3 checks/render_verify.py $S | head -5; exit 1; }
python3 - $S <<'PY'
import sys; S = sys.argv[1]; s = open('checks/synth_menu.py').read()
m = {'shift': s.replace('range(29, -1, -1)]', 'range(30, 0, -1)]'),
     'swap': s.replace("v = R.get('usd_'+k, 0); d.rectangle", "v = R.get('usd_'+{'expired':'invalidated','invalidated':'expired'}.get(k,k), 0); d.rectangle"),
     'reverse': s.replace("or [])[:10]", "or [])[:10][::-1]"),
     'only3': s.replace("or [])[:10]", "or [])[:3]"),
     'total': s.replace("of ${s['usd_total']:,.2f}", "of ${s['usd_total']*1.3:,.2f}"),
     'nohint': s.replace("WRAP(CAUSE[c] + ': ' + HINT[c], 70)", "WRAP(CAUSE[c] + ': ' + HINT[c].split('.')[0] + '.', 70)"),
     'hintswap': s.replace("WRAP(CAUSE[c] + ': ' + HINT[c], 70)", "WRAP(CAUSE[c] + ': ' + HINT[{'expired':'invalidated','invalidated':'expired'}.get(c,c)], 70)"),
     'tall': s.replace("(1000, 1700)", "(1000, 1900)"),
     'noswatch': s.replace("SW, SWC, CX = 20, {}, 0", "SW, SWC, CX = -40, {}, 0"),
     'swatchswap': s.replace("SW, SWC, CX = 20, {}, 0", "SW, SWC, CX = 20, {'expired': 'invalidated', 'invalidated': 'expired'}, 0"),
     'smallhero': s.replace("tx(20, f\"${R['usd_waste']:,.2f}\", big)", "tx(20, f\"${R['usd_waste']:,.2f}\")"),
     'causecol': s.replace("SW, SWC, CX = 20, {}, 0", "SW, SWC, CX = 20, {}, 3"),
     'axis': s.replace("x = 30 + i * 23; yy = base", "x = 30 + (i + 1) * 23; yy = base"),
     'gap': s.replace("yy -= round(h)", "yy -= round(h) + 6"),
     'float': s.replace("x = 30 + i * 23; yy = base", "x = 30 + i * 23; yy = base - (20 if i == 29 else 0)"),
     'labels_above': s.replace("base + 14", "base - 330")}
for k, v in m.items():
    assert v != s, k; open(f'{S}/m_{k}.py', 'w').write(v)
PY
for k in shift swap reverse only3 total nohint hintswap tall axis gap float labels_above noswatch swatchswap smallhero causecol; do if go $S/m_$k.py; then echo "verifier missed $k"; exit 1; fi; done
echo selftest OK
