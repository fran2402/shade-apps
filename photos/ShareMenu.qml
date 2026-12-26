import QtQuick
import Shade
import ShadePhotos

// Where the picture can go: a phone over KDE Connect, the clipboard, the wallpaper, its folder,
// another app.
Popup {
    id: menu
    required property var app
    width: Theme.px(290)
    property var phones: []          // [{id, name}]
    onOpened: {
        phones = [];
        if (!Os.has("kdeconnect-cli")) return;
        Os.run(["kdeconnect-cli", "-a", "--id-name-only"], function (code, out) {
            menu.phones = out.split("\n").filter(l => l.trim().length).map(l => ({ id: l.slice(0, l.indexOf(" ")), name: l.slice(l.indexOf(" ") + 1) }));
        });
    }
    readonly property var editors: [["gimp", "GIMP"], ["krita", "Krita"], ["darktable", "darktable"], ["inkscape", "Inkscape"]].filter(a => Os.has(a[0]))

    component Row_: Rectangle {
        id: r
        property string icon
        property string label
        property string detail
        signal picked()
        width: parent.width
        height: Theme.px(34)
        radius: Theme.rControl
        color: rm.containsMouse ? Theme.hoverBg : "transparent"
        Icon { id: ri; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: r.icon; size: Theme.px(15); color: Theme.textMuted }
        Txt { anchors.left: ri.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: Theme.cap(r.label)
            color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wBody }
        Txt { anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: r.detail
            color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption }
        MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { menu.close(); r.picked() } }
    }

    contentItem: Column {
        spacing: Theme.px(2)
        Repeater {
            model: menu.phones
            delegate: Row_ {
                required property var modelData
                icon: "device-mobile"; label: "send to " + modelData.name; detail: "KDE Connect"
                onPicked: Os.run(["kdeconnect-cli", "-d", modelData.id, "--share", menu.app.current], function (code) {
                    menu.app.notify(code === 0 ? "Sent to " + modelData.name : "Could not send the picture", code === 0 ? "done" : "warn");
                })
            }
        }
        Row_ { icon: "copy"; label: "copy the picture"; detail: "Ctrl+C"
            onPicked: menu.app.notify(menu.app.copyPicture(menu.app.current) ? "Picture copied" : "Could not copy the picture", "done") }
        Row_ { icon: "link-simple"; label: "copy its path"; onPicked: { Os.copy(menu.app.current); menu.app.notify("path copied", "done") } }
        Row_ {
            icon: "monitor"; label: "set as wallpaper"; detail: "shade"
            onPicked: {
                const conf = Os.home + "/.config/quickshell/wall/config.json";
                const c = Os.readJson(conf) || {};
                c.image = menu.app.current;
                menu.app.notify(Os.writeJson(conf, c) ? "Wallpaper set" : "Could not write " + conf, "done");
            }
        }
        Row_ { icon: "folder-open"; label: "show in its folder"; onPicked: { if (!Os.detach(["shade-files", menu.app.current])) Os.openUrl(menu.app.folder) } }
        Repeater {
            model: menu.editors
            delegate: Row_ {
                required property var modelData
                icon: "paint-brush"; label: "open in " + modelData[1]
                onPicked: Os.detach([modelData[0], menu.app.current])
            }
        }
    }
}
