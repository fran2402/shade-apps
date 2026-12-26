import QtQuick
import Shade

// Files by their pictures, whole and in their own proportions, in rows that fill the width. The first
// row, where the newest are, is taller.
Item {
    id: g
    property var items: []                  // [{ title, sub, tip, icon, picture: a file or "" }]
    property var actions: []                // [{ icon, tip, run(item) }], shown while the mouse is on one
    property real tall: Theme.px(150)
    property bool lead: true
    signal opened(var item)
    readonly property real gap: Theme.s3
    readonly property real words: Theme.px(44)
    property var ratios: ({})               // by picture, known once it is read
    property var coming: ({})
    function measured(p, r) { if (ratios[p] === r) return; coming[p] = r; soon.restart() }
    Timer { id: soon; interval: 30; onTriggered: { g.ratios = Object.assign({}, g.ratios, g.coming); g.coming = {} } }
    readonly property var places: {
        const out = [];
        let y = 0, row = [], sum = 0;
        const put = (last) => {
            const most = tall * (lead && !out.length ? 1.6 : 1), h = Math.round(Math.min(last ? most : most * 1.3, (width - gap * (row.length - 1)) / sum));
            let x = 0;
            for (const r of row) { const w = Math.floor(r * h); out.push([x, y, w, h]); x += w + gap }
            y += h + words;
            row = []; sum = 0;
        };
        for (const m of items) {
            const r = Math.max(0.62, Math.min(2.4, ratios[m.picture] || 1.5));
            row.push(r); sum += r;
            if (sum * tall * (lead && !out.length ? 1.6 : 1) + gap * (row.length - 1) >= width) put(false);
        }
        if (row.length) put(true);
        return { at: out, h: y };
    }
    height: places.h
    Repeater {
        model: g.items.length
        delegate: Item {
            id: t
            required property int index
            readonly property var m: g.items[index] || ({ title: "", sub: "", tip: "", icon: "", picture: "" })
            readonly property var p: g.places.at[index] || [0, 0, 10, 10]
            readonly property bool lit: area.containsMouse || over.hovered || kt.activeFocus
            x: p[0]; y: p[1]; width: p[2]; height: p[3] + g.words
            Accessible.role: Accessible.Button
            Accessible.name: m.title + (m.sub ? ", " + m.sub : "")
            Accessible.onPressAction: g.opened(m)
            Rectangle {
                id: ground
                width: parent.width; height: t.p[3]
                radius: Theme.px(3)
                color: pic.status === Image.Ready ? Qt.rgba(0, 0, 0, 0.25) : Theme.inner
                clip: true
                Image {
                    id: pic
                    anchors.fill: parent
                    asynchronous: true; cache: false; mipmap: true
                    // (cut only by the pixel that rounding takes; what is wider or taller than a tile can be is shown whole)
                    readonly property real own: g.ratios[t.m.picture] || 1.5
                    fillMode: own > 2.4 || own < 0.62 ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                    sourceSize.width: 900
                    source: t.m.picture ? "file://" + encodeURI(t.m.picture).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""
                    onStatusChanged: if (status === Image.Ready && implicitHeight > 0) g.measured(t.m.picture, implicitWidth / implicitHeight)
                }
                Icon { visible: pic.status !== Image.Ready; anchors.centerIn: parent; name: t.m.icon; size: Theme.px(28); color: Theme.textFaint }
            }
            Rectangle { visible: t.lit; width: parent.width; height: t.p[3]; radius: Theme.px(3); color: "transparent"; border.width: Theme.selOutline; border.color: Theme.primary }
            Txt { width: parent.width; y: t.p[3] + Theme.px(6); elide: Text.ElideMiddle; text: t.m.title; textFormat: Text.PlainText; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
            Txt { width: parent.width; y: t.p[3] + Theme.px(22); elide: Text.ElideRight; text: t.m.sub; textFormat: Text.PlainText; font.pixelSize: Theme.fsCaption; color: Theme.textMuted }
            MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: g.opened(t.m) }
            KeyTarget { id: kt; onGo: g.opened(t.m) }
            Tip { target: area; text: t.m.tip || "" }
            // (on a ground of their own: any picture may be under them)
            Rectangle {
                visible: t.lit && g.actions.length > 0
                anchors.right: parent.right; anchors.rightMargin: Theme.px(6); y: Theme.px(6)
                width: acts.width + Theme.px(4); height: acts.height + Theme.px(4)
                radius: Theme.rControl; color: Theme.panelSolid
                HoverHandler { id: over }
                Row { id: acts; anchors.centerIn: parent; Repeater { model: g.actions; delegate: SmallButton { required property var modelData; icon: modelData.icon; tip: modelData.tip; onClicked: modelData.run(t.m) } } }
            }
        }
    }
}
