import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// Everything the engine can do, by name. Enter does it, or asks for what it needs first; the
// sliders at the end of a line open what it can be told.
Popup {
    id: c
    required property var app
    property string words
    property int at: 0
    property var able: ({})
    readonly property var used: Store.list("audio/used")
    readonly property var shown: {
        const q = words.trim().toLowerCase().split(/\s+/).filter(w => w.length), all = app.commands.filter(k => !k.query && c.fits(k));
        if (!q.length) { const m = app.byId; return used.map(i => m[i]).filter(k => !!k).concat(all.filter(k => (k.group || "").length && c.app.keyOf(k.id).length && used.indexOf(k.id) < 0)).slice(0, 60) }
        const out = [];
        for (const k of all) {
            const n = k.name.toLowerCase(), t = n + " " + (k.group || "").toLowerCase() + " " + k.id.toLowerCase();
            if (!q.every(w => t.indexOf(w) >= 0)) continue;
            out.push([n === words.trim().toLowerCase() ? 0 : n.indexOf(q[0]) === 0 ? 1 : n.indexOf(q[0]) >= 0 ? 2 : 3, k]);
        }
        for (const e of app.offline) if (q.every(w => (e.name + " " + e.kind).toLowerCase().indexOf(w) >= 0)) out.push([e.name.toLowerCase().indexOf(q[0]) === 0 ? 1 : 2, { id: "audiosuite.process", name: e.name, group: "Effect", effect: e.id }]);
        for (const e of app.effects) {
            const n = e.name.toLowerCase();
            if (app.kinds[e.category] && !app.offline.some(o => o.id === e.id) && q.every(w => n.indexOf(w) >= 0)) out.push([n.indexOf(q[0]) === 0 ? 1 : 2, { id: "mix.insert", name: e.name, group: "Effect", effect: e.id }]);
        }
        return out.sort((a, b) => a[0] - b[0] || a[1].name.length - b[1].name.length).slice(0, 60).map(x => x[1]);
    }
    // what this window has no use for: other apps' windows and hardware, video, surround, notation, scripting
    readonly property var apart: /^(video|score|satellite|cloud|avid|project|setup|window|help|script|engine|debug|machine|sync|surround|control|collab|macro|ui|app|prefs)\./
    function fits(k) { return !apart.test(k.id) && !!app.byId[k.id] }
    onShownChanged: { at = 0; ask.restart() }
    Timer { id: ask; interval: 60; onTriggered: c.app.engine.ask("can", { ids: c.shown.map(k => k.id) }, (v) => c.able = v || {}) }
    function start(text) { words = text; what.text = text; at = 0; open(); what.input.forceActiveFocus(); what.input.selectAll(); ask.restart() }
    function go(k, tell) {
        if (!k) return;
        if (k.effect) {
            close();
            app.showEffects(k.effect);
            return;
        }
        Store.pushRecent("audio/used", k.id, 12);
        close();
        if (tell) app.fill(k.id); else app.begin(k.id);
    }
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round(parent.height * 0.12) : 0
    width: Theme.px(620)
    padding: Theme.s2
    background: Frost { follow: c; deep: true }
    contentItem: Column {
        spacing: Theme.s2
        Field {
            id: what
            width: parent.width
            icon: "magnifying-glass"
            placeholder: "Search commands"
            onTextChanged: c.words = text
            onAccepted: c.go(c.shown[c.at])
            onEscaped: c.close()
            Keys.onDownPressed: { c.at = Math.min(c.shown.length - 1, c.at + 1); list.positionViewAtIndex(c.at, ListView.Contain) }
            Keys.onUpPressed: { c.at = Math.max(0, c.at - 1); list.positionViewAtIndex(c.at, ListView.Contain) }
        }
        ListView {
            id: list
            width: parent.width
            height: Math.min(contentHeight, Theme.px(420))
            clip: true
            model: c.shown
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool off: !modelData.effect && c.able[modelData.id] === false
                width: list.width; height: Theme.px(34)
                radius: Theme.rControl
                color: index === c.at ? Theme.selBg : ra.containsMouse ? Theme.inner : "transparent"
                Accessible.role: Accessible.ListItem
                Accessible.name: modelData.name
                Accessible.onPressAction: c.go(modelData)
                Txt { id: rn; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.width * 0.5); elide: Text.ElideRight; text: row.modelData.name; textFormat: Text.PlainText; color: row.off ? Theme.textFaint : Theme.textPrimary; font.weight: Theme.wStrong }
                Txt { anchors.left: rn.right; anchors.leftMargin: Theme.s2; anchors.right: key.left; anchors.rightMargin: Theme.s2; anchors.baseline: rn.baseline; elide: Text.ElideRight; text: row.modelData.group || ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                Txt { id: key; anchors.right: more.visible ? more.left : parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.effect ? "" : c.app.keyOf(row.modelData.id); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                MouseArea { id: ra; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: c.go(row.modelData) }
                SmallButton { id: more; visible: (row.modelData.fields || []).length > 0; anchors.right: parent.right; anchors.rightMargin: Theme.px(4); anchors.verticalCenter: parent.verticalCenter; icon: "sliders-horizontal"; tip: "set options"; onClicked: c.go(row.modelData, true) }
            }
        }
        Txt { visible: !c.shown.length; x: Theme.s3; bottomPadding: Theme.s2; text: "No matching commands"; color: Theme.textMuted }
    }
}
