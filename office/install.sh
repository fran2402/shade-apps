#!/usr/bin/env bash
# Build shade-write, shade-sheets and shade-slides and install them to ~/.local (bin + .desktop files). The first
# build compiles the three engines and takes a while; after that only what changed.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$PATH:$HOME/.cargo/bin"
rust="$(cd engine/deck && cargo --version 2>/dev/null | cut -d' ' -f2 || true)"
if [ -z "$rust" ] || [ "$(printf '%s\n' 1.95 "$rust" | sort -V | head -1)" != 1.95 ]; then
    echo "the engines need Rust 1.95 or newer (found: ${rust:-none}): rustup update stable" >&2
    exit 1
fi
python3 ../tools/check-keys.py
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local" "$@"
cmake --build build -j"$(nproc)"
cmake --install build
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
echo "installed: $HOME/.local/bin/shade-write, shade-sheets, shade-slides"
