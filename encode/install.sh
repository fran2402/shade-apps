#!/usr/bin/env bash
# Build shade-encode and install it to ~/.local (bin + .desktop file).
set -euo pipefail
cd "$(dirname "$0")"
python3 ../tools/check-keys.py
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local" "$@"
cmake --build build -j"$(nproc)"
cmake --install build
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
command -v HandBrakeCLI >/dev/null || echo "HandBrake is missing: sudo pacman -S handbrake-cli"
echo "installed: $HOME/.local/bin/shade-encode"
