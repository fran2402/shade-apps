import QtQuick
import Shade
import ShadeSettings

// A color row: the chip shows the color over a checkerboard and says what it is
// ("primary · 60 %"); clicking it opens the editor right under the row (ColorEdit, one row at a
// time), whose changes arrive in `picked(spec)`.
Box {
    id: cr
    property string spec: ""
    property string fallback: "#959ba4"
    property string reset: ""
    property bool roles: true
    property bool alpha: true
    property string uses: ""
    signal picked(string spec)
    readonly property color shown: Col.resolve(spec, fallback)
    readonly property bool open: Ui.openColor === cr
    Component.onDestruction: if (Ui.openColor === cr) Ui.openColor = null
    Rectangle {
        width: lab.implicitWidth + Theme.px(60); height: Theme.px(32); radius: Theme.rControl
        color: Qt.rgba(0, 0, 0, 0.18); border.width: 1; border.color: cr.open || bm.containsMouse ? Theme.primary : Theme.line
        Checker { x: Theme.px(5); y: Theme.px(5); width: Theme.px(22); height: width; radius: Theme.px(3)
            Rectangle { anchors.fill: parent; radius: Theme.px(3); color: cr.shown } }
        Txt { id: lab; x: Theme.px(35); anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.fs(11); color: Theme.textPrimary
            text: (cr.spec === "" || cr.spec === "default" ? "default" : Col.isRole(cr.spec) ? Col.roleOf(cr.spec) : Col.hex(cr.shown)) + " · " + Math.round(cr.shown.a * 100) + " %" }
        Icon { anchors.right: parent.right; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter
               name: cr.open ? "caret-up" : "caret-down"; size: Theme.px(12); color: Theme.textMuted }
        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: Ui.openColor = cr.open ? null : cr }
    }
    below: Loader {
        width: parent ? parent.width : 0
        // explicit: a Loader keeps its last implicit size after unloading, so the row (and the
        // page's Masonry) would stay as tall as the open editor
        height: active && item ? item.implicitHeight : 0
        active: cr.open
        sourceComponent: ColorEdit {
            spec: cr.spec === "" || cr.spec === "default" ? cr.fallback : cr.spec
            roles: cr.roles; alpha: cr.alpha; reset: cr.reset
            onEdited: (x) => cr.picked(x)
        }
    }
}
