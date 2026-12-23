"""Two analyzer outputs (reference, Swift CLI) must be equal: a missing number counts as 0, floats may differ by
1e-6 relative (1e-9 absolute). Top-level generated_at, scan, prices_as_of and version are ignored.
Usage: exact.py REF.json CLI.json"""
import json, sys
SKIP = {'generated_at', 'scan', 'prices_as_of', 'version'}
diffs = []
def cmp(a, b, path):
    if isinstance(a, dict) or isinstance(b, dict):
        a = a if isinstance(a, dict) else {}; b = b if isinstance(b, dict) else {}
        for k in sorted(set(a) | set(b)):
            if path == '' and k in SKIP: continue
            cmp(a.get(k, 0), b.get(k, 0), f'{path}.{k}')
    elif isinstance(a, list) or isinstance(b, list):
        if not (isinstance(a, list) and isinstance(b, list)) or len(a) != len(b): diffs.append(f'{path}: list differs'); return
        for i, (x, y) in enumerate(zip(a, b)): cmp(x, y, f'{path}[{i}]')
    elif isinstance(a, (int, float)) and isinstance(b, (int, float)) and not isinstance(a, bool):
        if abs(a - b) > max(1e-9, 1e-6 * max(abs(a), abs(b))): diffs.append(f'{path}: {a} vs {b}')
    elif a != b: diffs.append(f'{path}: {a!r} vs {b!r}')
cmp(json.load(open(sys.argv[1])), json.load(open(sys.argv[2])), '')
for d in diffs[:20]: print('BAD', d)
print('exact', 'FAIL' if diffs else 'OK'); sys.exit(1 if diffs else 0)
