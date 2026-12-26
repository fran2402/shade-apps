#!/usr/bin/env python3
"""Hold every app to the shared keys (common/qml/Keymap.qml). Fails when an app
- writes out a key that Keymap has, or uses StandardKey (what that is differs by desktop),
- binds one key twice without a condition (then neither works),
- names a key in a tooltip that it doesn't bind."""
import re, sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
keymap = (root / "common/qml/Keymap.qml").read_text()
names = {n: re.findall(r'"([^"]+)"', keys) for n, keys in re.findall(r"property var (\w+): \[(.*?)\]\s*(?://.*)?$", keymap, re.M)}
appkeys = {k for n in ("quit", "interfaceLarger", "interfaceSmaller", "interfaceReset") for k in names[n]}
# letters and bare arrows mean what the app is about; the rest of the shared keys are taken everywhere
formatting = ("bold", "italic", "underline", "strike", "code", "link", "newTab", "closeTab")   # (and tabs: only where there are any)
taken = {k: n for n, keys in names.items() if n not in formatting for k in keys if "+" in k and not k.startswith("Shift+Space") or re.fullmatch(r"F\d+|Delete", k)}
taken |= {f"Ctrl+{n}": f"view({n})" for n in range(1, 9)}
errors = []


def blocks(text):
    """(line, body) of every Shortcut { … }"""
    for m in re.finditer(r"\bShortcut\s*\{", text):
        depth, i = 1, m.end()
        while depth and i < len(text):
            depth += {"{": 1, "}": -1}.get(text[i], 0) if text[i - 1:i + 2] not in ('"{"', '"}"') else 0
            i += 1
        yield text.count("\n", 0, m.start()) + 1, text[m.end():i - 1]


# the office apps share a window (office/ui), so what that binds is bound in each of them
apps = sorted(p.parent for p in [*root.glob("*/Main.qml"), *root.glob("office/*/Main.qml")])
for app in apps:
    files = sorted(app.glob("*.qml")) + (sorted((root / "office/ui").glob("*.qml")) if app.parent.name == "office" else [])
    bound, seen = set(appkeys), {}
    for f in files:
        text = f.read_text()
        for line, body in blocks(text):
            where = f"{f.relative_to(root)}:{line}"
            head = re.split(r"\bonActivated\b", body)[0]
            spec = re.search(r"""\bsequences?:\s*(\[.*?\](?=\s*(?:;|\n|$))|(?:"[^"\n]*"|[^;\n])+)""", head, re.S)
            if not spec:
                errors.append(f"{where}: a Shortcut without keys")
                continue
            spec = spec[1]
            if "StandardKey" in spec:
                errors.append(f"{where}: StandardKey differs by desktop: use Keymap")
            keys = re.findall(r'"((?:[^"\\]|\\.)+)"', spec)
            for k in keys:
                if k in taken or k == "Ctrl+":
                    errors.append(f"{where}: {k} is shared: " + (f"Keymap.{taken[k]}" if k in taken else "Keymap.view(n)"))
            for n, arg in re.findall(r"Keymap\.(\w+)(?:\(([^)]*)\))?", spec):
                if n in ("view", "heading"):
                    keys += [f"Ctrl+{arg}"] if arg.strip().isdigit() else [f"Ctrl+{i}" for i in range(1, 9)]
                elif n in names:
                    keys += names[n]
                    if names[n][0] in appkeys:
                        errors.append(f"{where}: AppKeys has {names[n][0]} already: bound twice, neither works")
                else:
                    errors.append(f"{where}: there is no Keymap.{n}")
            for k in keys:
                if "enabled:" not in head:
                    if k in seen:
                        errors.append(f"{where}: {k} is also bound at {seen[k]}: neither works")
                    seen[k] = where
            bound |= set(keys)
        # keys handled where the focus is (Keys.onPressed) count as bound too
        if "ControlModifier" in text and re.search(r"Key_(Return|Enter)|onReturnPressed", text):
            bound.add("Ctrl+Enter")
        # and what a text field does by itself
        if re.search(r"\b(TextArea|TextEdit)\b", text):
            bound |= {k for n in ("undo", "redo", "cut", "copy", "paste", "selectAll") for k in names[n]}
    if app.parent.name == "office":
        bound.add("Shift+Tab")      # ui/office.cpp, Typing: the engine gets it
    pretty = {"←": "Left", "→": "Right", "↑": "Up", "↓": "Down", "−": "-", "Del": "Delete"}
    for f in files:
        for i, l in enumerate(f.read_text().split("\n"), 1):
            for tip in re.findall(r'(?:[tT]ip|text): (.*)', l):
                for s in re.findall(r'"((?:[^"\\]|\\.)*)"', tip):
                    for k in re.findall(r"(?<![\w+])((?:(?:Ctrl|Alt|Shift)\+)+(?:F\d+|[A-Z][a-z]+|[^\s\w]|\w)|F\d{1,2}\b)", s):
                        mods, _, key = k.rpartition("+") if not k.endswith("++") else (k[:-2], "+", "+")
                        k = (mods + "+" if mods else "") + pretty.get(key, key)
                        if k not in bound and k.replace("\\\\", "\\") not in {b.replace("\\\\", "\\") for b in bound}:
                            errors.append(f"{f.relative_to(root)}:{i}: a tooltip names {k}, which {app.name} doesn't bind")

for e in errors:
    print(e, file=sys.stderr)
if errors:
    sys.exit(f"{len(errors)} shortcut problem{'s' if len(errors) > 1 else ''}: see common/qml/Keymap.qml")
print(f"shortcuts: {len(apps)} apps agree")
