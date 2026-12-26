#!/usr/bin/env bash
# Build shade-studio and install it to ~/.local (bin + .desktop file). The first build compiles
# PhotoCraft's and VectorCraft's engines and takes long (a quarter of an hour or more); after that only what changed.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$PATH:$HOME/.cargo/bin"
rust="$(cd engine && cargo --version 2>/dev/null | cut -d' ' -f2 || true)"
if [ -z "$rust" ] || [ "$(printf '%s\n' 1.100 "$rust" | sort -V | head -1)" != 1.100 ]; then
    echo "the engine needs Rust 1.100 or newer (found: ${rust:-none}): rustup update stable" >&2
    exit 1
fi
python3 ../tools/check-keys.py
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local" "$@"
cmake --build build -j"$(nproc)"
cmake --install build
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
echo "installed: $HOME/.local/bin/shade-studio"
