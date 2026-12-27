#!/usr/bin/env bash
# Pack every built app and publish it as a GitHub release, for `install.sh --prebuilt` on other machines.
# Run ./install.sh --all first: this compiles nothing. --pack stops at the archive (build/shade-apps-x86_64.tar.zst).
set -euo pipefail
cd "$(dirname "$0")/.."
[ -z "$(git status --porcelain)" ] || { echo "commit first: a release must match its source" >&2; exit 1; }
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
for app in . develop office studio film audio encode; do
    cmake --install "$app/build" --prefix "$stage" --strip >/dev/null
done
# D-Bus wants whole paths: install.sh fills them in
sed -i 's|^Exec=.*/bin/|Exec=@PREFIX@/bin/|' "$stage"/share/dbus-1/services/*.service
# the licenses of the Rust crates that are linked in
for lock in */engine/Cargo.toml office/engine/*/Cargo.toml; do
    [ -f "$(dirname "$lock")/Cargo.lock" ] || continue
    cargo metadata --quiet --locked --format-version 1 --filter-platform x86_64-unknown-linux-gnu --manifest-path "$lock"
done | python3 -c '
import json, pathlib, shutil, sys
out, listed = pathlib.Path(sys.argv[1]), set()
for line in sys.stdin:
    for p in json.loads(line)["packages"]:
        if not p["source"]:
            continue
        name = p["name"] + "-" + p["version"]
        listed.add(name + "  " + (p["license"] or "see its files") + "  " + (p["repository"] or ""))
        folder = pathlib.Path(p["manifest_path"]).parent
        for d in [folder, *folder.parents]:         # a crate of a workspace: the license is at the top of it
            found = [f for f in d.iterdir() if f.is_file() and f.name.upper().startswith(("LICEN", "COPYING", "NOTICE"))]
            if found or d.parent.parent.name in ("checkouts", "src"):
                break
        for f in found:
            (out / name).mkdir(parents=True, exist_ok=True)
            shutil.copy(f, out / name / f.name)
out.mkdir(parents=True, exist_ok=True)
(out / "crates.txt").write_text("\n".join(sorted(listed)) + "\n")
' "$stage/share/licenses/shade-apps"
archive=build/shade-apps-x86_64.tar.zst
tar -C "$stage" --owner=0 --group=0 --sort=name -cf - . | zstd -T0 -19 -qf -o "$archive"
ls -lh "$archive"
[ "${1:-}" != --pack ] || exit 0
[ -n "$(git branch -r --contains HEAD)" ] || { echo "push first: the release points at this commit" >&2; exit 1; }
tag="$(date +%Y.%m.%d)"
gh release create "$tag" "$archive" --target "$(git rev-parse HEAD)" --title "$tag" \
    --notes "Every app, compiled for x86_64 on Arch Linux ($(pacman -Q qt6-base libmupdf mpv | paste -sd, | sed 's/,/, /g')). Install with \`./install.sh --prebuilt\`."
