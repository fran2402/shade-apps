import QtQuick
import QtQuick.Effects
import Shade
import ShadeOrganizer
import "avatars.js" as Avatars

// Who wrote: their picture when one is found (Gravatar, the sender's BIMI logo or site icon),
// else their initials on a colour of their own (the same address, the same colour).
Rectangle {
    id: av
    property string name
    property string key
    property real size: Theme.px(34)
    property string picture: ""
    readonly property string letters: {
        const words = (name || key || "?").replace(/["'<>]/g, "").replace(/@.*/, "").split(/[\s._,-]+/).filter(w => w.length && /\w/.test(w[0]));
        return words.length > 1 ? (words[0][0] + words[1][0]).toUpperCase() : (words[0] || "?").slice(0, 2).toUpperCase();
    }
    readonly property color tint: {
        let h = 0;
        const s = (key || name || "").toLowerCase();
        for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) >>> 0;
        return Theme.accents[h % Theme.accents.length];
    }
    // list rows are reused: an answer for an address this row no longer shows is dropped
    onKeyChanged: {
        picture = "";
        const k = key;
        if (k.indexOf("@") > 0) Avatars.get(Mail, k, p => { if (av.key === k) av.picture = p });
    }
    Component.onCompleted: keyChanged()

    width: size
    height: size
    radius: size / 2
    color: Theme.soft(tint, 0.22)
    border.width: 1
    border.color: Theme.soft(tint, 0.5)
    Text {
        anchors.centerIn: parent
        visible: !shown.visible
        text: av.letters
        color: av.tint
        font.family: Theme.font
        font.pixelSize: av.size * 0.36
        font.weight: Theme.wHeavy
    }
    Image {
        id: pic
        anchors.fill: parent
        visible: false
        source: av.picture.length ? "file://" + av.picture : ""
        sourceSize: Qt.size(av.size * 2, av.size * 2)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
    }
    Item {
        id: mask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle { anchors.fill: parent; radius: width / 2; color: "black" }
    }
    MultiEffect {
        id: shown
        anchors.fill: parent
        visible: pic.status === Image.Ready
        source: pic
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
    }
}
