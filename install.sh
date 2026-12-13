#!/usr/bin/env bash
# Build the shade apps (pdf, edit, files, settings, video, photos, organizer, weather, maps) and install them to ~/.local (bin + .desktop files).
set -euo pipefail
cd "$(dirname "$0")"
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local"
cmake --build build -j"$(nproc)"
cmake --install build
# shade-settings and the shell share this file; the shell watches it, so it should exist from the start
mkdir -p "$HOME/.config/shade" "$HOME/.cache/shade"
[ -f "$HOME/.config/shade/settings.json" ] || echo "{}" > "$HOME/.config/shade/settings.json"
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
echo "installed: $HOME/.local/bin/shade-pdf, shade-edit, shade-files, shade-settings, shade-video, shade-photos, shade-organizer, shade-weather, shade-maps"
