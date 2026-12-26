import QtQuick
import Shade
import ShadeSettings

// What happens when you step away, on one line: dim, the idle screen, lock, sleep. Each step has
// a switch; drag a marker to move it, and the steps after it move along so the order holds.
// Writes idle.dimOn / idle.dim, idle.show / idle.timeout, lock.auto / lock.after and
// idle.sleepOn / idle.suspend (seconds): the keys the shell's idle watchers read.
Column {
    id: tl
    width: parent ? parent.width : 0
    spacing: Theme.s3
    readonly property int axis: 60                       // minutes shown
    readonly property real labelW: Math.min(Theme.px(230), width * 0.36)

    // on / off per step
    property bool dimOn: Cfg.get("idle.dimOn", true)
    property bool idleOn: Cfg.get("idle.show", true)
    property bool lockOn: Cfg.get("lock.auto", Cfg.get("lock.after", 60) >= 0)
    property bool sleepOn: Cfg.get("idle.sleepOn", Cfg.get("idle.suspend", 1800) > 0)
    // minutes, from settings
    property real dim: Cfg.get("idle.dim", 120) / 60
    property real idle: Cfg.get("idle.timeout", 600) / 60
    property real lock: idle + Math.max(0, Cfg.get("lock.after", 60)) / 60
    property real sleep: Math.max(60, Cfg.get("idle.suspend", 1800)) / 60
    function on(k) { return k === "dim" ? dimOn : k === "idle" ? idleOn : k === "lock" ? lockOn : sleepOn }

    function fmt(m) { return m < 1 ? Math.round(m * 60) + " s" : (Math.round(m * 10) / 10) + " min" }
    function story() {
        const parts = [];
        if (dimOn) parts.push("the screen dims at " + fmt(dim));
        if (idleOn) parts.push("the idle screen comes up at " + fmt(idle));
        if (lockOn) parts.push(idleOn && lock <= idle + 0.01 ? "it locks right away" : "it locks at " + fmt(lock));
        if (sleepOn) parts.push("on battery it sleeps at " + fmt(sleep));
        if (!parts.length) return "Nothing happens when you step away.";
        const s = parts.length > 1 ? parts.slice(0, -1).join(", ") + " and " + parts[parts.length - 1] : parts[0];
        return "Without input, " + s + ".";
    }
    // keep the order dim ≤ idle ≤ lock ≤ sleep among the steps that are on, after `who` moved
    function settle(who) {
        const ord = ["dim", "idle", "lock", "sleep"].filter(k => on(k) || k === who), i = ord.indexOf(who);
        for (let j = i + 1; j < ord.length; j++) if (tl[ord[j]] < tl[ord[j - 1]]) tl[ord[j]] = tl[ord[j - 1]];
        for (let j = i - 1; j >= 0; j--) if (tl[ord[j]] > tl[ord[j + 1]]) tl[ord[j]] = Math.max(0.5, tl[ord[j + 1]]);
    }
    function save() {
        Cfg.set("idle.dim", Math.round(dim * 60));
        // without the idle screen, the lock time is counted from idle.timeout alone
        if (!idleOn && lockOn) idle = Math.min(idle, lock);
        Cfg.set("idle.timeout", Math.round(idle * 60));
        Cfg.set("lock.after", Math.max(0, Math.round((lock - idle) * 60)));
        Cfg.set("idle.suspend", Math.round(sleep * 60));
    }
    function setOn(k, v) {
        if (k === "dim") { dimOn = v; Cfg.set("idle.dimOn", v) }
        else if (k === "idle") { idleOn = v; Cfg.set("idle.show", v) }
        else if (k === "lock") { lockOn = v; Cfg.set("lock.auto", v) }
        else { sleepOn = v; Cfg.set("idle.sleepOn", v) }
        if (v) { settle(k); save() }
    }

    Txt { width: parent.width; wrapMode: Text.WordWrap; text: tl.story(); color: Theme.textPrimary; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }

    // the bands, from 0 to an hour
    Item {
        width: parent.width
        height: Theme.px(46)
        Rectangle {
            id: track
            anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: tl.labelW + Theme.s3; anchors.rightMargin: Theme.px(64) + Theme.s3; anchors.top: parent.top
            height: Theme.px(26); radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.2); clip: true
            readonly property var bands: {
                const steps = [["dim", "dimmed", Theme.secondary], ["idle", "idle screen", Theme.tertiary], ["lock", "locked", Theme.primary], ["sleep", "asleep", Theme.line]]
                    .filter(x => tl.on(x[0])).map(x => [x[1], tl[x[0]], x[2]]);
                const b = [["active", 0, steps.length ? steps[0][1] : tl.axis, Qt.rgba(1, 1, 1, 0.06)]];
                steps.forEach((x, i) => b.push([x[0], x[1], i + 1 < steps.length ? steps[i + 1][1] : tl.axis, x[2]]));
                return b.filter(x => x[2] > x[1]);
            }
            Repeater {
                model: track.bands
                Rectangle {
                    required property var modelData
                    x: track.width * Math.min(1, modelData[1] / tl.axis); width: track.width * (Math.min(tl.axis, modelData[2]) - Math.min(tl.axis, modelData[1])) / tl.axis; height: track.height
                    color: modelData[3]
                    Txt { x: Theme.px(6); width: parent.width - Theme.px(8); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: modelData[0]; color: Col.ink(modelData[3]); font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong }
                }
            }
        }
        Txt { anchors.verticalCenter: track.verticalCenter; width: tl.labelW; elide: Text.ElideRight; text: "minutes without input"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Repeater {
            model: [0, 5, 10, 15, 20, 30, 45, 60]
            Txt { required property int modelData; x: track.x + track.width * modelData / tl.axis - implicitWidth / 2; y: track.y + track.height + Theme.px(4); text: modelData; color: Theme.tick; font.pixelSize: Theme.fsMicro }
        }
    }
    // a lane per step: its switch, its name, the marker
    Repeater {
        model: [["dim", "Dim the screen", "sun-dim", Theme.secondary],
                ["idle", "Show the idle screen", "moon", Theme.tertiary],
                ["lock", "Lock", "lock-simple", Theme.primary],
                ["sleep", "Sleep on battery", "power", Theme.textMuted]]
        Item {
            id: lane
            required property var modelData
            readonly property string key: modelData[0]
            readonly property bool live: tl.on(key)
            readonly property real val: tl[key]
            width: tl.width
            height: Theme.px(42)
            Toggle { id: sw; on: lane.live; anchors.verticalCenter: parent.verticalCenter; onToggled: (o) => tl.setOn(lane.key, o) }
            Icon { id: li; anchors.left: sw.right; anchors.leftMargin: Theme.s2; name: lane.modelData[2]; size: Theme.px(16); color: lane.live ? lane.modelData[3] : Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
            Txt {
                anchors.left: li.right; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                width: tl.labelW - x; elide: Text.ElideRight
                text: lane.modelData[1]; color: lane.live ? Theme.textPrimary : Theme.textFaint; font.weight: Theme.wStrong
            }
            Item {
                id: lt
                anchors.left: parent.left; anchors.leftMargin: tl.labelW + Theme.s3; anchors.right: vtxt.left; anchors.rightMargin: Theme.s3
                height: parent.height
                opacity: lane.live ? 1 : 0.35
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.px(2); color: Theme.line }
                Rectangle { visible: lane.live; anchors.verticalCenter: parent.verticalCenter; width: parent.width * Math.min(1, lane.val / tl.axis); height: Theme.px(2); color: lane.modelData[3]; opacity: 0.6 }
                Rectangle {
                    visible: lane.live
                    x: lt.width * Math.min(1, Math.max(0, lane.val) / tl.axis) - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.px(22); height: width; radius: Theme.px(4)
                    color: lane.modelData[3]
                    border.width: dm.pressed || dm.containsMouse ? 2 : 0; border.color: Theme.textPrimary
                    Icon { anchors.centerIn: parent; name: lane.modelData[2]; size: Theme.px(12); color: Col.ink(lane.modelData[3]) }
                }
                MouseArea {
                    id: dm
                    anchors.fill: parent; enabled: lane.live; hoverEnabled: true; cursorShape: Qt.SizeHorCursor; preventStealing: true
                    function at(x) { return Math.max(0.5, Math.min(tl.axis, Math.round(x / width * tl.axis * 2) / 2)) }
                    onPressed: (m) => { tl[lane.key] = at(m.x); tl.settle(lane.key) }
                    onPositionChanged: (m) => { if (pressed) { tl[lane.key] = at(m.x); tl.settle(lane.key) } }
                    onReleased: tl.save()
                }
            }
            Txt { id: vtxt; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(64); horizontalAlignment: Text.AlignRight
                text: lane.live ? tl.fmt(lane.val) : "off"; color: lane.live ? Theme.textPrimary : Theme.textFaint; font.weight: Theme.wStrong }
        }
    }
}
