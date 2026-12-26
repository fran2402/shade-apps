import QtQuick
import Shade
import ShadeSettings

// Under pages that change Hyprland: whether the changes outlive a restart.
Rectangle {
    id: n
    width: parent ? parent.width : 0
    visible: !Hypr.running || !Hypr.sourced
    implicitHeight: Math.max(Theme.px(48), txt.implicitHeight + Theme.px(20))
    radius: Theme.rControl
    color: Theme.soft(Theme.yellow, 0.08)
    border.width: 1
    border.color: Theme.soft(Theme.yellow, 0.35)
    Icon { id: ic; name: "warning-circle"; size: Theme.px(16); color: Theme.yellow; anchors.left: parent.left; anchors.leftMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter }
    Txt {
        id: txt
        anchors.left: ic.right
        anchors.leftMargin: Theme.s3
        anchors.right: add.visible ? add.left : parent.right
        anchors.rightMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        wrapMode: Text.Wrap
        color: Theme.textBody
        font.weight: Theme.wBody
        font.pixelSize: Theme.fsSmall
        text: !Hypr.running ? "Hyprland is not running: window and input settings are saved to " + Hypr.confPath.replace(Sys.home, "~") + " and apply at its next start."
            : "Changes apply now. To keep them after Hyprland restarts, " + Hypr.mainConf.split("/").pop() + " has to load " + (/\.lua$/.test(Hypr.mainConf) ? "shade-settings.lua" : Hypr.confPath.replace(Sys.home, "~")) + " (one line at its end)."
    }
    Button {
        id: add
        visible: Hypr.running && !Hypr.sourced
        kind: "outline"
        icon: "plus"
        text: "add the line"
        anchors.right: parent.right
        anchors.rightMargin: Theme.s3
        anchors.verticalCenter: parent.verticalCenter
        onClicked: Hypr.addSource() ? Ui.toast(Hypr.mainConf.split("/").pop() + " now loads the shade settings") : Ui.toast("Could not edit " + Hypr.mainConf.split("/").pop(), true)
    }
}
