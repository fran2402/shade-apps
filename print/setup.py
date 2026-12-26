#!/usr/bin/env python3
"""What makes shade-print the print dialog of every app. Printers → Apps runs it; every step can be repeated.

  setup.py status      what is in place, as JSON
  setup.py system      as root: CUPS and what finds printers, and the "Shade" queue (queue/shade)
  setup.py apps        as you: send the apps' print dialogs to it
  setup.py undo        as you: the apps' own dialogs again (the queue stays: remove it with `lpadmin -x Shade`)

Three roads lead to the dialog:
  portal    GTK, Chromium, Electron and Flatpak apps ask xdg-desktop-portal, and that asks shade-print
  queue     whatever prints to the default printer without asking (Firefox and its relatives, told not to
            show their own) or after a dialog of its own (Qt) prints to "Shade", which opens the dialog
  browsers  have a preview inside the page: a preference (Firefox …) or a flag (Helium) skips it
"""
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
QUEUE = "Shade"
PACKAGES = ["cups", "cups-filters", "ipp-usb", "nss-mdns", "avahi"]
MARK = "shade-print"
home = Path.home()
config = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config")


def out(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=15, env={**os.environ, "LC_ALL": "C"}).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def write(path, text):
    """keeps the first version beside it, and never leaves half a file"""
    path.parent.mkdir(parents=True, exist_ok=True)
    keep = path.with_name(path.name + ".before-shade-print")
    if path.exists():
        if path.read_text() == text:
            return
        if not keep.exists():
            shutil.copy2(path, keep)
    new = path.with_name(path.name + ".new-shade-print")
    new.write_text(text)
    if path.exists():
        shutil.copymode(path, new)
    os.replace(new, path.resolve() if path.is_symlink() else path)


def block(path, body, comment, on):
    """our lines in someone else's file, between two marks"""
    old = path.read_text() if path.exists() else ""
    a, b = f"{comment} >>> {MARK}", f"{comment} <<< {MARK}"
    rest = re.sub(rf"\n?{re.escape(a)}\n.*?{re.escape(b)}\n", "", old, flags=re.S)
    if on:
        rest = rest + ("" if not rest or rest.endswith("\n") else "\n") + ("\n" if rest else "") + f"{a}\n{body.strip()}\n{b}\n"
    if rest != old:
        write(path, rest)


def has_block(path):
    return path.exists() and f">>> {MARK}" in path.read_text(errors="replace")


# ── the apps
portals = config / "xdg-desktop-portal/hyprland-portals.conf"
hypr = config / "hypr/hyprland.lua"
helium = config / "helium-browser-flags.conf"
LINE = "org.freedesktop.impl.portal.Print=shade-print"

HYPR = """
-- every app's print dialog is shade-print (Printers -> Apps writes this block)
hl.env("GTK_USE_PORTAL", "1")      -- GTK 3 asks the portal for its print dialog (and its file dialogs)
hl.window_rule({
    name  = "shade-print-dialog",
    match = { class = "^shade-print-dialog$" },

    float = true,
    size  = "1040 720",
    move  = "(monitor_w / 2 - window_w / 2) (monitor_h / 2 - window_h / 2)",
})
"""
GECKO = f"""
// prints straight to the default printer, "{QUEUE}", and that opens the print dialog (Printers -> Apps writes this block)
user_pref("print.always_print_silent", true);
user_pref("print_printer", "{QUEUE}");
// GTK_USE_PORTAL is there for printing: these stay as they were
user_pref("widget.use-xdg-desktop-portal.native-messaging", 0);
user_pref("widget.use-xdg-desktop-portal.location", 0);
user_pref("widget.use-xdg-desktop-portal.open-uri", 0);
"""
# (Firefox copies what user.js says into its own preferences: taking the lines out wouldn't undo them)
GECKO_OFF = """
user_pref("print.always_print_silent", false);
user_pref("print_printer", "");
user_pref("widget.use-xdg-desktop-portal.native-messaging", 2);
user_pref("widget.use-xdg-desktop-portal.location", 2);
user_pref("widget.use-xdg-desktop-portal.open-uri", 2);
"""


def gecko_on(profile):
    js = profile / "user.js"
    return js.exists() and 'user_pref("print.always_print_silent", true);' in js.read_text(errors="replace")


def gecko_profiles():
    """[(app, folder)] of the profiles of Firefox and its relatives"""
    found = []
    for name, root in (("Firefox", home / ".mozilla/firefox"), ("Firefox", config / "mozilla/firefox"), ("Zen", home / ".zen"),
                       ("Zen", config / "zen"), ("Zotero", home / ".zotero/zotero"), ("LibreWolf", home / ".librewolf"),
                       ("Thunderbird", home / ".thunderbird")):
        found += [(name, p.parent) for p in sorted(root.glob("*/prefs.js"))]
    return found


