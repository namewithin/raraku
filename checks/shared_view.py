"""The menu the MenuBarExtra shows and the PNG render use one SwiftUI view, MenuView:
it is declared once, the MenuBarExtra scene's content builds it, every ImageRenderer renders it (or the menu-bar label and glyph, which the MenuBarExtra label also uses),
and the RARAKU_RENDER_DIR path lives in the app target next to the scene.
Same configuration on both paths: every MenuView is built as exactly `MenuView(model: <name>)` with no
modifiers after it, and MenuView has no init of its own and no stored property but `model` (others must
be @State/@Environment), so no flag can make the render differ from the menu.
No render-mode branch: in the app target only the @main file may read the process (ProcessInfo,
CommandLine, getenv, RARAKU_RENDER_DIR); it declares no other view, and the render path may set nothing
on the model but `provider` and `window`. RarakuCore may read the environment (HOME, RARAKU_PRICES and the log folders) but never the arguments or the render switch.
Arg: source root (default .)."""
import glob, os, re, sys
os.chdir(sys.argv[1] if len(sys.argv) > 1 else '.')
src = {f: open(f).read() for f in glob.glob('Sources/**/*.swift', recursive=True)}
def strip(s): return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', '""', s, flags=re.S)
code = {f: strip(s) for f, s in src.items()}
bad = []
decl = [f for f, s in code.items() for _ in re.finditer(r'\bstruct\s+MenuView\b', s)]
if len(decl) != 1: bad.append(f'struct MenuView declared {len(decl)} times')
def block_after(s, i):
    j = s.index('{', i); d = 0
    for k in range(j, len(s)):
        d += {'{': 1, '}': -1}.get(s[k], 0)
        if d == 0: return s[j:k + 1]
scenes = [(f, m.start()) for f, s in code.items() for m in re.finditer(r'\bMenuBarExtra\s*[({]', s)]
if not scenes: bad.append('no MenuBarExtra')
for f, i in scenes:
    if 'MenuView(' not in block_after(code[f], i): bad.append(f'{f}: MenuBarExtra content does not build MenuView')
rends = [(f, m.start()) for f, s in code.items() for m in re.finditer(r'\bImageRenderer\s*\(', s)]
if not rends: bad.append('no ImageRenderer')
def parens(s, i):  # the balanced (...) starting at s[i]
    d = 0
    for k in range(i, len(s)):
        d += {'(': 1, ')': -1}.get(s[k], 0)
        if d == 0: return s[i:k + 1]
TINT = r'(\s*\.foregroundStyle\(\s*(?:Color\.\w+|\.black|\.white)\s*\))*'
EXACT = {'MenuBarGlyph': r'MenuBarGlyph\(\)', 'MenuBarLabel': r'MenuBarLabel\(\s*title\s*:\s*(?:[A-Za-z_][A-Za-z0-9_.]*|"")\s*\)'}
menu_renders = 0
for f, i in rends:
    s = code[f]; op = s.index('(', i); call = parens(s, op); args = call[1:-1].strip()
    m = re.match(r'content\s*:\s*', args)
    if not m: bad.append(f'{f}: ImageRenderer without content:'); continue
    e = args[m.end():]
    # the result must be written: save(ImageRenderer(...)[.at(scale: n)].cgImage, ...)
    if not (re.search(r'\bsave\(\s*$', s[:i]) and re.match(r'(\.at\(\s*scale\s*:\s*[\w.]+\s*\))?\.cgImage\b', s[op + len(call):])):
        bad.append(f'{f}: an ImageRenderer result is not passed straight to save(...cgImage, ...): {e[:40]!r}'); continue
    if re.fullmatch(r'MenuView\s*\(\s*model\s*:\s*[A-Za-z_][A-Za-z0-9_.]*\s*\)', e): menu_renders += 1; continue
    if any(re.fullmatch(x + TINT, e) for x in EXACT.values()): continue
    bad.append(f'{f}: an ImageRenderer renders something other than MenuView(model: x), MenuBarGlyph() or MenuBarLabel(title: x), with only .foregroundStyle(Color) after: {e[:60]!r}')
if rends and menu_renders == 0: bad.append('no ImageRenderer renders MenuView(model: x)')
for f, s in code.items():
    for name, x in EXACT.items():
        for m in re.finditer(r'\b' + name + r'\s*\(', s):
            if not re.match(x, s[m.start():]): bad.append(f'{f}: {name} built with other arguments: {s[m.start():m.start() + 60]!r}')
for f, i in scenes:
    blk = block_after(code[f], i); j = re.match(r'\s*label\s*:', code[f][i + code[f][i:].index(blk) + len(blk):])
    if not j: bad.append(f'{f}: the MenuBarExtra has no label:'); continue
    k = i + code[f][i:].index(blk) + len(blk) + j.end()
    lb = block_after(code[f], k)[1:-1]; lm = re.match(r'\s*' + EXACT['MenuBarLabel'], lb)
    rest = lb[lm.end():] if lm else ''
    if lm:  # only .task { ... } may follow
        while True:
            t = re.match(r'\s*\.task\s*\{', rest)
            if not t: break
            rest = rest[t.end() - 1 + len(block_after(rest, t.end() - 1)):]
    if not lm or rest.strip(): bad.append(f'{f}: the MenuBarExtra label is not exactly MenuBarLabel(title: x) (plus .task): {lb.strip()[:60]!r}')
