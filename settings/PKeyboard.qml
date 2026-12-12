import QtQuick
import Shade
import ShadeSettings

// Keyboard layouts and xkb options, key repeat (Hyprland input:*), and every key binding
// Hyprland has, searchable.
Page {
    id: page
    icon: "keyboard"
    title: "Keyboard & shortcuts"
    sub: layouts.map(l => page.layoutName(l.code)).join(" · ")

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
        Hypr.set("input:kb_layout", layouts.map(l => l.code).join(","));
        Hypr.set("input:kb_variant", layouts.map(l => l.variant || "").join(","));
        Hypr.set("input:kb_options", options.join(","));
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
        if (!Sys.write(luaConf, lines.join("\n"))) { Ui.toast("couldn't write hyprland.lua", true); return; }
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

    Flow {
        width: parent.width
        spacing: page.gap
        Flow {
            width: parent.width
            spacing: page.gap
            Group {
                width: page.half
                icon: "globe"; text: "layouts"
                Repeater {
                    model: page.layouts
                    delegate: SRow {
                        required property var modelData
                        required property int index
                        readonly property bool on: page.active.length ? page.active.toLowerCase().indexOf(page.layoutName(modelData.code).toLowerCase().split(" (")[0]) === 0 : index === 0
                        tile: true; icon: "keyboard"; tint: index === 0 ? Theme.primary : Theme.secondary
                        text: page.layoutName(modelData.code)
                        sub: modelData.code + (modelData.variant ? " · " + modelData.variant : "") + (index === 0 ? " · default" : "")
                        Rectangle {
                            visible: on
                            width: at.implicitWidth + Theme.px(10); height: Theme.px(18); radius: Theme.px(2); color: Theme.primary
                            anchors.verticalCenter: parent.verticalCenter
                            Txt { id: at; anchors.centerIn: parent; text: "ACTIVE"; color: Theme.primaryInk; font.pixelSize: Theme.fsMicro; font.weight: Theme.wHeavy }
                        }
                        Button {
                            visible: index > 0; compact: true; icon: "arrow-up"; tip: "make default"
                            onClicked: { const l = page.layouts.slice(); const x = l.splice(index, 1)[0]; l.unshift(x); page.layouts = l; page.save() }
                        }
                        Button {
                            visible: page.layouts.length > 1; compact: true; icon: "x"; tip: "remove"
                            onClicked: { page.layouts = page.layouts.filter((x, i) => i !== index); page.save() }
                        }
                    }
                }
                Row {
                    spacing: Theme.s2
                    Drop {
                        width: Theme.px(260)
                        placeholder: "add a layout…"
                        options: Object.keys(page.names).map(k => ({ text: page.names[k], value: k }))
                        onPicked: (i, v) => { if (!page.layouts.some(l => l.code === v)) { page.layouts = page.layouts.concat([{ code: v, variant: "" }]); page.save() } }
                    }
                }
                SRow {
                    icon: "arrows-left-right"; text: "Switch layouts"
                    readonly property var choices: [["grp:alt_shift_toggle", ["alt", "shift"]], ["grp:win_space_toggle", ["super", "space"]], ["grp:ctrl_shift_toggle", ["ctrl", "shift"]], ["grp:caps_toggle", ["caps"]]]
                    readonly property int cur: choices.findIndex(c => c[0] === page.opt("grp:"))
                    KeyCaps { keys: parent.parent.cur >= 0 ? parent.parent.choices[parent.parent.cur][1] : [] }
                    Drop {
                        width: Theme.px(130)
                        options: parent.parent.choices.map(c => c[1].join(" + "))
                        current: parent.parent.cur >= 0 ? parent.parent.choices[parent.parent.cur][1].join(" + ") : "none"
                        onPicked: (i) => page.setOption("grp:", parent.parent.choices[i][0])
                    }
                }
            }
            Group {
                width: page.half
                icon: "text-aa"; text: "typing"
                Slide { icon: "timer"; text: "Repeat delay"; from: 150; to: 800; step: 25; value: page.delay
                    format: (v) => Math.round(v) + " ms"; onDone: (v) => { page.delay = v; Hypr.set("input:repeat_delay", Math.round(v)) } }
                Slide { icon: "lightning"; text: "Repeat rate"; from: 10; to: 60; value: page.rate
                    format: (v) => Math.round(v) + " /s"; onDone: (v) => { page.rate = v; Hypr.set("input:repeat_rate", Math.round(v)) } }
                SRow {
                    icon: "arrow-fat-up"; text: "Caps Lock acts as"
                    readonly property var choices: [["", "Caps Lock"], ["caps:escape", "Escape"], ["caps:ctrl_modifier", "Ctrl"], ["caps:swapescape", "Escape (swapped)"], ["caps:backspace", "Backspace"]]
                    Drop {
                        width: Theme.px(170)
                        options: parent.parent.choices.map(c => c[1])
                        current: (parent.parent.choices.find(c => c[0] === page.opt("caps:")) || ["", "Caps Lock"])[1]
                        onPicked: (i) => page.setOption("caps:", parent.parent.choices[i][0])
                    }
                }
                SRow {
                    icon: "text-aa"; text: "Compose key"; sub: "then a sequence: ' e → é"
                    readonly property var choices: [["", "none"], ["compose:ralt", "Right Alt"], ["compose:rctrl", "Right Ctrl"], ["compose:menu", "Menu"], ["compose:caps", "Caps Lock"]]
                    Drop {
                        width: Theme.px(170)
                        options: parent.parent.choices.map(c => c[1])
                        current: (parent.parent.choices.find(c => c[0] === page.opt("compose:")) || ["", "none"])[1]
                        onPicked: (i) => page.setOption("compose:", parent.parent.choices[i][0])
                    }
                }
            }
        }
        Group {
            width: parent.width
            icon: "command"; text: "shortcuts"; context: page.binds.length + " bindings in Hyprland"
            Row {
                width: parent.width
                spacing: Theme.s2
                Field { id: find; width: parent.width - edit.width - Theme.s2; icon: "magnifying-glass"; placeholder: "find a shortcut: what it does or its keys" }
                Button { id: edit; kind: "outline"; icon: "pencil-simple"; text: "edit file"; onClicked: Sys.detach(["shade-edit", page.luaConf]) }
            }
            Note { text: "Click a shortcut's keys, then press the new ones (Esc cancels)." }
            // by kind, in two columns that each stack their own groups
            Flow {
                width: parent.width
                spacing: page.gap
                Repeater {
                    model: page.narrow ? [page.grouped(find.text)] : page.columns(page.grouped(find.text))
                    delegate: Column {
                        required property var modelData
                        width: page.half
                        spacing: Theme.px(18)
                        Repeater {
                            model: modelData
                            delegate: Group {
                                required property var modelData
                                width: parent.width
                                icon: modelData.icon; text: modelData.name; context: modelData.list.length + ""
                                Repeater {
                                    model: modelData.list
                                    delegate: SRow {
                                        id: br
                                        required property var modelData
                                        readonly property bool rec: page.recording === modelData.line
                                        icon: modelData.icon
                                        text: modelData.what
                                        selected: rec
                                        Txt { visible: br.rec; text: "press the new keys…"; color: Theme.primary; font.weight: Theme.wStrong; anchors.verticalCenter: parent.verticalCenter }
                                        Item {
                                            visible: !br.rec
                                            width: kc.implicitWidth; height: kc.implicitHeight
                                            anchors.verticalCenter: parent.verticalCenter
                                            KeyCaps { id: kc; keys: modelData.keys; opacity: km.containsMouse && modelData.editable ? 0.75 : 1 }
                                            MouseArea {
                                                id: km
                                                anchors.fill: parent
                                                enabled: modelData.editable
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: page.record(modelData.line)
                                            }
                                            Tip { target: km; text: modelData.editable ? "click, then press the new keys" : "" }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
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
