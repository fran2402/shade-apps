import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeDevelop

// The picture's tones, always; under them what the chosen tool has to set.
Item {
    id: pane
    required property var app
    required property var develop

    Rectangle {
        id: tones
        width: parent.width
        height: Theme.px(108)
        radius: Theme.rControl
        color: hm.containsMouse ? Theme.hoverBg : Theme.inner
        border.width: pane.app.clip ? Theme.selOutline : 0
        border.color: Theme.primary
        Histogram {
            anchors.fill: parent
            anchors.margins: Theme.s2
            anchors.bottomMargin: Theme.px(24)
            develop: pane.develop
            red: Theme.red; green: Theme.green; blue: Theme.c("blue", "#61afef")
            luma: Theme.soft(Theme.textFaint, 0.28)
        }
        // how it was taken, in one line
        Txt {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.margins: Theme.px(6); anchors.leftMargin: Theme.s2; anchors.rightMargin: Theme.s2
            readonly property var i: pane.develop.info
            text: [i.iso ? "ISO " + i.iso : "", i.focal ? Math.round(i.focal) + " mm" : "", i.aperture ? "f/" + Math.round(i.aperture * 10) / 10 : "", i.shutter ? String(i.shutter).replace(/ ?s$/, "") + " s" : ""].filter(s => s).join("   ")
                  || (pane.develop.sourceWidth ? pane.develop.sourceWidth + " × " + pane.develop.sourceHeight : "")
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: Theme.textFaint; font.pixelSize: Theme.fsCaption
        }
        MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pane.app.clip = !pane.app.clip }
        Tip { target: hm; text: "show clipping (J)" }
    }
    Flickable {
        id: flick
        anchors.top: tones.bottom
        anchors.topMargin: Theme.s3
        anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: foot.top
        anchors.bottomMargin: Theme.s3
        enabled: pane.develop.error.length === 0
        contentHeight: tool.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false          // drags are for the sliders; the wheel and the bar scroll
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }
        Loader {
            id: tool
            width: flick.width - Theme.px(8)
            sourceComponent: ({ edit: edit, crop: crop, heal: heal, mask: mask, info: info })[pane.app.tool]
            onSourceComponentChanged: flick.contentY = 0
            opacity: status === Loader.Ready ? 1 : 0
        }
        Component { id: edit; EditPanel { app: pane.app; develop: pane.develop } }
        Component { id: crop; CropPanel { app: pane.app; develop: pane.develop } }
        Component { id: heal; HealPanel { app: pane.app; develop: pane.develop } }
        Component { id: mask; MaskPanel { app: pane.app; develop: pane.develop } }
        Component { id: info; InfoPanel { app: pane.app; develop: pane.develop } }
    }
    Item {
        id: foot
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: Theme.control
        Button {
            anchors.left: parent.left
            icon: "arrow-counter-clockwise"; text: "reset"
            enabled: pane.develop.edited; tip: "reset all edits"
            onClicked: pane.develop.run("develop.reset")
        }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            IconButton { icon: "=copystyle"; enabled: pane.develop.edited; tip: "copy edits (Ctrl+C)"; onClicked: pane.app.copyEdits() }
            IconButton { icon: "=pastestyle"; enabled: pane.develop.copied; tip: "paste edits (Ctrl+V)"; onClicked: pane.app.pasteEdits() }
        }
    }
}
