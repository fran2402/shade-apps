import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeDevelop

// Presets, each as this photo would look with it. Rest on one to see it large, click to use it; the
// strength under them is that of the one just used, or of the next.
Fold {
    id: p
    required property var app
    property real amount: 100
    property string tab: Store.value("develop/presets", "color")
    property bool finding: false
    property string query: ""
    property bool naming: false
    property string deleting: ""
    function show() { if (!open) { open = true; Store.setValue("develop/open/" + key, true) } }
    key: "side-presets"; icon: "=graphicstyle"; text: "presets"; startOpen: true

    readonly property var all: develop.lists.presets || []
    readonly property var of: ({ "Color": "color", "Film": "film", "Vintage": "film", "Style": "film", "B&W": "mono" })
    function tabOf(s) { return !s.builtin ? "yours" : of[s.group] || "scenes" }
    readonly property var tabs: ["color", "film", "mono", "scenes"].concat(all.some(s => !s.builtin) ? ["yours"] : [])
    readonly property string tabNow: tabs.indexOf(tab) >= 0 ? tab : "color"
    readonly property var groups: {
        const q = query.trim().toLowerCase(), names = [], by = {};
        for (const s of all) {
            if (q.length ? (s.name + " " + s.group).toLowerCase().indexOf(q) < 0 : tabOf(s) !== tabNow) continue;
            if (!by[s.group]) { by[s.group] = []; names.push(s.group) }
            by[s.group].push(s);
        }
        return names.map(n => ({ name: n, presets: by[n] }));
    }
    // the one used last, while its step stands: that is the one the strength goes on changing
    readonly property string used: {
        for (let i = develop.step; i > 0; i--) {
            const h = develop.history[i] || "";
            if (h.indexOf("Preset: ") === 0) return h.slice(8);
            if (h.indexOf("Reset") === 0) break;
        }
        return "";
    }
    readonly property bool fresh: used.length > 0 && develop.history[develop.step] === "Preset: " + used
    function glance(id) { app.trying = id.length ? { preset: id, amount: amount } : null }
    Component.onDestruction: app.trying = null

    head: Row {
        spacing: Theme.px(2)
        IconButton { compact: true; icon: "magnifying-glass"; checked: p.finding; tip: "Search presets"; onClicked: { p.finding = !p.finding; p.query = "" } }
        IconButton { compact: true; icon: "folder-open"; tip: "import presets (.xmp, .lcpreset)"; onClicked: p.app.importPresets() }
        IconButton { compact: true; icon: "plus"; checked: p.naming; enabled: p.develop.edited; tip: "save as preset"; onClicked: p.naming = !p.naming }
    }
    body: Column {
        id: b
        spacing: Theme.s2
        Loader {
            active: p.naming; visible: active; width: p.width
            sourceComponent: Field {
                icon: "floppy-disk"
                placeholder: "Preset name"
                Component.onCompleted: input.forceActiveFocus()
                onAccepted: if (text.trim().length) { p.develop.run("preset.create", { name: text.trim() }); p.naming = false; p.tab = "yours" }
                onEscaped: p.naming = false
            }
        }
        Loader {
            active: p.finding; visible: active; width: p.width
            sourceComponent: Field {
                icon: "magnifying-glass"
                placeholder: "Search presets"
                Component.onCompleted: input.forceActiveFocus()
                onTextChanged: p.query = text
                onEscaped: { p.query = ""; p.finding = false }
            }
        }
        Seg {
            id: seg
            visible: !p.query.length
            width: p.width
            height: Theme.controlSm
            fill: true
            model: p.tabs.map(t => ({ text: ({ mono: "B&W", yours: "custom" })[t] || t }))
            onActivated: (i) => { p.tab = p.tabs[i]; Store.setValue("develop/presets", p.tab) }
            Binding { target: seg; property: "currentIndex"; value: p.tabs.indexOf(p.tabNow) }
        }
        // a height of its own once there are many, so what follows stays where it is
        Flickable {
            id: port
            width: p.width
            height: Math.min(list.height, Theme.px(400))
            contentHeight: list.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: false
            onContentYChanged: soon.restart()
            C.ScrollBar.vertical: Scroll {}
            SmoothScroll { flickable: port; enabled: port.contentHeight > port.height }
            Connections { target: p; function onTabNowChanged() { port.contentY = 0 } }
            Column {
                id: list
                width: p.width
                Repeater {
                    id: sets
                    model: p.groups
                    delegate: Column {
                        id: grp
                        required property var modelData
                        readonly property alias cells: cells
                        width: p.width
                        Txt {
                            visible: p.groups.length > 1
                            topPadding: Theme.px(4); bottomPadding: Theme.px(6)
                            text: grp.modelData.name
                            color: Theme.textFaint; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
                        }
                        Grid {
                            columns: 2
                            columnSpacing: Theme.s2
                            rowSpacing: Theme.px(6)
                            bottomPadding: Theme.px(6)
                            Repeater { id: cells; model: grp.modelData.presets; delegate: Cell {} }
                        }
                    }
                }
            }
        }
        Txt { visible: !p.groups.length; text: "No presets found"; color: Theme.textMuted }
        Knob {
            width: p.width
            name: "amount"; from: 0; to: 200; rest: 100; unit: " %"
            value: p.amount
            property var again: null            // the preset being used anew
            onBegan: {
                again = p.fresh ? p.all.find(s => s.name === p.used) || null : null;
                if (again) p.develop.undo();
            }
            onChanged: (v) => { p.amount = v; if (again) p.glance(again.id) }
            onEnded: {
                p.app.trying = null;
                if (again) p.develop.run("preset.apply", { id: again.id, amount: p.amount });
                again = null;
            }
        }

        // the small pictures: asked for when the photo has settled, and only those in sight
        function look() {
            if (p.develop.loading || p.develop.before) return;
            const ids = [];
            for (let i = 0; i < sets.count; i++) {
                const c = sets.itemAt(i);
                for (let j = 0; c && j < c.cells.count; j++) {
                    const cell = c.cells.itemAt(j), y = cell ? cell.mapToItem(port, 0, 0).y : 0;
                    if (cell && y < port.height + Theme.px(200) && y + cell.height > -Theme.px(200)) ids.push(cell.modelData.id);
                }
            }
            p.develop.glimpses(ids, p.amount, Theme.px(84));
        }
        Timer { id: soon; interval: 350; running: true; onTriggered: b.look() }
        Connections { target: p.develop; function onPictureChanged() { soon.restart() } function onStateChanged() { soon.restart() } }
        Connections { target: p; function onGroupsChanged() { soon.restart() } function onAmountChanged() { soon.restart() } }
    }

    component Cell: Column {
        id: cell
        required property var modelData
        readonly property bool on: p.used === modelData.name
        property int stamp: p.develop.glimpseOf(modelData.id)
        Connections { target: p.develop; function onGlimpsed(id, stamp) { if (id === cell.modelData.id) cell.stamp = stamp } }
        width: Math.floor((p.width - Theme.s2 - Theme.px(8)) / 2)
        spacing: Theme.px(3)
        function use() { p.app.trying = null; p.develop.run("preset.apply", { id: modelData.id, amount: p.amount }) }
        Rectangle {
            width: parent.width
            height: Math.round(width * 0.64)
            radius: Theme.rControl
            color: Theme.inner
            Image {
                anchors.fill: parent
                anchors.margins: Theme.px(2)
                source: cell.stamp ? "image://developpreset/" + encodeURIComponent(cell.modelData.id) + "?" + cell.stamp : ""
                cache: false
                retainWhileLoading: true
                smooth: true; mipmap: true
                fillMode: Image.PreserveAspectCrop
                opacity: p.develop.loading ? 0.35 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
            }
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: cell.on || cm.activeFocus ? Theme.px(2) : cm.containsMouse || del.hovered ? 1 : 0
                border.color: cell.on || cm.activeFocus ? Theme.primary : Theme.textMuted
            }
            MouseArea {
                id: cm
                anchors.fill: parent
                hoverEnabled: true
                activeFocusOnTab: true
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.Button
                Accessible.name: cell.modelData.name
                onContainsMouseChanged: if (containsMouse) rest.restart(); else { rest.stop(); p.glance("") }
                onClicked: { rest.stop(); cell.use() }
                Keys.onReturnPressed: cell.use()
                Timer { id: rest; interval: 160; onTriggered: p.glance(cell.modelData.id) }
            }
            Button {
                id: del
                readonly property bool sure: p.deleting === cell.modelData.id
                visible: !cell.modelData.builtin && (cm.containsMouse || hovered || sure)
                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.px(4)
                compact: true
                icon: "trash"; text: sure ? "delete?" : ""; kind: sure ? "danger" : "plain"
                tip: sure ? "" : "delete preset"
                onClicked: { if (sure) { p.deleting = ""; p.develop.run("preset.delete", { id: cell.modelData.id }) } else p.deleting = cell.modelData.id }
            }
        }
        Txt {
            width: parent.width
            text: cell.modelData.name
            elide: Text.ElideRight
            color: cell.on ? Theme.textPrimary : Theme.textBody
            font.pixelSize: Theme.fsSmall; font.weight: cell.on ? Theme.wStrong : Theme.wBody
        }
    }
}
