import QtQuick
import Shade
import ShadeSettings

// Keyboard layouts and xkb options, key repeat (Hyprland input:*), and every key binding
// Hyprland has, searchable.
Page {
    id: page
    icon: "keyboard"
    title: "Shortcuts"
    resetHypr: ["input:repeat_delay", "input:repeat_rate", "input:kb_options", "input:numlock_by_default"]

    property var layouts: []        // [{ code, variant }]
    property var options: []        // xkb options: ["grp:alt_shift_toggle", "caps:escape", …]
    property int delay: 600
    property int rate: 25
    property string active: ""
    property var names: ({})        // xkb layout code → name (evdev.lst)

    function layoutName(code) { return names[code] || code }
    function loadNames() {
        const text = Sys.read("/usr/share/X11/xkb/rules/evdev.lst");
        const out = {};
        let inLayouts = false;
        for (const l of text.split("\n")) {
            if (l.startsWith("!")) { inLayouts = l.indexOf("layout") > 0; continue; }
            if (!inLayouts) continue;
            const m = l.match(/^\s+(\S+)\s+(.+)$/);
            if (m) out[m[1]] = m[2].trim();
        }
        names = out;
    }
    function save() {
        Ui.hset("input:kb_layout", layouts.map(l => l.code).join(","));
        Ui.hset("input:kb_variant", layouts.map(l => l.variant || "").join(","));
        Ui.hset("input:kb_options", options.join(","));
    }
    function setOption(prefix, value) {
        options = options.filter(o => !o.startsWith(prefix)).concat(value ? [value] : []);
        save();
    }
    function opt(prefix) { return options.find(o => o.startsWith(prefix)) || "" }

    // ── shortcuts: read from hyprland.lua (Hyprland's own list only names its Lua handlers)
    readonly property string luaConf: Sys.home + "/.config/hypr/hyprland.lua"
    property var binds: []          // [{ line, keyExpr, combo, keys, what, icon, editable }]
    property int recording: -1      // the line being remapped
    property string recorded: ""

    // the arguments of a call, split at its top-level commas: 'a .. " + E", f(x), { y = 1 }'
    function splitArgs(t) {
        const out = []; let depth = 0, q = "", cur = "";
        for (let i = 0; i < t.length; i++) {
            const c = t[i];
            if (q) { cur += c; if (c === "\\") { cur += t[++i] || ""; continue } if (c === q) q = ""; continue }
            if (c === '"' || c === "'") { q = c; cur += c; continue }
            if (c === "(" || c === "{" || c === "[") depth++;
            if (c === ")" || c === "}" || c === "]") { if (depth === 0) { out.push(cur.trim()); return out } depth-- }
            if (c === "," && depth === 0) { out.push(cur.trim()); cur = ""; continue }
            cur += c;
        }
        out.push(cur.trim());
        return out;
    }
    // a string expression of literals, locals and `..`
    function evalStr(e, locals) {
        let out = "";
        for (const part of e.split("..")) {
            const p = part.trim();
            const m = /^"(.*)"$/.exec(p) || /^'(.*)'$/.exec(p);
            if (m) out += m[1];
            else if (locals[p] !== undefined) out += locals[p];
            else if (/^os\.getenv\("HOME"\)$/.test(p)) out += Sys.home;
            else return null;
        }
        return out;
    }
    readonly property var shellCalls: ({
        "search toggle": "Search", "workspaces next": "Next workspace", "workspaces prev": "Previous workspace",
        "clipboard toggle": "Clipboard history", "shade toggle": "Shade panel", "pop toggle music": "Music",
        "pop toggle phone": "Phone", "confirm ask sleep": "Sleep", "confirm ask restart": "Restart", "confirm ask shutdown": "Shut down",
        "confirm ask logout": "Log out", "quake toggle": "Drop-down terminal", "claude toggle": "Claude",
        "idle enter": "Idle screen", "shot region": "Screenshot of an area", "shot window": "Screenshot of a window",
        "shot full": "Screenshot of the screen", "shot record": "Record the screen", "twofa toggle": "Two-factor codes",
        "picker emoji": "Emoji picker", "picker icons": "Icon picker", "colorpicker pick": "Color picker",
        "colorpicker manual": "Color picker (last color)", "lock lid": "Lock when the lid closes", "lock lock": "Lock",
        "pop click": "Close pop-ups on click", "gallery toggle": "Design gallery"
    })
    function cap(t) { return t.length ? t[0].toUpperCase() + t.slice(1) : t }
    function describe(action, locals) {
        let m;
        if ((m = /^hl\.dsp\.exec_cmd\((.*)\)$/.exec(action))) {
            const cmd = evalStr(m[1], locals) || m[1];
            for (const [k, v] of [["terminal", "Terminal"], ["fileManager", "Files"], ["browser", "Browser"], ["vscode", "Code editor"], ["notes", "Notes"], ["menu", "App launcher"]])
                if (m[1].trim().split(/\s*\.\.\s*/)[0] === k) return v + " (" + cmd.split(" ")[0] + ")";
            if ((m = /^qs -c shade ipc call (.+)$/.exec(cmd))) return shellCalls[m[1].trim()] || "Shell: " + m[1];
            if (/volume\.sh up/.test(cmd)) return "Volume up";
            if (/volume\.sh down/.test(cmd)) return "Volume down";
            if (/volume\.sh mute/.test(cmd)) return "Mute";
            if (/playerctl play-pause/.test(cmd)) return "Play or pause";
            if (/playerctl next/.test(cmd)) return "Next track";
            if (/playerctl previous/.test(cmd)) return "Previous track";
            if (/brightnessctl s \+/.test(cmd)) return "Brightness up";
            if (/brightnessctl s \d+%-/.test(cmd)) return "Brightness down";
            if (/btop/.test(cmd)) return "System monitor";
            if (/herald|chroncal/.test(cmd)) return "Mail and calendar";
            if (/cycle_monitors/.test(cmd)) return "Switch displays";
            if (/shade-settings/.test(cmd)) return "Settings";
            const prog = cmd.replace(/^(bash|sh) -c '?/, "").split(" ").filter(w => !w.startsWith("-"))[0] || cmd;
            return "Open " + prog.replace(/.*\//, "");
        }
        if (/^hl\.dsp\.window\.close\(/.test(action)) return "Close the window";
        if (/^hl\.dsp\.window\.float\(/.test(action)) return "Float or tile the window";
        if (/^hl\.dsp\.window\.fullscreen\(/.test(action)) return /maximized/.test(action) ? "Maximize" : "Fullscreen";
        if (/^hl\.dsp\.window\.pseudo\(/.test(action)) return "Pseudo-tile";
        if (/^hl\.dsp\.window\.drag\(/.test(action)) return "Move the window (drag)";
        if (/^hl\.dsp\.window\.resize\(\)/.test(action)) return "Resize the window (drag)";
        if ((m = /^hl\.dsp\.window\.resize\(\{\s*x\s*=\s*(-?\d+),\s*y\s*=\s*(-?\d+)/.exec(action)))
            return +m[1] > 0 ? "Wider" : +m[1] < 0 ? "Narrower" : +m[2] > 0 ? "Taller" : "Shorter";
        if ((m = /direction\s*=\s*"(\w)"/.exec(action))) return "Focus " + ({ l: "left", r: "right", u: "up", d: "down" })[m[1]];
        if ((m = /workspace\s*=\s*"e([+-])1"/.exec(action))) return m[1] === "+" ? "Next workspace" : "Previous workspace";
        if ((m = /^hl\.dsp\.layout\("(.*)"\)$/.exec(action))) return ({ "move +col": "Next column", "move -col": "Previous column", "swapcol r": "Swap column right",
                    "swapcol l": "Swap column left", "fit active": "Fit the column", "expel": "Take out of the column", "consume": "Join the column", "togglesplit": "Turn the split" })[m[1]] || "Layout: " + m[1];
        if (/^hl\.dsp\.submap/.test(action)) return "Key mode";
        return action.replace(/^hl\.dsp\./, "").replace(/\(.*$/, "");
    }
    function iconFor(what) {
        const w = what.toLowerCase();
        return /volume|mute/.test(w) ? "speaker-high" : /bright/.test(w) ? "sun" : /track|play/.test(w) ? "music-notes"
             : /screenshot|record/.test(w) ? "camera" : /workspace/.test(w) ? "squares-four" : /focus/.test(w) ? "arrows-out-cardinal"
             : /close/.test(w) ? "x" : /fullscreen|maxim/.test(w) ? "corners-out" : /float|tile/.test(w) ? "browsers"
             : /wider|narrower|taller|shorter|resize/.test(w) ? "arrows-out-simple" : /column/.test(w) ? "columns"
             : /search/.test(w) ? "magnifying-glass" : /terminal/.test(w) ? "terminal-window" : /lock|log out|sleep|restart|shut/.test(w) ? "power"
             : /picker|color/.test(w) ? "palette" : /settings/.test(w) ? "gear-six" : "command";
    }
    function keysOf(combo) {
        return combo.split("+").map(k => k.trim()).filter(k => k.length).map(k => {
            const u = k.toUpperCase();
            return u === "SUPER" ? "super" : u === "CTRL" || u === "CONTROL" ? "ctrl" : u === "ALT" ? "alt" : u === "SHIFT" ? "shift"
                 : k.length === 1 ? k.toUpperCase() : k.replace(/^XF86/, "").replace(/^mouse:272$/, "left click").replace(/^mouse:273$/, "right click")
                   .replace(/^mouse_down$/, "scroll down").replace(/^mouse_up$/, "scroll up");
        });
    }
    // what kind of shortcut: [name, icon], in the order they're shown
    readonly property var kinds: [["apps", "app-window"], ["shell", "squares-four"], ["windows", "browsers"], ["focus and layout", "arrows-out-cardinal"],
        ["workspaces", "stack"], ["screenshots", "camera"], ["media and hardware", "speaker-high"], ["session", "power"]]
    function kindOf(w) {
        if (/^(Terminal|Files|Browser|Code editor|Notes|App launcher|Open |Mail and calendar|System monitor|Settings|Drop-down terminal|Claude)/.test(w)) return "apps";
        if (/workspace/i.test(w)) return "workspaces";
        if (/^Screenshot|^Record/.test(w)) return "screenshots";
        if (/Volume|Mute|track|Play|Brightness|Switch displays/.test(w)) return "media and hardware";
        if (/^(Lock|Sleep|Restart|Shut down|Log out|Idle screen)/.test(w)) return "session";
        if (/^Focus|column|Swap|Fit the|Turn the split|^Layout/.test(w)) return "focus and layout";
        if (/window|Fullscreen|Maximize|Pseudo|Wider|Narrower|Taller|Shorter/.test(w)) return "windows";
        return "shell";
    }
    function grouped(q) {
        q = (q || "").trim().toLowerCase();
        const hit = binds.filter(b => !q.length || (b.what + " " + b.keys.join(" ")).toLowerCase().indexOf(q) >= 0);
        return kinds.map(k => ({ name: k[0], icon: k[1], list: hit.filter(b => kindOf(b.what) === k[0]) })).filter(g => g.list.length);
    }
    // two columns of about the same height: each group goes to the shorter one, in order
    function columns(groups) {
        const cols = [[], []], h = [0, 0];
        for (const g of groups) { const c = h[0] <= h[1] ? 0 : 1; cols[c].push(g); h[c] += g.list.length + 1.5; }
        return cols;
    }
    function norm(combo) { return keysOf(combo).map(k => k.toLowerCase()).sort().join("+") }
    function loadBinds() {
        const text = Sys.read(luaConf) || "";
        const lines = text.split("\n");
        const locals = {};
        for (const l of lines) { const m = /^local\s+(\w+)\s*=\s*"([^"]*)"/.exec(l); if (m) locals[m[1]] = m[2]; }
        const out = [];
        let loop = false;
        for (let i = 0; i < lines.length; i++) {
            const l = lines[i];
            if (/^for\s/.test(l)) loop = true;
            if (/^end\b/.test(l)) loop = false;
            const m = /^(\s*)hl\.bind\((.*)$/.exec(l);
            if (!m) continue;
            const args = splitArgs(m[2]);
            if (args.length < 2) continue;
            if (loop || m[1].length) {
                // the numbered workspace keys, bound in a loop: one entry each
                const what = /window\.move/.test(args[1]) ? "Move the window to workspace 1–10" : /focus/.test(args[1]) ? "Go to workspace 1–10" : describe(args[1], locals);
                const combo = (evalStr(args[0].replace(/\.\.\s*key\s*$/, '.. "1…0"'), locals) || args[0]);
                if (!out.some(b => b.what === what)) out.push({ line: i, keyExpr: args[0], combo: combo, keys: keysOf(combo), what: what, icon: "squares-four", editable: false });
                continue;
            }
            const combo = evalStr(args[0], locals);
            if (combo === null) continue;
            const what = describe(args[1], locals);
            out.push({ line: i, keyExpr: args[0], combo: combo, keys: keysOf(combo), what: what, icon: iconFor(what),
                       editable: !/mouse|switch:/.test(combo) });
        }
        binds = out;
    }

    // ── remapping: Hyprland passes every key to the window while its "shade-record" key mode is on
    function record(line) {
        recording = line; recorded = "";
        Sys.run(["hyprctl", "eval", 'hl.define_submap("shade-record", function() hl.bind("Escape", function() hl.dispatch(hl.dsp.submap("reset")) end) end); hl.dispatch(hl.dsp.submap("shade-record"))']);
        catcher.forceActiveFocus();
        recordTimeout.restart();
    }
    function stopRecording() {
        if (recording < 0) return;
        recording = -1;
        recordTimeout.stop();
        Sys.run(["hyprctl", "eval", 'hl.dispatch(hl.dsp.submap("reset"))']);
    }
    Timer { id: recordTimeout; interval: 10000; onTriggered: page.stopRecording() }
    Component.onDestruction: stopRecording()
    readonly property var keyNames: ({
        [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "KP_Enter", [Qt.Key_Tab]: "Tab", [Qt.Key_Backtab]: "Tab", [Qt.Key_Space]: "space",
        [Qt.Key_Backspace]: "BackSpace", [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert", [Qt.Key_Home]: "Home", [Qt.Key_End]: "End",
        [Qt.Key_PageUp]: "Prior", [Qt.Key_PageDown]: "Next", [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up",
        [Qt.Key_Down]: "down", [Qt.Key_Comma]: "comma", [Qt.Key_Period]: "period", [Qt.Key_Slash]: "slash", [Qt.Key_Semicolon]: "semicolon",
        [Qt.Key_Apostrophe]: "apostrophe", [Qt.Key_BracketLeft]: "bracketleft", [Qt.Key_BracketRight]: "bracketright", [Qt.Key_Minus]: "minus",
        [Qt.Key_Equal]: "equal", [Qt.Key_Backslash]: "backslash", [Qt.Key_QuoteLeft]: "grave", [Qt.Key_Print]: "Print",
        // shifted symbols: the key under them
        [Qt.Key_Exclam]: "1", [Qt.Key_At]: "2", [Qt.Key_NumberSign]: "3", [Qt.Key_Dollar]: "4", [Qt.Key_Percent]: "5",
        [Qt.Key_AsciiCircum]: "6", [Qt.Key_Ampersand]: "7", [Qt.Key_Asterisk]: "8", [Qt.Key_ParenLeft]: "9", [Qt.Key_ParenRight]: "0",
        [Qt.Key_Underscore]: "minus", [Qt.Key_Plus]: "equal", [Qt.Key_Colon]: "semicolon", [Qt.Key_Less]: "comma", [Qt.Key_Greater]: "period",
        [Qt.Key_Question]: "slash", [Qt.Key_QuoteDbl]: "apostrophe", [Qt.Key_BraceLeft]: "bracketleft", [Qt.Key_BraceRight]: "bracketright",
        [Qt.Key_Bar]: "backslash", [Qt.Key_AsciiTilde]: "grave"
    })
    function keyName(k) {
        if (k >= Qt.Key_A && k <= Qt.Key_Z) return String.fromCharCode(k);
        if (k >= Qt.Key_0 && k <= Qt.Key_9) return String.fromCharCode(k);
        if (k >= Qt.Key_F1 && k <= Qt.Key_F24) return "F" + (k - Qt.Key_F1 + 1);
        return keyNames[k] || "";
    }
    function captured(e) {
        const key = keyName(e.key);
        if (!key.length) return;          // a modifier on its own: wait for the key
        const mods = [];
        if (e.modifiers & Qt.MetaModifier) mods.push("SUPER");
        if (e.modifiers & Qt.ControlModifier) mods.push("CTRL");
        if (e.modifiers & Qt.AltModifier) mods.push("ALT");
        if (e.modifiers & Qt.ShiftModifier) mods.push("SHIFT");
        const combo = mods.concat([key]).join(" + ");
        const line = recording;
        stopRecording();
        remap(line, combo);
    }
    function remap(line, combo) {
        const b = binds.find(x => x.line === line);
        if (!b) return;
        const clash = binds.find(x => x.line !== line && x.editable && norm(x.combo) === norm(combo));
        if (clash) { Ui.toast(keysOf(combo).join(" + ") + " already does “" + clash.what + "”", true); return; }
        const lines = (Sys.read(luaConf) || "").split("\n");
        const l = lines[line];
        const at = l.indexOf(b.keyExpr);
        if (at < 0) { Ui.toast("hyprland.lua changed: open the page again", true); return; }
        const expr = combo.startsWith("SUPER + ") ? 'mainMod .. " + ' + combo.slice(8) + '"' : '"' + combo + '"';
        lines[line] = l.slice(0, at) + expr + l.slice(at + b.keyExpr.length);
        // a copy of the file as it was, once
        const backup = luaConf + ".before-shade";
        if (!Sys.exists(backup)) Sys.write(backup, Sys.read(luaConf));
        if (!Sys.write(luaConf, lines.join("\n"))) { Ui.toast("Could not write hyprland.lua", true); return; }
        Ui.toast(b.what + ": " + keysOf(combo).join(" + "));
        loadBinds();
        // Hyprland re-reads hyprland.lua by itself; settings kept only live (not yet in it) come back
        if (!Hypr.sourced) reapplyLater.restart();
    }
    Timer { id: reapplyLater; interval: 1500; onTriggered: Sys.run(["hyprctl", "eval", 'dofile(os.getenv("HOME") .. "/.config/hypr/shade-settings.lua")']) }

    Component.onCompleted: {
        loadNames();
        Hypr.get("input:kb_layout", v => {
            const codes = String(v || "us").split(",").map(s => s.trim()).filter(s => s.length);
            Hypr.get("input:kb_variant", vv => {
                const vars = String(vv || "").split(",");
                page.layouts = codes.map((c, i) => ({ code: c, variant: (vars[i] || "").trim() }));
            });
        });
        Hypr.get("input:kb_options", v => { page.options = String(v || "").split(",").map(s => s.trim()).filter(s => s.length && s !== "[[EMPTY]]") });
        Hypr.get("input:repeat_delay", v => { if (v !== undefined) page.delay = v });
        Hypr.get("input:repeat_rate", v => { if (v !== undefined) page.rate = v });
        Hypr.json("devices", d => {
            const kb = d && d.keyboards ? (d.keyboards.find(k => k.main) || d.keyboards[0]) : null;
            if (kb) page.active = kb.active_keymap || "";
        });
        loadBinds();
    }

    // the second layout's letters, drawn on the keys of the first
    readonly property var second: ({ hr: { y: "z", z: "y", "[": "š", "]": "đ", ";": "č", "'": "ć", "\\": "ž" }, de: { y: "z", z: "y", "[": "ü", ";": "ö", "'": "ä", "-": "ß" },
        it: { "[": "è", ";": "ò", "'": "à", "\\": "ù" }, si: { y: "z", z: "y", "[": "š", "]": "đ", ";": "č", "'": "ć", "\\": "ž" }, sk: { "2": "ľ", "3": "š", "4": "č", "5": "ť", "6": "ž", "7": "ý", "8": "á", "9": "í", "0": "é" },
        cz: { "2": "ě", "3": "š", "4": "č", "5": "ř", "6": "ž", "7": "ý", "8": "á", "9": "í", "0": "é" }, es: { ";": "ñ" } })
    readonly property var otherLayout: page.layouts.find(l => !!page.second[l.code]) || null
    readonly property var other: otherLayout ? page.second[otherLayout.code] : ({})
    readonly property string capsAs: ({ "": "caps", "caps:escape": "esc", "caps:ctrl_modifier": "ctrl", "caps:swapescape": "esc", "caps:backspace": "bksp" })[page.opt("caps:")] || "caps"
    // ── the keyboard with every shortcut written on its key, one modifier set at a time
    property string mods: "super"
    readonly property var modSets: ["super", "super + shift", "super + ctrl", "super + alt"]
    function kindColor(k) { return k === "apps" ? Theme.primary : (k === "windows" || k === "focus and layout") ? Theme.tertiary : k === "workspaces" ? Theme.secondary : Theme.yellow }
    // modifier set → key → bind
    readonly property var keyMap: {
        const out = {};
        for (const b of page.binds) {
            const ks = b.keys.map(k => k.toLowerCase());
            const key = ks[ks.length - 1];
            const set = ks.slice(0, -1).sort((a, c) => ["super", "shift", "ctrl", "alt"].indexOf(a) - ["super", "shift", "ctrl", "alt"].indexOf(c)).join(" + ");
            const norm = ({ "return": "enter", "escape": "esc", "backspace": "bksp", "grave": "`", "period": ".", "comma": ",", "minus": "-", "equal": "=", "slash": "/", "semicolon": ";", "apostrophe": "'", "bracketleft": "[", "bracketright": "]", "backslash": "\\" })[key] || key;
            (out[set] = out[set] || {});
            if (/1…0$/.test(norm) || norm === "1…0") { for (const d of "1234567890") out[set][d] = { b: b, short: (/move/i.test(b.what) ? "to ws " : "ws ") + (d === "0" ? 10 : d) }; continue; }
            out[set][norm] = { b: b, short: b.what.replace(/^(Open |Go to |Toggle |Show |Take a )/, "").toLowerCase() };
        }
        return out;
    }
    readonly property var held: page.mods.split(" + ")
    readonly property var rows: [
        "`1234567890-=".split("").map(t => [t, 1]).concat([["bksp", 1.8, "⌫"]]),
        [["tab", 1.5]].concat("qwertyuiop[]".split("").map(t => [t, 1])).concat([["\\", 1.3]]),
        [["caps", 1.8]].concat("asdfghjkl;'".split("").map(t => [t, 1])).concat([["enter", 2]]),
        [["shift", 2.3, "", true]].concat("zxcvbnm,./".split("").map(t => [t, 1])).concat([["shift", 2.7, "", true]]),
        [["ctrl", 1.4, "", true], ["super", 1.4, "", true], ["alt", 1.4, "", true], ["space", 6], ["alt", 1.4, "", true], ["ctrl", 1.4, "", true]]]

    Hero {
        width: parent.width; height: Theme.px(420)
        title: "Shortcuts"; sub: "pick the keys you hold · click a key to give it a shortcut"
        note: Object.keys(page.keyMap[page.mods] || {}).length + " keys with " + page.mods
        Column {
            anchors.fill: parent
            spacing: Theme.s2
            Item {
                width: parent.width; height: Theme.px(28)
                Row {
                    spacing: Theme.px(6)
                    Txt { text: "hold"; font.pixelSize: Theme.fs(10); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                    Repeater {
                        model: page.modSets
                        Rectangle {
                            required property string modelData
                            readonly property bool on: page.mods === modelData
                            width: mr.implicitWidth + Theme.px(24); height: Theme.px(28); radius: Theme.rControl
                            color: on ? Theme.selBg : "transparent"; border.width: 1; border.color: on ? Theme.primary : Theme.line
                            Row { id: mr; anchors.centerIn: parent; spacing: Theme.s2
                                Txt { text: modelData.split(" + ").map(m => Theme.cap(m)).join(" + "); color: parent.parent.on ? Theme.textPrimary : Theme.textMuted; font.weight: Theme.wStrong }
                                Txt { text: Object.keys(page.keyMap[modelData] || {}).length; font.pixelSize: Theme.fs(9); color: parent.parent.on ? Theme.primary : Theme.tick; anchors.verticalCenter: parent.verticalCenter } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.mods = modelData }
                        }
                    }
                }
                Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(14)
                    Repeater {
                        model: [["apps", Theme.primary], ["windows", Theme.tertiary], ["workspaces", Theme.secondary], ["shell and system", Theme.yellow], ["free", Theme.soft(Theme.textPrimary, 0.12)]]
                        Row { required property var modelData; spacing: Theme.px(5)
                            Rectangle { width: Theme.px(10); height: width; radius: Theme.px(2); color: modelData[1]; anchors.verticalCenter: parent.verticalCenter }
                            Txt { text: modelData[0]; font.pixelSize: Theme.fs(10); color: Theme.textMuted } }
                    }
                }
            }
            Column {
                width: parent.width; height: parent.height - Theme.px(36)
                spacing: Theme.px(5)
                Repeater {
                    model: page.rows
                    Row {
                        id: kr
                        required property var modelData
                        readonly property real units: modelData.reduce((a, k) => a + k[1], 0)
                        readonly property real unit: (parent.width - Theme.px(5) * (modelData.length - 1)) / units
                        width: parent.width; height: (parent.height - Theme.px(5) * 4) / 5
                        spacing: Theme.px(5)
                        Repeater {
                            model: kr.modelData
                            Rectangle {
                                id: key
                                required property var modelData
                                readonly property bool isMod: !!modelData[3]
                                readonly property bool heldNow: isMod && page.held.indexOf(modelData[0]) >= 0
                                readonly property var hit: !isMod ? (page.keyMap[page.mods] || {})[modelData[0]] : null
                                readonly property color col: hit ? page.kindColor(page.kindOf(hit.b.what)) : "transparent"
                                width: kr.unit * modelData[1]; height: kr.height; radius: Theme.rControl
                                color: heldNow ? Theme.soft(Theme.textPrimary, 0.85) : hit ? col : km.containsMouse ? Theme.soft(Theme.textPrimary, 0.1) : Theme.soft(Theme.textPrimary, 0.05)
                                border.width: heldNow ? 1 : 0; border.color: Theme.textPrimary
                                Txt { x: Theme.px(6); y: Theme.px(4); text: key.modelData[2] || key.modelData[0]; font.pixelSize: Theme.fs(10)
                                    color: key.heldNow || key.hit ? Theme.primaryInk : Theme.textFaint; opacity: key.hit ? 0.75 : 1 }
                                Txt { anchors.right: parent.right; anchors.rightMargin: Theme.px(6); y: Theme.px(4); visible: !!page.other[key.modelData[0]]; text: page.other[key.modelData[0]] || ""
                                    font.pixelSize: Theme.fs(10); color: key.hit ? Theme.primaryInk : Theme.textFaint; opacity: 0.6 }
                                Txt { x: Theme.px(6); anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(4); width: parent.width - Theme.px(12); visible: !!key.hit
                                    text: key.hit ? key.hit.short : ""; wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
                                    font.pixelSize: Theme.fs(10); font.weight: Theme.wStrong; color: Theme.primaryInk; lineHeight: 0.95 }
                                MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; cursorShape: key.isMod ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: { if (key.isMod) return; if (key.hit && key.hit.b.editable) { page.record(key.hit.b.line); catcher.forceActiveFocus() } else if (!key.hit) Ui.toast(page.mods + " + " + key.modelData[0] + " is free: add it in hyprland.lua (edit file)") } }
                                Tip { target: km; text: key.hit ? key.hit.b.what + " · " + key.hit.b.keys.join(" + ") : "" }
                            }
                        }
                    }
                }
            }
        }
    }
    Masonry {
        Sec {
            icon: "globe"; title: "Layout"
            Rows {
                model: page.layouts.map((l, i) => ({ icon: "globe", n: page.layoutName(l.code), sub: i === 0 ? "first · default" : "switch with " + (({ "grp:alt_shift_toggle": "alt+shift", "grp:win_space_toggle": "super+space", "grp:caps_toggle": "caps lock", "grp:ctrl_shift_toggle": "ctrl+shift" })[page.opt("grp:")] || "–"),
                                                     tag: l.code, btn: i === 0 ? "" : "remove" }))
                onPressed: (i) => { page.layouts = page.layouts.filter((x, j) => j !== i); page.save() }
            }
            Item { width: parent.width; height: addl.height
            Drop {
                id: addl
                width: Theme.px(220)
                placeholder: "+ Add a layout"
                options: Object.keys(page.names).map(k => ({ text: page.names[k], value: k }))
                onPicked: (i, v) => { if (!page.layouts.some(l => l.code === v)) { page.layouts = page.layouts.concat([{ code: v, variant: "" }]); page.save() } }
            } }
            Choice { icon: "arrows-left-right"; title: "Switch layouts with"; current: page.opt("grp:")
                options: [{ n: "Alt+Shift", v: "grp:alt_shift_toggle" }, { n: "Super+Space", v: "grp:win_space_toggle" }, { n: "caps lock", v: "grp:caps_toggle" }]
                onPicked: (v) => page.setOption("grp:", v) }
        }
        Sec {
            icon: "command"; title: "Shortcuts"; note: page.binds.length + " · from hyprland.lua"
            Item { width: parent.width; height: find.height; Field { id: find; width: parent.width; icon: "magnifying-glass"; placeholder: "Search shortcuts" } }
            Column {
                width: parent.width; spacing: Theme.px(6)
                Repeater {
                    model: page.binds.filter(b => { const q = find.text.trim().toLowerCase(); return !q.length || (b.what + " " + b.keys.join(" ")).toLowerCase().indexOf(q) >= 0 }).slice(0, find.text.length ? 60 : 12)
                    Rectangle {
                        id: sr
                        required property var modelData
                        readonly property bool rec: page.recording === modelData.line
                        width: parent.width; height: Theme.px(46); radius: Theme.rControl
                        color: rec ? Theme.selBg : Theme.inner; border.width: 1; border.color: rec ? Theme.primary : "transparent"
                        Rectangle { x: Theme.px(10); anchors.verticalCenter: parent.verticalCenter; width: Theme.px(30); height: width; radius: Theme.rControl; color: Theme.soft(Theme.textPrimary, 0.06)
                            Icon { anchors.centerIn: parent; name: sr.modelData.icon; size: Theme.px(15); color: Theme.textMuted } }
                        Txt { x: Theme.px(50); anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - kc.width - ch.width - Theme.px(30); elide: Text.ElideRight
                            text: sr.rec ? "press the new keys… (Esc cancels)" : sr.modelData.what; color: sr.rec ? Theme.primary : Theme.textPrimary; font.weight: Theme.wStrong }
                        KeyCaps { id: kc; keys: sr.modelData.keys; anchors.right: ch.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
                        Rectangle { id: ch; visible: sr.modelData.editable; width: visible ? cl.implicitWidth + Theme.px(20) : 0; height: Theme.px(28); radius: Theme.px(3); color: cm.containsMouse ? Theme.inner : "transparent"
                            border.width: 1; border.color: Theme.line; anchors.right: parent.right; anchors.rightMargin: Theme.px(10); anchors.verticalCenter: parent.verticalCenter
                            Txt { id: cl; anchors.centerIn: parent; text: "Change"; font.weight: Theme.wStrong; color: Theme.textPrimary }
                            MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { page.record(sr.modelData.line); catcher.forceActiveFocus() } } }
                    }
                }
            }
            Btns { model: [{ n: "edit file", icon: "pencil-simple", act: () => Sys.detach(["shade-edit", page.luaConf]) }] }
        }
        Sec {
            icon: "text-aa"; title: "Typing"
            RepeatTimeline { text: "Holding a key"; sub: "where repeating starts, and how fast"; delay: page.delay; rate: page.rate
                onDelayDone: (v) => { page.delay = v; Ui.hset("input:repeat_delay", Math.round(v)) }
                onRateDone: (v) => { page.rate = v; Ui.hset("input:repeat_rate", Math.round(v)) } }
            Item { width: parent.width; height: tryf.height; Field { id: tryf; width: parent.width; icon: "keyboard"; placeholder: "Test area" } }
            Choice { icon: "arrow-fat-up"; title: "Caps Lock acts as"; stacked: true; current: page.opt("caps:")
                options: [{ n: "caps lock", v: "" }, { n: "ctrl", v: "caps:ctrl_modifier" }, { n: "esc", v: "caps:escape" }, { n: "super", v: "caps:super" }, { n: "off", v: "caps:none" }]
                onPicked: (v) => page.setOption("caps:", v) }
            Choice { icon: "text-aa"; title: "Compose key"; stacked: true; current: page.opt("compose:")
                options: [{ n: "off", v: "" }, { n: "right alt", v: "compose:ralt" }, { n: "menu", v: "compose:menu" }]
                onPicked: (v) => page.setOption("compose:", v) }
            Tog { icon: "keyboard"; title: "Num Lock on at login"; checked: Cfg.get("keyboard.numlock", false); onToggled: (v) => { Cfg.set("keyboard.numlock", v); Ui.hset("input:numlock_by_default", v) } }
        }
    }
    // takes the keys while a shortcut is being recorded
    Item {
        id: catcher
        width: 0; height: 0
        Keys.onPressed: (e) => { if (page.recording >= 0) { e.accepted = true; page.captured(e) } }
        onActiveFocusChanged: if (!activeFocus) page.stopRecording()
    }
    HyprNote {}
}
