import QtQuick
import Shade

Item {
    id: s
    property string name
    property bool on: false
    signal toggled(bool on)
    width: parent ? parent.width : 0
    height: Theme.px(28)
    opacity: enabled ? 1 : 0.4
    Txt { anchors.verticalCenter: parent.verticalCenter; width: parent.width - t.width - Theme.s2; elide: Text.ElideRight; text: Theme.cap(s.name); font.pixelSize: Theme.fsSmall }
    // (the switch follows what the document says, not the click)
    Toggle { id: t; anchors.right: parent.right; on: s.on; Accessible.role: Accessible.CheckBox; Accessible.name: Theme.cap(s.name); onToggled: (v) => { t.on = Qt.binding(() => s.on); s.toggled(v) } }
    KeyTarget { onGo: s.toggled(!s.on) }
}