def queue_there():
    return bool(re.search(rf"^device for {QUEUE}: shade:", out("lpstat", "-v", QUEUE), re.M))


def status():
    # (cupsd is for root alone: that it is there, not that we could run it)
    missing = [p for p in ("cupsd", "lpadmin") if not Path("/usr/bin", p).exists()]
    apps = {}
    for name, p in gecko_profiles():
        apps[name] = apps.get(name, True) and gecko_on(p)
    if shutil.which("helium-browser"):
        apps["Helium"] = has_block(helium)
    print(json.dumps({
        "installed": not missing,
        "running": "is running" in out("lpstat", "-r"),
        "queue": queue_there(),
        "default": bool(re.search(rf"destination: {QUEUE}$", out("lpstat", "-d"), re.M)),
        "portal": portals.exists() and LINE in portals.read_text(),
        "gtk": has_block(hypr),
        "browsers": [{"name": n, "on": on} for n, on in apps.items()],
    }))


def apps(on):
    # the portal: which one answers for Print
    lines = [l for l in (portals.read_text().splitlines() if portals.exists() else ["[preferred]", "default=hyprland;gtk"])
             if not l.startswith("org.freedesktop.impl.portal.Print=")]
    if on:
        at = next((i for i, l in enumerate(lines) if l.strip() == "[preferred]"), None)
        if at is None:
            lines, at = ["[preferred]"] + lines, 0
        end = next((i for i in range(at + 1, len(lines)) if lines[i].startswith("[")), len(lines))
        while end > at + 1 and not lines[end - 1].strip():
            end -= 1
        lines.insert(end, LINE)
    write(portals, "\n".join(lines) + "\n")
    if hypr.exists():
        block(hypr, HYPR, "--", on)
    # these skip their own dialog, so only once the queue is there to show another
    queue = on and queue_there()
    for _, p in gecko_profiles():
        if queue or has_block(p / "user.js"):
            block(p / "user.js", GECKO if queue else GECKO_OFF, "//", True)
    if shutil.which("helium-browser") or has_block(helium):
        block(helium, "--disable-print-preview", "#", on)
    if queue:
        out("lpoptions", "-d", QUEUE)
    elif not on:
        # lpoptions has no "no default": take the line out
        mine = home / ".cups/lpoptions"
        if mine.exists():
            write(mine, re.sub(rf"^Default {QUEUE}\b", f"Dest {QUEUE}", mine.read_text(), flags=re.M))
    # it reads which portal to ask when it starts
    subprocess.run(["systemctl", "--user", "try-restart", "xdg-desktop-portal.service"], check=False)


# ── the system, as root
def system():
    if os.geteuid() != 0:
        sys.exit("setup.py system: needs root")
    need = [p for p in PACKAGES if subprocess.run(["pacman", "-Q", p], capture_output=True).returncode]
    if need:
        r = subprocess.run(["pacman", "-S", "--needed", "--noconfirm", *need], capture_output=True, text=True)
        if r.returncode:
            print(r.stderr[-2000:], file=sys.stderr)
            sys.exit("Couldn't install " + ", ".join(need) + ". Update the system first (its package list may be old), then try again.")

    # printers are found under names in .local: nss-mdns looks those up, and before anything that says "no such host"
    nss = Path("/etc/nsswitch.conf")
    text = nss.read_text()
    if "mdns" not in text:
        write(nss, re.sub(r"^(hosts:\s*)((?:mymachines\s+)?)", r"\1\2mdns_minimal [NOTFOUND=return] ", text, count=1, flags=re.M))
    subprocess.run(["systemctl", "enable", "--now", "avahi-daemon.service", "cups.service"], check=True)

    # (root's own copy: what root runs must not be a file the user can change)
    backend = Path("/usr/lib/cups/backend") / "shade"
    shutil.copyfile(HERE / "shade", backend)
    os.chown(backend, 0, 0)
    backend.chmod(0o700)
    subprocess.run(["lpadmin", "-p", QUEUE, "-v", "shade:/", "-P", str(HERE / "shade.ppd"), "-D", "Shade print dialog",
                    "-o", "printer-error-policy=abort-job", "-o", "printer-is-shared=false", "-E"], check=True)


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) == 2 else ""
    steps = {"status": status, "system": system, "apps": lambda: apps(True), "undo": lambda: apps(False)}
    if what not in steps:
        sys.exit(__doc__)
    steps[what]()
