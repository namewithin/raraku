#!/bin/zsh
# All checks that need nothing but this repo and the Xcode command line tools: build, unit tests, the
# reference against the CLI on a fixture home, the app's rendered menu. No logs, no Pillow, no network.
# `--real` adds the checks that read your own logs under $HOME (slow, results differ per machine).
set -euo pipefail
cd "${0:A:h}/.."
# the checks must not read the caller's settings
unset RARAKU_CLAUDE_DIR RARAKU_CODEX_DIR RARAKU_PRICES
real=0
[[ ${1:-} == --real ]] && real=1
n=0
step() { print -- "== $1"; }
ok() { n=$((n + 1)); }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

step "build (release)"
swift build -c release
ok

step "unit tests"
swift test
ok

step "checks/spec.py matches Category.swift"
python3 checks/spec.py
ok

step "fixture: model switch, reference and CLI"
python3 checks/ref_fixture.py
ok

step "fixture: compact loop, reference and CLI"
python3 checks/compact_fixture.py
ok

step "fixture: CLI and reference match (tolerant, then exact)"
fx=$(python3 checks/render_fixture.py "$tmp/home")
HOME=$fx python3 checks/parity.py
HOME=$fx python3 reference/analyze.py > "$tmp/ref.json"
HOME=$fx .build/release/raraku --json > "$tmp/cli.json"
python3 checks/exact.py "$tmp/ref.json" "$tmp/cli.json"
ok

step "menu view is shared by the menu bar scene and the render"
python3 checks/shared_view.py .
zsh checks/shared_view_selftest.sh
ok

step "app renders its menu for the fixture (OCR and chart pixels)"
swiftc -O checks/ocr.swift -o "$tmp/ocr" 2>/dev/null
mkdir "$tmp/png"
HOME=$fx RARAKU_RENDER_DIR="$tmp/png" .build/release/RarakuApp &
pid=$!
for i in {1..120}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill $pid 2>/dev/null; then echo 'app did not exit after rendering'; exit 1; fi
rc=0; wait $pid || rc=$?
(( rc == 0 )) || { echo "app exited with status $rc"; exit 1; }
for g in menubar-glyph menubar-label-light menubar-label-dark; do
  [[ -s "$tmp/png/$g.png" ]] || { echo "missing or empty $g.png"; exit 1; }
done
for p in claude codex; do for w in today 30d; do
  [[ -s "$tmp/png/$p-$w.png" ]] || { echo "missing $p-$w.png"; exit 1; }
  "$tmp/ocr" "$tmp/png/$p-$w.png" > "$tmp/png/$p-$w.json"
done; done
HOME=$fx python3 reference/analyze.py > "$tmp/png/ref.json"
python3 checks/render_verify.py "$tmp/png"
ok

if (( real )); then
  step "real logs: CLI and reference"
  python3 checks/parity.py
  ok
  step "real logs: compact_loop is visible"
  python3 checks/compact_real.py
  ok
  step "real logs: render verifier rejects wrong menus (needs Pillow)"
  zsh checks/render_selftest.sh
  ok
  step "real logs: bundled app writes a snapshot that matches"
  zsh checks/app.sh
  ok
  step "real logs: bundled app renders the menu"
  zsh checks/render.sh
  ok
  step "real logs: speed"
  zsh checks/speed.sh
  ok
fi

print -- "RARAKU-CHECKS-PASSED $n"
