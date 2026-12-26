import QtQuick
import Shade

// What a model wrote, on top of a mail, a file or a page: the sparkle and a name in orchid
// capitals, where it ran on the right ("on this machine · qwen3 8b · 0.7 s"), the text with its
// sources as numbered chips ([1] in the text), the sources listed under it. While the model works
// it shows what it reads (AiThinking); `error` replaces the text with what went wrong.
// `collapsible`: a caret in the head (or a click on the title) folds it to the head and one line.
Rectangle {
    id: card
    property string title: "summary"
    property string icon: "sparkle"     // what the model did: text-align-left for a summary, translate…
    property string model: ""
    property real seconds: -1
    property bool busy: false
    property string busyText: "reading"
    property real progress: -1          // 0..1 when known, for the line under busyText
    property string text: ""
    property string error: ""
    property var sources: []            // [{ n, label, sub }]
    property bool closable: false
    property bool collapsible: false
    property bool collapsed: false
    readonly property bool open: !(collapsible && collapsed)
    default property alias extra: more.data
    signal sourceClicked(int n)
    signal stop()
    signal closed()

    implicitHeight: col.implicitHeight + moreBox.height + Theme.px(24)
    radius: Theme.rounding
    color: Theme.aiFill
    border.width: 1
    border.color: Theme.aiCardEdge

    // "[1]" → a small numbered chip that can be clicked; **x** → bold
    function rich(t) {
        const chip = Theme.aiChip, ink = Theme.textMuted;
        const hex = (c, a) => "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")";
        let s = String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        s = s.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>");
        s = s.replace(/\[(\d{1,2})\]/g, (m, n) => "<a href=\"src:" + n + "\" style=\"text-decoration:none\"><span style=\"background-color:"
                       + hex(Theme.ai, 0.22) + ";color:" + ink + ";font-size:" + Theme.fsCaption + "px\">&nbsp;" + n + "&nbsp;</span></a>");
        return s.replace(/\n/g, "<br>");
    }

    // a double tap anywhere on a written card (a summary, a translation) folds it, or opens it again
    TapHandler {
        enabled: card.collapsible && card.text.length > 0
        onDoubleTapped: card.collapsed = !card.collapsed
    }

    Column {
        id: col
        x: Theme.px(14); y: Theme.px(12)
        width: card.width - Theme.px(28)
        spacing: Theme.px(8)

        Item {
            width: col.width; height: Theme.px(18)
            Row {
                id: head
                spacing: Theme.px(8)
                anchors.verticalCenter: parent.verticalCenter
                AiMark { name: card.icon; size: Theme.px(13); anchors.verticalCenter: parent.verticalCenter }
                Txt { text: card.title.toUpperCase(); color: Theme.ai; font.pixelSize: Theme.fs(11); font.weight: Theme.wStrong
                      font.letterSpacing: Theme.fs(11) * 0.14; anchors.verticalCenter: parent.verticalCenter }
            }
            MouseArea {
                anchors.fill: head
                enabled: card.collapsible
                cursorShape: Qt.PointingHandCursor
                onClicked: card.collapsed = !card.collapsed
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: (card.closable ? Theme.px(22) : 0) + (card.collapsible ? Theme.px(22) : 0)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(5)
                Icon { name: "lock-simple"; size: Theme.px(11); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                Txt {
                    text: ["on this machine", card.model, card.seconds >= 0 ? card.seconds.toFixed(1) + " s" : ""].filter(x => x).join(" · ")
                    color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter
                }
            }
            Item {
                visible: card.collapsible
                anchors.right: parent.right; anchors.rightMargin: card.closable ? Theme.px(22) : 0
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(16); height: Theme.px(16)
                Icon { anchors.centerIn: parent; name: card.collapsed ? "caret-down" : "caret-up"; size: Theme.px(12)
                       color: ca.containsMouse ? Theme.textPrimary : Theme.textFaint }
                MouseArea { id: ca; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: card.collapsed = !card.collapsed }
            }
            Item {
                visible: card.closable
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(16); height: Theme.px(16)
                Icon { anchors.centerIn: parent; name: "x"; size: Theme.px(12); color: xa.containsMouse ? Theme.textPrimary : Theme.textFaint }
                MouseArea { id: xa; anchors.fill: parent; anchors.margins: -Theme.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.closed() }
            }
        }

        // folded: its first line, quietly
        Txt {
            visible: !card.open && card.text.length > 0 && !card.error.length
            width: col.width
            elide: Text.ElideRight
            maximumLineCount: 1
            textFormat: Text.PlainText
            text: card.text.replace(/\*\*/g, "").split("\n")[0]
            color: Theme.textMuted
            font.pixelSize: Theme.fsSmall
        }
        AiThinking {
            visible: card.busy && !card.text.length && card.open
            width: col.width
            text: card.busyText
            progress: card.progress
            onStop: card.stop()
        }
        Txt {
            visible: card.error.length > 0 && card.open
            width: col.width
            wrapMode: Text.Wrap
            text: card.error
            color: Theme.orange
            font.pixelSize: Theme.fsSmall
        }
        Txt {
            visible: card.text.length > 0 && !card.error.length && card.open
            width: col.width
            wrapMode: Text.Wrap
            textFormat: Text.RichText
            text: card.rich(card.text)
            color: Theme.textPrimary
            lineHeight: 1.25
            onLinkActivated: (l) => card.sourceClicked(parseInt(l.slice(4)))
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton; cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
        }
        Column {
            visible: card.sources.length > 0 && !card.busy && card.open
            width: col.width
            spacing: Theme.px(3)
            Repeater {
                model: card.sources
                Row {
                    required property var modelData
                    spacing: Theme.px(6)
                    Rectangle {
                        width: Theme.px(16); height: Theme.px(15); radius: Theme.px(2)
                        color: Theme.aiChip
                        anchors.verticalCenter: parent.verticalCenter
                        Txt { anchors.centerIn: parent; text: modelData.n; color: Theme.textMuted; font.pixelSize: Theme.fsMicro; font.weight: Theme.wStrong }
                    }
                    Txt {
                        width: Math.min(implicitWidth, col.width - Theme.px(24))
                        elide: Text.ElideRight
                        text: modelData.label + (modelData.sub ? "  ·  " + modelData.sub : "")
                        color: sa.containsMouse ? Theme.textPrimary : Theme.textFaint
                        font.pixelSize: Theme.fsCaption
                        anchors.verticalCenter: parent.verticalCenter
                        MouseArea { id: sa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.sourceClicked(modelData.n) }
                    }
                }
            }
        }
    }
    // the caller's own content, under the rest. Kept out of `col` and never hidden for being empty:
    // a positioner measures only children that are effectively visible, so hiding this box while it
    // measured 0 would keep it 0 (and hidden) for good. Its gap above comes with it.
    Item {
        id: moreBox
        x: col.x; y: col.y + col.height
        width: col.width
        visible: card.open
        height: visible && more.implicitHeight > 0 ? more.implicitHeight + col.spacing : 0
        Flow { id: more; y: col.spacing; width: parent.width; spacing: Theme.px(8) }
    }
}
