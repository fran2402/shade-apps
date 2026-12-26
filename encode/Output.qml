import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// One thing that is made of a video: what it is, where it goes, how far it is.
Rectangle {
    id: o
    required property var app
    required property var job
    required property var out
    readonly property string state_: out.state || ""
    readonly property var live: app.live[out.id] || null
    readonly property bool on: app.out !== null && app.out.id === out.id
    readonly property var look: ({ waiting: ["clock", Theme.textMuted, "Waiting"], held: ["pause", Theme.textFaint, "On hold"], encoding: ["play", Theme.primary, "Encoding"], done: ["check-circle", Theme.green, "Done"], failed: ["warning-circle", Theme.red, "Failed"], stopped: ["stop", Theme.orange, "Stopped"] })[state_] || ["clock", Theme.textMuted, ""]
    width: parent ? parent.width : 0
    height: Theme.px(44)
    radius: Theme.rControl
    color: on ? Theme.selBg : ma.containsMouse ? Theme.hoverBg : Qt.rgba(0, 0, 0, 0.14)
    border.width: on ? Theme.selOutline : 0; border.color: Theme.primary
    Accessible.role: Accessible.ListItem
    Accessible.name: (out.preset || "") + ", " + look[2]
    function menu(x, y) {
        const a = app, id = out.id, s = state_;
        a.pick(id);
        a.menuAt(o, x, y, [
            s === "done" ? { text: "play", icon: "play", run: () => Os.detach([Os.has("shade-video") ? "shade-video" : "xdg-open", o.out.file]) } : undefined,
            s === "done" ? { text: "show in files", icon: "folder-open", run: () => Os.detach(["shade-files", a.dirOf(o.out.file)]) } : undefined,
            /done|failed|stopped/.test(s) ? { text: "encode again", icon: "arrows-clockwise", run: () => a.again(id) } : undefined,
            s === "waiting" ? { text: "put on hold", icon: "pause", run: () => a.mark(id, { state: "held" }) } : undefined,
            s === "held" ? { text: "release hold", icon: "play", run: () => a.again(id) } : undefined,
            { text: "duplicate", icon: "copy", key: "Ctrl+D", run: () => a.twice() },
            { text: "apply settings to all", icon: "stack", run: () => a.useForAll() },
            { text: "save as preset…", icon: "floppy-disk", key: "Ctrl+S", run: () => a.saveAs() },
            { text: "show log", icon: "list-bullets", run: () => { a.page = "log"; a.showSettings = true } }, null,
            { text: s === "encoding" ? "stop and remove…" : "remove", icon: "trash", key: "Delete", run: () => a.removeChosen() }]);
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: (m) => { if (m.button === Qt.RightButton) o.menu(m.x, m.y); else o.app.pick(o.out.id) } }
    KeyTarget { onGo: o.app.pick(o.out.id) }
    Icon { id: ic; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: o.look[0]; color: o.look[1]; size: Theme.px(16) }
    Column {
        anchors.left: ic.right; anchors.leftMargin: Theme.s3; anchors.right: side.left; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.px(2)
        Txt { width: parent.width; elide: Text.ElideRight; text: (o.out.preset || "") + (o.out.changed ? " (modified)" : ""); textFormat: Text.PlainText; font.weight: Theme.wStrong; font.pixelSize: Theme.fsBody }
        Txt { width: parent.width; elide: o.state_ === "failed" ? Text.ElideRight : Text.ElideMiddle; textFormat: Text.PlainText; font.pixelSize: Theme.fsCaption; color: o.state_ === "failed" ? Theme.red : Theme.textMuted
            text: o.state_ === "failed" ? String(o.out.why).split("\n").pop() : o.state_ === "done" ? o.app.short(o.out.file) : o.out.p ? R.says(o.out.p) : "" }
    }
    Row {
        id: side
        anchors.right: parent.right; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        Column {
            visible: o.live !== null
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(5)
            Txt { width: Theme.px(210); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; font.pixelSize: Theme.fsCaption; color: Theme.textBody
                text: !o.live ? "" : [Math.round(o.live.done * 100) + "%", o.app.resting ? "paused" : o.live.step, o.live.rate > 0 ? Math.round(o.live.rate) + " fps" : "", o.live.left > 0 ? R.clock(o.live.left) + " left" : ""].filter(x => x).join("  ·  ") }
            Meter { width: Theme.px(210); frac: o.live ? o.live.done : 0; fill: o.app.resting ? Theme.tick : Theme.primary }
        }
        Txt { visible: o.live === null; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.fsSmall; color: o.state_ === "done" ? Theme.textPrimary : Theme.textMuted
            text: o.state_ === "done" ? (o.out.size > 0 ? R.bytes(o.out.size) : "Done") : o.out.guess > 0 && o.state_ === "waiting" ? "about " + R.bytes(o.out.guess) : o.look[2] }
        SmallButton { id: dots; anchors.verticalCenter: parent.verticalCenter; icon: "dots-three"; tip: "more"; onClicked: o.menu(dots.mapToItem(o, 0, 0).x - Theme.px(210), o.height) }
    }
}
