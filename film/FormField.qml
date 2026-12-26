import QtQuick
import Shade
import ShadeOffice

// One thing a command wants to know, as the control for it. `f` as the engine reads the command's
// own description: { id, name, kind, need, choices, default }.
Item {
    id: r
    required property var app
    property var f: ({ id: "", name: "", kind: "text", choices: [], need: false })
    property var value                      // undefined: not said
    signal put(var v)
    readonly property bool isPath: /^(path|paths|dir|folder|destination|from|to)$/.test(f.id) && f.kind === "text" || /path|folder/i.test(f.name) && f.kind === "text"
    readonly property var shown: value !== undefined ? value : f["default"]
    width: parent ? parent.width : 0
    height: item.height
    Loader {
        id: item
        width: parent.width
        sourceComponent: r.f.kind === "switch" ? onOff : r.f.kind === "choice" ? choice : r.f.kind === "color" ? color : line
    }
    Component { id: onOff; SwitchLine { name: r.f.name; on: String(r.shown) === "true"; onToggled: (v) => r.put(v) } }
    Component { id: color; ColorLine { app: r.app; name: r.f.name; current: r.value || ""; onPicked: (v) => r.put(v) } }
    Component {
        id: choice
        Item {
            height: Theme.px(30)
            Txt { anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(r.f.name); font.pixelSize: Theme.fsSmall }
            Drop { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.58; options: Array.from(r.f.choices).map(c => ({ text: Theme.cap(c), value: c })); current: { const c = Array.from(r.f.choices).find(x => x === r.shown); return c ? Theme.cap(c) : "" } placeholder: "not set"; onPicked: (i, v) => r.put(v) }
        }
    }
    Component {
        id: line
        Item {
            height: Theme.px(34)
            Txt { id: n; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.4; elide: Text.ElideRight; text: Theme.cap(r.f.name) + (r.f.need ? "" : ""); font.pixelSize: Theme.fsSmall }
            Field {
                id: t
                anchors.left: n.right; anchors.right: pick.visible ? pick.left : parent.right; anchors.rightMargin: pick.visible ? Theme.px(4) : 0
                anchors.verticalCenter: parent.verticalCenter
                text: r.value === undefined ? "" : typeof r.value === "object" ? JSON.stringify(r.value) : String(r.value)
                placeholder: r.f["default"] !== null && r.f["default"] !== undefined ? String(r.f["default"]) : r.f.need ? "required" : r.f.kind === "time" ? "at the playhead" : r.f.kind === "id" ? "current selection" : ""
                input.onTextEdited: {
                    const w = t.text.trim();
                    if (!w.length) r.put(undefined);
                    else if (r.f.kind === "number" || r.f.kind === "id") { const v = Number(w.replace(",", ".")); r.put(isNaN(v) ? w : v) }
                    else if (r.f.kind === "time") { const v = r.app.readTime(w, r.app.now); if (!isNaN(v)) r.put(Math.round(v)) }
                    else if (r.f.kind === "other") { try { r.put(JSON.parse(w)) } catch (e) { r.put(w) } }
                    else r.put(w);
                }
            }
            SmallButton { id: pick; visible: r.isPath; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; icon: "folder-open"; tip: "choose"; onClicked: r.app.choose("open", ["--title", r.f.name], (l) => r.put(r.f.id === "paths" ? l : l[0])) }
        }
    }
}
