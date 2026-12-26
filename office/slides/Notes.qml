import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// What is said over the slide. Its length says how long the slide will take.
Item {
    id: n
    required property var app
    // all that the slide leaves when it is as wide as it can be
    height: Math.max(Theme.px(96), (parent ? parent.height - (parent.width - 2 * app.view.gap) * app.deck.size[1] / app.deck.size[0] : 0) - 2 * app.view.gap)
    readonly property real mine: (app.slides[app.slide.index] || { seconds: 0 }).seconds
    Rectangle { width: parent.width; height: 1; color: Theme.line }
    Section {
        id: head
        x: Theme.px(20); y: Theme.px(8)
        width: parent.width - 2 * x
        height: Theme.px(26)
        icon: "note"
        text: "notes"
        context: n.app.deck.seconds > 0 ? n.app.clock(n.mine) + " for this slide, " + n.app.clock(n.app.deck.seconds) + " in total" : ""
    }
    Flickable {
        id: f
        x: head.x
        anchors.top: head.bottom; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(8)
        width: head.width
        contentHeight: words.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: f }
        C.ScrollBar.vertical: Scroll {}
        TextEdit {
            id: words
            width: f.width - Theme.px(8)
            height: Math.max(f.height, implicitHeight)
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            color: Theme.textBody
            selectionColor: Theme.soft(Theme.primary, 0.35); selectedTextColor: Theme.textPrimary
            font.family: Theme.font; font.styleName: ""; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody
            Accessible.name: "Notes for slide " + (n.app.slide.index + 1)
            property bool setting: false
            property var of: -1             // the slide these are for
            property string told: ""
            function show() {
                const s = n.app.slide;
                if (of === s.id && (activeFocus && told !== s.notes || text === s.notes)) return;       // still on its way there
                setting = true; of = s.id; text = s.notes || ""; told = text; setting = false;
            }
            Connections { target: n.app; function onSlideChanged() { words.show() } }
            Component.onCompleted: show()
            onTextChanged: if (!setting) { told = text; office.run("slide.notes", { text: text, coalesce: true }) }
            onActiveFocusChanged: if (!activeFocus) show()
            onCursorRectangleChanged: { const c = cursorRectangle; if (c.y < f.contentY) f.contentY = c.y; else if (c.y + c.height > f.contentY + f.height) f.contentY = c.y + c.height - f.height }
            Keys.onEscapePressed: n.app.back()
            Txt { visible: !words.length; text: "Add speaker notes"; color: Theme.textFaint }
        }
    }
}
