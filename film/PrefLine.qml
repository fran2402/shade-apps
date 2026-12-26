import QtQuick
import Shade
import ShadeOffice

// One of the engine's settings, as the control for what it is.
Item {
    id: r
    required property var app
    property var f: ({ key: "", label: "", kind: ({ type: "" }) })
    readonly property var k: f.kind || ({ type: "" })
    signal put(var v)
    readonly property string title: String(f.label || "").replace(/ \(.*\)$/, "")
    width: parent ? parent.width : 0
    height: Math.max(Theme.px(32), it.height)
    Txt { visible: r.k.type !== "bool"; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.48; elide: Text.ElideRight; text: r.title; font.pixelSize: Theme.fsSmall }
    Loader {
        id: it
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: r.k.type === "bool" ? parent.width : parent.width * 0.5
        sourceComponent: ({ bool: onOff, choice: choice, float: number, int: number, duration: number, color: words, path: folder })[r.k.type] || words
    }
    Component { id: onOff; SwitchLine { name: r.title; on: r.f.value === true; onToggled: (v) => r.put(v) } }
    Component { id: choice; Drop { options: Array.from(r.k.choices || []).map(c => ({ text: c.label || String(c.value), value: c.value })); current: { const c = Array.from(r.k.choices || []).find(c => c.value === r.f.value); return c ? c.label || String(c.value) : String(r.f.value) } onPicked: (i, v) => r.put(v) } }
    Component {
        id: number
        Item {
            height: Theme.px(28)
            ValueBox { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; name: r.f.label; text: r.f.value + (r.k.type === "duration" ? (/video/.test(r.f.key) ? " frames" : " s") : r.k.unit ? " " + r.k.unit : ""); onTyped: (n) => { if (n.length) r.put(n[0]) } }
        }
    }
    Component { id: words; Field { id: w; text: r.f.value === null || r.f.value === undefined ? "" : typeof r.f.value === "object" ? JSON.stringify(r.f.value) : String(r.f.value); onAccepted: r.put(text) } }
    Component { id: folder; Button { text: r.f.value ? r.app.short(String(r.f.value)) : "current location"; icon: "folder-open"; onClicked: r.app.choose("folder", ["--title", r.f.label], (l) => r.put(l[0])) } }
}
