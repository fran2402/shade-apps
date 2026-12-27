#!/usr/bin/env bash
# Build the shade apps (pdf, edit, files, settings, video, photos, organizer, weather, print) and install them to ~/.local (bin + .desktop files).
# The others (office, studio, film, audio, encode, develop) have an install.sh of their own; --all builds those too.
# --prebuilt compiles nothing: it installs all of them from the latest release on GitHub (x86_64, an up-to-date Arch).
set -euo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = --prebuilt ]; then      # packed by tools/release.sh
    [ "$(uname -m)" = x86_64 ] || { echo "the release is for x86_64: build with --all instead" >&2; exit 1; }
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fL --progress-bar -o "$tmp/apps.tar.zst" "https://github.com/fran2402/shade-apps/releases/latest/download/shade-apps-x86_64.tar.zst"
    mkdir "$tmp/tree"
    tar --zstd -xf "$tmp/apps.tar.zst" -C "$tmp/tree"
    sed -i "s|@PREFIX@|$HOME/.local|" "$tmp"/tree/share/dbus-1/services/*.service
    mkdir -p "$HOME/.local"
    cp -r --remove-destination "$tmp/tree/." "$HOME/.local/"
    for bin in "$tmp"/tree/bin/*; do      # a newer system can have dropped a library version they were linked with
        missing="$(ldd "$bin" 2>&1 | grep 'not found' | sed 's/^[[:space:]]*//' || true)"
        [ -z "$missing" ] || printf 'warning: %s does not start here (install the packages in README.md, or build it):\n%s\n' "$(basename "$bin")" "$missing" >&2
    done
else
    python3 tools/check-keys.py
    cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local"
    cmake --build build -j"$(nproc)"
    cmake --install build
fi
# OpenMoji (CC BY-SA 4.0): the flags in shade-video's language picker
FONTS="$HOME/.local/share/shade/fonts"
if [ ! -f "$FONTS/OpenMoji-color-glyf_colr_0.ttf" ]; then
    mkdir -p "$FONTS"
    curl -sSLf -o "$FONTS/OpenMoji-color-glyf_colr_0.ttf" \
        "https://github.com/hfg-gmuend/openmoji/raw/17.0.0/font/OpenMoji-color-glyf_colr_0/OpenMoji-color-glyf_colr_0.ttf" \
        || echo "couldn't fetch OpenMoji: the language picker shows no flags" >&2
fi
# shade-settings and the shell share this file; the shell watches it, so it should exist from the start
mkdir -p "$HOME/.config/shade" "$HOME/.cache/shade"
[ -f "$HOME/.config/shade/settings.json" ] || echo "{}" > "$HOME/.config/shade/settings.json"
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
echo "installed: $HOME/.local/bin/shade-pdf, shade-edit, shade-files, shade-settings, shade-video, shade-photos, shade-organizer, shade-weather, shade-print"
if [ "${1:-}" = --all ]; then      # each on its own: one that fails doesn't stop the rest
    for app in develop office studio film audio encode; do
        echo "==> $app"
        "./$app/install.sh" || echo "warning: $app was not installed" >&2
    done
fi
