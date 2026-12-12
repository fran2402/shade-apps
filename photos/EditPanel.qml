import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadePhotos

// The tools: crop and turn, the seven adjustments (double click one: back to 0), the looks, and
// at the foot revert / save a copy / save.
Item {
    id: ep
    required property var app
    required property var editor
    readonly property var e: editor.edit

    readonly property var sliders: [
        ["exposure", "sun", "exposure"], ["contrast", "circle-half", "contrast"], ["highlights", "sun-horizon", "highlights"],
        ["shadows", "moon", "shadows"], ["saturation", "drop", "saturation"], ["warmth", "thermometer-simple", "warmth"],
        ["vignette", "aperture", "vignette"]]
    readonly property var looks: [["none", "none"], ["film", "film"], ["mono", "mono"], ["cool", "cool"], ["fade", "fade"], ["vivid", "vivid"]]

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.bottomMargin: foot.height + Theme.s3
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}

        Column {
            id: col
            width: flick.width - Theme.px(6)
            spacing: Theme.s2

            Section {
                width: parent.width
                icon: "crop"; text: "crop & rotate"
                IconButton { compact: true; icon: "arrow-u-up-left"; enabled: ep.app.history.length > 0; tip: "undo (Ctrl+Z)"; onClicked: ep.app.undo() }
                IconButton { compact: true; icon: "arrow-u-up-right"; enabled: ep.app.future.length > 0; tip: "redo (Ctrl+Shift+Z)"; onClicked: ep.app.redo() }
            }
            Flow {
                width: parent.width
                spacing: Theme.px(6)
                Repeater {
                    model: ep.app.aspects
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool on: ep.app.aspect === modelData[0]
                        width: Math.max(Theme.px(44), al.implicitWidth + Theme.s3)
                        height: Theme.px(28)
                        radius: Theme.rControl
                        color: on ? Theme.selBg : am.containsMouse ? Theme.hoverBg : Theme.inner
                        border.width: on ? Theme.px(2) : 0
                        border.color: Theme.primary
                        Text { id: al; anchors.centerIn: parent; text: modelData[1]; color: parent.on ? Theme.textPrimary : Theme.textMuted
                            font.family: Theme.font; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong }
                        MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ep.app.setAspect(modelData[0]) }
                    }
                }
            }
            Row {
                spacing: Theme.px(6)
                Button { compact: true; icon: "arrow-counter-clockwise"; text: "left"; tip: "turn left (Shift+R)"; onClicked: ep.app.turn(-90) }
                Button { compact: true; icon: "arrow-clockwise"; text: "right"; tip: "turn right (R)"; onClicked: ep.app.turn(90) }
                Button { compact: true; icon: "flip-horizontal"; text: "flip"; checked: !!ep.e.flip; tip: "mirror left and right"; onClicked: ep.app.change("flip", !ep.e.flip) }
            }

            Item { width: 1; height: Theme.s2 }
            Section {
                width: parent.width
                icon: "sliders-horizontal"; text: "adjust"
                Button {
                    compact: true; icon: "magic-wand"; text: "auto"; tip: "levels from the picture's own light"
                    onClicked: { const s = ep.editor.suggest(); if (Object.keys(s).length) ep.app.changeMany(s) }
                }
            }
            Repeater {
                model: ep.sliders
                delegate: Slide {
                    required property var modelData
                    width: col.width
                    bipolar: true
                    from: -100; to: 100; step: 1
                    icon: modelData[1]
                    text: modelData[2]
                    value: ep.e[modelData[0]] || 0
                    format: (v) => (v > 0 ? "+" : "") + Math.round(v)
                    // one undo step per drag: the edit as it was before it started
                    property var before: null
                    onMoved: (v) => { if (before === null) before = Object.assign({}, ep.e); ep.app.change(modelData[0], v, true) }
                    onDone: (v) => {
                        if (before !== null) { ep.app.history = ep.app.history.concat([before]).slice(-60); ep.app.future = []; }
                        before = null;
                    }
                }
            }

            Item { width: 1; height: Theme.s2 }
            Section { width: parent.width; icon: "swatches"; text: "looks"; context: ep.e.look && ep.e.look !== "none" ? ep.e.look : "" }
            Grid {
                width: parent.width
                columns: 3
                spacing: Theme.px(6)
                Repeater {
                    model: ep.looks
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool on: (ep.e.look || "none") === modelData[0]
                        width: (col.width - Theme.px(12)) / 3
                        height: width * 0.78 + Theme.px(22)
                        radius: Theme.rControl
                        color: on ? Theme.selBg : lm.containsMouse ? Theme.hoverBg : Theme.inner
                        border.width: on ? Theme.px(2) : 0
                        border.color: Theme.primary
                        Rectangle {
                            x: Theme.px(4); y: Theme.px(4)
                            width: parent.width - Theme.px(8); height: parent.width * 0.78 - Theme.px(4)
                            radius: Theme.px(3); clip: true; color: Qt.rgba(0, 0, 0, 0.3)
                            Image {
                                anchors.fill: parent
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                source: ep.editor.generation > 0 ? ep.editor.lookPreview(modelData[0]) : ""
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.px(5)
                            text: modelData[1]
                            color: parent.on ? Theme.textPrimary : Theme.textMuted
                            font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
                        }
                        MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ep.app.change("look", modelData[0]) }
                    }
                }
            }
        }
    }

    Item {
        id: foot
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Theme.control
        Button { anchors.left: parent.left; icon: "arrow-counter-clockwise"; text: "revert"; enabled: ep.editor.edited; tip: "back to the picture as it is"; onClicked: ep.app.revert() }
        Row {
            anchors.right: parent.right
            spacing: Theme.s2
            Button { kind: "outline"; icon: "copy"; text: "save copy"; enabled: ep.editor.edited && !ep.editor.saving; tip: "next to it, as …-edited (Ctrl+Shift+S)"; onClicked: ep.app.saveCopy() }
            Button { kind: "primary"; icon: "floppy-disk"; text: "save"; enabled: ep.editor.edited && !ep.editor.saving; tip: "over the photo; the original is kept (Ctrl+S)"; onClicked: ep.app.saveOver() }
        }
    }
}
