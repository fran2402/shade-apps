#!/usr/bin/env bash
# Redraw the app icons (../concepts/make5.py) and copy them here under the names of the apps.
set -euo pipefail
cd "$(dirname "$0")"
python3 ../concepts/make5.py
for a in write sheets slides pdf edit photos develop studio video film audio encode files organizer weather settings printers; do
    to=shade-${a/printers/print}.svg
    cp "../concepts/svg/z-$a.svg" "$to"
    cp "../concepts/svg/zs-$a.svg" "small/$to"
done
