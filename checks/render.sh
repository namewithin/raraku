#!/bin/zsh
# The bundled app itself (launched with RARAKU_RENDER_DIR) renders its menu view - the same view value its
# MenuBarExtra scene shows - for each provider and two windows to PNG, then exits. Vision OCR of each PNG
# and a pixel scan of the chart bars must match the reference (see render_verify.py).
set -e
out=$(mktemp -d)
swiftc -O checks/ocr.swift -o $out/ocr 2>/dev/null
./scripts/bundle.sh >/dev/null
python3 reference/analyze.py > $out/ref.json
RARAKU_RENDER_DIR=$out build/Raraku.app/Contents/MacOS/Raraku &
pid=$!
for i in {1..180}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
kill $pid 2>/dev/null && { echo 'app did not exit after rendering'; exit 1; }
for p in claude codex; do
  for w in today 30d; do
    [[ -s $out/$p-$w.png ]] || { echo "missing $p-$w.png"; exit 1; }
    $out/ocr "$out/$p-$w.png" > "$out/$p-$w.json"
  done
done
python3 checks/render_verify.py $out
