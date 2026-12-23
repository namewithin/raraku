#!/bin/zsh
# Bundle builds as a menu-bar-only app, launches, and writes a fresh snapshot with both providers.
# The real logs are frozen first (live sessions keep writing them, which moves 'last' between the
# app's run and the reference's): a HOME whose log files are symlinks to the real files idle for
# 15+ minutes and copies of the rest. The app (started directly, with that HOME) and the reference read it.
set -euo pipefail
cd "${0:A:h}/.."
./scripts/bundle.sh >/dev/null
app=build/Raraku.app
[[ $(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' $app/Contents/Info.plist) == true ]]
fx=$(mktemp -d)
python3 - "$HOME" "$fx" <<'PY2'
import os, shutil, sys, time
src, dst = sys.argv[1], sys.argv[2]; n = 0
for top in ('.claude/projects', '.codex/sessions', '.codex/archived_sessions'):
    for root, _, files in os.walk(os.path.join(src, top)):
        for f in files:
            if not f.endswith('.jsonl'): continue
            a = os.path.join(root, f); b = os.path.join(dst, os.path.relpath(a, src))
            os.makedirs(os.path.dirname(b), exist_ok=True)
            if time.time() - os.path.getmtime(a) > 900: os.symlink(a, b)
            else: shutil.copy2(a, b)
            n += 1
assert n > 0, 'no logs found'
print('frozen', n, 'log files', file=sys.stderr)
PY2
snap="$fx/Library/Application Support/Raraku/snapshot.json"
# run our own copy of the executable with the frozen HOME; never touch an app the user may have open
HOME="$fx" $app/Contents/MacOS/Raraku >/dev/null 2>&1 &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT
for i in {1..120}; do [[ -f $snap ]] && break; sleep 1; done
[[ -f $snap ]] || { echo "no snapshot under the frozen HOME"; exit 1; }
kill -0 $pid
HOME="$fx" python3 checks/parity.py "$snap"
