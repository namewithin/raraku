#!/bin/zsh
# Real logs: the second (incremental) CLI run must take under 5 s.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release
.build/release/raraku --json >/dev/null
s=$(python3 -c 'import time;print(time.time())')
.build/release/raraku --json >/dev/null
python3 -c "import time,sys; d=time.time()-$s; print('warm run', round(d,2),'s'); sys.exit(0 if d<5 else 1)"
