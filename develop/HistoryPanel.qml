import QtQuick
import Shade
import ShadeDevelop

// Each step since the photo was opened, the newest on top, with what it set. Click to go back there.
Fold {
    id: p
    key: "side-history"; icon: "clock-counter-clockwise"; text: "history"; startOpen: true
    // the engine names some steps its own way: said here with the words of the panels
    readonly property var own: ({ "Treatment": "Black & white", "Perspective Correction": "Upright", "Refresh Source": "New source",
                                  "Mask Adjustment": "Edit mask", "Toggle Section": "Turn section on or off", "Toggle Mask": "Show or hide mask" })
    function said(step) {
        if (own[step]) return own[step];
        if (/^(Preset: |Restore )/.test(step)) return step;             // (what follows is a name)
        const at = step.indexOf(": "), head = at < 0 ? step : step.slice(0, at);
        return head.replace(/ [A-Z](?=[a-z])/g, c => c.toLowerCase()) + (at < 0 ? "" : step.slice(at));
    }
    function show() { if (!open) { open = true; Store.setValue("develop/open/" + key, true) } }
    body: Column {
        Repeater {
            model: p.develop.history.length
            delegate: Rectangle {
                id: h
                required property int index
                readonly property int at: p.develop.history.length - 1 - index
                readonly property bool on: at === p.develop.step
                width: p.width
                height: Theme.px(28)
                radius: Theme.rControl
                color: on ? Theme.selBg : hm.containsMouse ? Theme.inner : "transparent"
                Txt {
                    anchors.left: parent.left; anchors.leftMargin: Theme.px(6); anchors.right: set.left; anchors.rightMargin: Theme.s2
                    anchors.verticalCenter: parent.verticalCenter
                    text: h.at === 0 ? "Opened" : p.said(p.develop.history[h.at] || "")
                    elide: Text.ElideRight
                    color: h.on ? Theme.textPrimary : h.at > p.develop.step ? Theme.textFaint : Theme.textBody
                    font.weight: h.on ? Theme.wStrong : Theme.wBody
                }
                Txt {
                    id: set
                    anchors.right: parent.right; anchors.rightMargin: Theme.px(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: p.develop.changes[h.at] || ""
                    color: h.on ? Theme.textPrimary : h.at > p.develop.step ? Theme.textFaint : Theme.textMuted
                    font.pixelSize: Theme.fsSmall
                }
                MouseArea {
                    id: hm
                    anchors.fill: parent
                    hoverEnabled: true
                    activeFocusOnTab: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: p.develop.run("history.restore", { index: h.at })
                    Keys.onReturnPressed: p.develop.run("history.restore", { index: h.at })
                }
            }
        }
    }
}
