import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// What the picture is made of, measured: how light from left to right, its colors on the wheel.
Column {
    id: s
    required property var app
    property string kind: Store.value("film/scope", "waveform")
    onKindChanged: Store.setValue("film/scope", kind)
    spacing: Theme.px(6)
    Rectangle {
        width: parent.width; height: Theme.px(150)
        radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.42); clip: true
        border.width: 1; border.color: Theme.hair
        Repeater { model: s.kind === "vectorscope" ? 0 : 3; delegate: Rectangle { required property int index; y: Math.round(parent.height * (index + 1) / 4); width: parent.width; height: 1; color: Theme.hair } }
        Item {
            visible: s.kind === "vectorscope"
            anchors.centerIn: parent; width: parent.height - Theme.px(6); height: width
            Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.width: 1; border.color: Theme.line }
            Rectangle { anchors.centerIn: parent; width: parent.width; height: 1; color: Theme.hair }
            Rectangle { anchors.centerIn: parent; width: 1; height: parent.height; color: Theme.hair }
        }
        Shot {
            anchors.centerIn: parent
            width: s.kind === "vectorscope" ? parent.height - Theme.px(6) : parent.width - 2; height: parent.height - Theme.px(s.kind === "vectorscope" ? 6 : 2)
            office: s.app.engine
            key: s.app.hasSeq ? "scope" : ""
            arg: ({ draw: "scope", kind: s.kind, inks: [Theme.red, Theme.green, s.app.terminal[4]].map(String) })
        }
    }
    Seg {
        id: seg
        width: parent.width; fill: true; implicitHeight: Theme.px(28); iconsOnly: true
        readonly property var kinds: ["waveform", "luma", "parade", "vectorscope", "histogram"]
        model: [{ text: "waveform (RGB)", icon: "waveform" }, { text: "waveform (luma)", icon: "wave-sine" }, { text: "RGB parade", icon: "columns" }, { text: "vectorscope", icon: "=panelcolorguide" }, { text: "histogram", icon: "=histogram" }]
        onActivated: (i) => s.kind = kinds[i]
        Binding { target: seg; property: "currentIndex"; value: seg.kinds.indexOf(s.kind) }
    }
}