for f, s in code.items():
    for m in re.finditer(r'\bMenuView\s*\(', s):
        if s[max(0, m.start() - 7):m.start()] == 'struct ': continue
        if not re.match(r'MenuView\s*\(\s*model\s*:\s*[A-Za-z_][A-Za-z0-9_.]*\s*\)(?!\s*\.)', s[m.start():]):
            bad.append(f'{f}: MenuView built other than as MenuView(model: x) with no modifiers: {s[m.start():m.start() + 60]!r}')
def members(name, allowed, loose):
    ds = [(f, m.start()) for f, c in code.items() for m in re.finditer(r'\bstruct\s+' + name + r'\b', c)]
    if len(ds) != 1: bad.append(f'struct {name} declared {len(ds)} times'); return
    f, i = ds[0]; body = block_after(code[f], i)
    inner, d = [], 0
    for ch in body[1:-1]:  # top-level members only; nested blocks become {}
        if ch == '{':
            if d == 0: inner.append('{}')
            d += 1
        elif ch == '}': d -= 1
        elif d == 0: inner.append(ch)
    top = ''.join(inner)
    if re.search(r'\binit\s*[?!]?\s*(<[^>]*>)?\s*\(', top): bad.append(f'{name} has its own init')
    for m in re.finditer(r'((?:@\w+(?:\([^)]*\))?\s*)*)(?:(?:private|fileprivate|internal|public|static|lazy|weak)\s+)*\b(?:let|var)\s+(\w+)\s*(:[^=\n{;]*)?(=)?', top):
        attrs, v = m.group(1), m.group(2)
        seg = re.sub(r'\([^)]*\)|<[^>]*>|\[[^\]]*\]', '', re.split(r'[;\n]', top[m.start():])[0])
        if ',' in seg: bad.append(f'{name}: more than one property in one declaration: {seg.strip()[:50]!r}')
        if v in allowed and (loose or not attrs.strip()): continue
        if loose and re.search(r'@(State|Environment)\b', attrs): continue
        if m.group(4) is None and not attrs.strip() and top[m.end():].lstrip().startswith('{'): continue  # computed: var x: T { ... }
        bad.append(f'{name} has a configurable stored property: {v}')
members('MenuView', {'model'}, True)
members('MenuBarGlyph', set(), False)
members('MenuBarLabel', {'title'}, False)
for f, c in code.items():
    if f.startswith('Sources/RarakuApp/') and re.search(r'\bextension\s+View\b[^{]*\{(?:[^{}]|\{[^{}]*\})*\bfunc\s+foregroundStyle\b', c):
        bad.append(f'{f}: extension View declares foregroundStyle (shadows the tint)')
PROC = re.compile(r'\b(ProcessInfo|CommandLine|getenv|environ)\b|RARAKU_RENDER_DIR')
mains = [f for f, c in code.items() if f.startswith('Sources/RarakuApp/') and re.search(r'@main\b', c)]
if len(mains) != 1: bad.append(f'app target has {len(mains)} @main files')
for f, raw in src.items():
    if f.startswith('Sources/RarakuApp/') and f not in mains and PROC.search(code[f] + ('RARAKU_RENDER_DIR' if 'RARAKU_RENDER_DIR' in raw else '')):
        bad.append(f'{f}: reads the process environment/arguments outside the @main file')
    if f.startswith('Sources/RarakuCore/'):
        for line in raw.splitlines():
            code_line = re.sub(r'//.*', '', line)
            if re.search(r'\b(CommandLine|getenv|environ)\b|RARAKU_RENDER_DIR', code_line):
                bad.append(f'{f}: reads arguments or the render switch from the process: {line.strip()[:80]}')
for f in mains:
    c = code[f]
    for m in re.finditer(r'\bstruct\s+(\w+)\s*:[^{]*\bView\b', c): bad.append(f'{f}: declares view {m.group(1)} in the @main file')
    if re.search(r'\bextension\s+MenuView\b', c): bad.append(f'{f}: extends MenuView in the @main file')
    for m in re.finditer(r'\b\w+\.(\w+)\s*=(?!=)', c):
        if m.group(1) not in ('provider', 'window'): bad.append(f'{f}: sets .{m.group(1)} (only provider/window may be set before rendering)')
app = [f for f in src if 'RARAKU_RENDER_DIR' in src[f]]
if not app or any(not f.startswith('Sources/RarakuApp/') for f in app): bad.append(f'RARAKU_RENDER_DIR handled outside the app target: {app}')
for b in bad: print('BAD', b)
print('shared view', 'FAIL' if bad else 'OK')
sys.exit(1 if bad else 0)
