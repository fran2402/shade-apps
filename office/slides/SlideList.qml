import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// All the slides, small. Dragging one moves it.
Item {
    id: l
    required property var app
    readonly property real ratio: app.deck.size ? app.deck.size[1] / app.deck.size[0] : 0.5625
    Section {
        id: head
        x: Theme.s3; y: Theme.s3
        width: parent.width - 2 * x
        height: Theme.px(26)
        icon: "slideshow"
        text: "slides"
        context: l.app.deck.seconds > 0 ? l.app.clock(l.app.deck.seconds) : String(l.app.slides.length)
        trailing: SmallButton { icon: "plus"; tip: "new slide (Ctrl+M)"; onClicked: l.app.go("slide.new") }
    }
    ListView {
        id: list
        anchors.top: head.bottom; anchors.topMargin: Theme.px(6)
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        model: l.app.slides.length
        cacheBuffer: Math.max(0, height)
        spacing: Theme.px(10)
        bottomMargin: Theme.s3
        SmoothScroll { flickable: list }
        C.ScrollBar.vertical: Scroll {}
        readonly property int now: l.app.slide.index
        onNowChanged: Qt.callLater(() => list.positionViewAtIndex(list.now, ListView.Contain))
        property int dragged: -1
        property int to: -1
        delegate: Item {
            id: d
            required property int index
            readonly property var m: l.app.slides[index] || ({ id: -1 })
            readonly property bool on: index === list.now
            width: list.width
            height: Math.round(card.width * l.ratio) + 2
            opacity: list.dragged === index ? 0.4 : 1
            Accessible.role: Accessible.ListItem
            Accessible.name: "Slide " + (index + 1) + (m.title ? ", " + m.title : "") + (m.hidden ? ", hidden" : "")
            Accessible.selected: on
            Accessible.onPressAction: l.app.toSlide(index)
            Txt { x: Theme.px(8); width: Theme.px(16); horizontalAlignment: Text.AlignRight; text: String(d.index + 1); color: d.on ? Theme.textPrimary : Theme.textFaint; font.pixelSize: Theme.fsCaption; font.weight: d.on ? Theme.wHeavy : Theme.wStrong }
            Column {
                x: Theme.px(10); y: Theme.px(20); spacing: Theme.px(3)
                Icon { visible: !!d.m.transition; name: "cards-three"; size: Theme.px(12); color: Theme.textFaint }
                Icon { visible: d.m.animations > 0; name: "sparkle"; size: Theme.px(12); color: Theme.textFaint }
                Icon { visible: d.m.hidden === true; name: "eye-slash"; size: Theme.px(12); color: Theme.textFaint }
            }
            Rectangle {
                id: card
                x: Theme.px(32); width: parent.width - x - Theme.s3; height: parent.height
                color: Theme.inner
                border.width: d.on ? Theme.selOutline : 1
                border.color: d.on ? Theme.primary : area.containsMouse ? Theme.textFaint : Theme.line
                Loader {
                    anchors.fill: parent; anchors.margins: card.border.width
                    active: d.m.id >= 0
                    opacity: d.m.hidden ? 0.4 : 1
                    sourceComponent: Shot { office: l.engine; key: "thumb:" + d.m.id; arg: ({ what: "thumb", id: d.m.id, width: Math.round(card.width * Screen.devicePixelRatio) }) }
                }
            }
            Rectangle { visible: list.dragged >= 0 && list.to === d.index && list.dragged !== d.index; x: card.x; width: card.width; height: Theme.px(2); y: list.to > list.dragged ? parent.height + Theme.px(4) : -Theme.px(6); color: Theme.primary }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                property real from: 0
                onPressed: (m) => { from = m.y; l.app.toSlide(d.index); l.app.slidesLast = true; if (m.button === Qt.RightButton) l.offer(area, m.x, m.y) }
                onPositionChanged: (m) => {
                    if (!(m.buttons & Qt.LeftButton) || list.dragged < 0 && Math.abs(m.y - from) < 8) return;
                    list.dragged = d.index;
                    const y = mapToItem(list.contentItem, 0, m.y).y;
                    list.to = Math.max(0, Math.min(list.count - 1, Math.floor(y / (d.height + list.spacing))));
                }
                onReleased: { const a = list.dragged, b = list.to; list.dragged = -1; list.to = -1; if (a >= 0 && b >= 0 && a !== b) l.app.run("slide.move", { from: a, to: b }) }
                onCanceled: { list.dragged = -1; list.to = -1 }
            }
        }
    }
    readonly property var engine: office
    function offer(area, x, y) {
        const run = (id, p) => () => app.run(id, p || {});
        app.menu.show(area, x, y, [
            { text: "new slide", icon: "plus", key: "Ctrl+M", run: run("slide.new") },
            { text: "duplicate slide", icon: "copy-simple", run: run("slide.duplicate") },
            { text: "copy", icon: "copy", key: "Ctrl+C", run: () => { app.slidesLast = true; app.copy(false) } },
            { text: "paste", icon: "clipboard", key: "Ctrl+V", run: () => app.paste() },
            null,
            { text: "layout", icon: "layout", run: () => app.showTool("layout") },
            { text: app.slide.hidden ? "unhide slide" : "hide slide", icon: app.slide.hidden ? "eye" : "eye-slash", run: run("slide.hide", { hidden: !app.slide.hidden }) },
            { text: "start show from here", icon: "presentation", key: "Shift+F5", run: () => app.present(true) },
            null,
            { text: "delete slide", icon: "trash", enabled: app.slides.length > 1, run: run("slide.delete") }
        ]);
    }
}
