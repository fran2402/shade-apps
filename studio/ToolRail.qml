import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// The tools down the left edge, a button for each category with the tool of it used last; clicked again
// (or with the right button, or held) it shows them all, under what they do. The two colors stand at its foot.
Item {
    id: r
    required property var app
    readonly property string now: Tools.main(app.tool)
    readonly property var groups: Tools.rail
    readonly property int gaps: groups.filter(c => c.gap).length
    // (two columns when one has no room for all, as Photoshop's rail can be set to)
    readonly property bool twin: groups.length * Theme.px(32) + gaps * Theme.px(9) > tray.height
    width: Theme.px(twin ? 80 : 46)
    Flickable {
        id: tray
        width: parent.width
        height: Math.max(0, wells.y - Theme.s1)
        contentHeight: col.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        SmoothScroll { flickable: tray }
        Flow {
            id: col
            width: parent.width
            Repeater {
                model: r.groups
                delegate: Column {
                    id: g
                    required property int index
                    required property var modelData
                    readonly property var group: modelData.parts.reduce((l, p) => l.concat(p[1]), [])
                    readonly property bool on: group.indexOf(r.now) >= 0
                    readonly property string store: "studio/tools/" + group[0]
                    property string shown: Store.value(store, group[0])
                    readonly property string face: on ? r.now : group.indexOf(shown) >= 0 ? shown : group[0]
                    onFaceChanged: if (on) { shown = face; Store.setValue(store, face) }
                    width: Theme.px(r.twin ? 38 : 46)
                    Item { visible: !r.twin && modelData.gap === true; width: parent.width; height: Theme.px(9); Rectangle { anchors.centerIn: parent; width: Theme.px(22); height: 1; color: Theme.line } }
                    RailButton {
                        id: btn
                        width: parent.width
                        icon: Tools.all[g.face].icon
                        tip: fly.visible ? "" : Tools.tip(g.face)
                        on: g.on
                        onClicked: if (g.on && g.group.length > 1) fly.show(btn, g.modelData); else r.app.setTool(g.face)
                        // there is more behind it
                        Rectangle { visible: g.group.length > 1; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.px(8); width: Theme.px(3); height: width; radius: width / 2; color: g.on ? Theme.primary : Theme.textFaint }
                        TapHandler { enabled: g.group.length > 1; acceptedButtons: Qt.RightButton; onTapped: fly.show(btn, g.modelData) }
                        TapHandler { enabled: g.group.length > 1; longPressThreshold: 0.35; gesturePolicy: TapHandler.DragThreshold; onLongPressed: fly.show(btn, g.modelData) }
                    }
                }
            }
        }
    }
    Popup {
        id: fly
        property var kind: ({ name: "", parts: [] })
        function show(item, category) {
            kind = category;
            const p = item.mapToItem(parent, item.width, 0);
            x = p.x;
            y = Qt.binding(() => Math.max(0, Math.min(p.y - padding, r.height - implicitHeight)));
            open();
        }
        width: Theme.px(248)
        padding: Theme.px(6)
        // (it opens over the picture, which may be white: nothing shows through)
        background: Rectangle { radius: Theme.rControl; color: Theme.solidRaised; border.width: 2; border.color: Theme.line }
        contentItem: Column {
            spacing: Theme.px(1)
            Section { x: Theme.px(6); width: parent.width - 2 * x; height: Theme.px(28); text: fly.kind.name }
            Repeater {
                model: fly.kind.parts
                delegate: Column {
                    id: part
                    required property int index
                    required property var modelData
                    width: parent.width
                    Rectangle { visible: part.index > 0; x: Theme.px(6); width: parent.width - 2 * x; height: 1; color: Theme.line }
                    Item {
                        visible: part.modelData[0].length > 0
                        width: parent.width; height: Theme.px(26)
                        Txt { x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; text: part.modelData[0]; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                    }
                    Repeater {
                        model: part.modelData[1]
                        delegate: ListRow {
                            required property var modelData
                            height: Theme.px(28)
                            icon: Tools.all[modelData].icon
                            text: Theme.cap(Tools.all[modelData].text)
                            sub: Tools.keyOf(modelData)
                            on: r.now === modelData
                            onClicked: { fly.close(); r.app.setTool(modelData) }
                        }
                    }
                }
            }
        }
    }

    // what is drawn with: a shape's fill and outline, or the brush's color and the second one
    Item {
        id: wells
        readonly property bool art: r.app.colorsArt
        readonly property var pair: art ? [r.app.fill, r.app.stroke] : [r.app.colors.front, r.app.colors.back]
        function choose(i, item) {
            const which = art ? ["fill", "stroke"][i] : ["front", "back"][i];
            r.app.pickColor(item, pair[i], art, (v, last) => r.app.setColor(which, v, last));
        }
        x: Theme.px(8)
        y: parent.height - height
        width: Theme.px(32); height: Theme.px(58)
        Ink { id: two; x: Theme.px(10); y: Theme.px(34); width: Theme.px(22); height: Theme.px(22); ink: wells.pair[1] || ""; line: wells.art; tip: wells.art ? "Stroke Color" : "Background Color"; Accessible.name: tip; onClicked: wells.choose(1, two) }
        Ink { id: one; y: Theme.px(24); width: Theme.px(22); height: Theme.px(22); ink: wells.pair[0] || ""; tip: wells.art ? "Fill Color" : "Foreground Color"; Accessible.name: tip; onClicked: wells.choose(0, one) }
        SmallButton { x: -Theme.px(3); width: Theme.px(18); height: Theme.px(20); icon: "circle-half"; tip: wells.art ? "Default Fill and Stroke (D)" : "Default Colors (D)"; onClicked: r.app.plainColors() }
        SmallButton { x: Theme.px(16); width: Theme.px(18); height: Theme.px(20); icon: "swap"; tip: wells.art ? "Swap Fill and Stroke (X)" : "Switch Colors (X)"; onClicked: r.app.swapColors() }
    }
}
