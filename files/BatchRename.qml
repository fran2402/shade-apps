import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Several names at once: replace text, add text, or a name with a number. The list shows every
// result; two that would be the same are marked, and then nothing can be renamed.
Popup {
    id: box
    property var paths: []
    property string error
    readonly property var modes: ["Replace text", "Add text", "Numbering"]
    property int mode: 0
    signal renamed()
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Theme.px(560)
    modal: true
    function ask(p) {
        paths = p; error = "";
        findF.text = ""; replF.text = ""; beforeF.text = ""; afterF.text = "";
        baseF.text = p[0].split("/").pop().replace(/\.[^.]+$/, "").replace(/\d+$/, "");
        startF.text = "1"; digitsF.text = String(Math.max(1, String(p.length).length));
        open();
        (mode === 0 ? findF : mode === 1 ? beforeF : baseF).input.forceActiveFocus();
    }
    // "report.tar.gz" → ["report.tar", ".gz"]; a folder or a dotfile has no ending
    function parts(name, dir) {
        const dot = name.lastIndexOf(".");
        return !dir && dot > 0 ? [name.slice(0, dot), name.slice(dot)] : [name, ""];
    }
    readonly property string badPattern: {
        if (mode !== 0 || !regex.on) return "";
        try { new RegExp(findF.text); return "" } catch (e) { return "The regular expression is not valid" }
    }
    readonly property var names: {
        const out = [];
        let n = parseInt(startF.text) || 0;
        for (const p of paths) {
            const old = p.split("/").pop();
            const [stem, ext] = parts(old, Fmt.isDir(p));
            let to = old;
            if (mode === 0) {
                if (findF.text.length && !badPattern.length) {
                    const re = new RegExp(regex.on ? findF.text : findF.text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), caseOf.on ? "g" : "gi");
                    to = stem.replace(re, regex.on ? replF.text : () => replF.text) + ext;
                }
            } else if (mode === 1) {
                to = beforeF.text + stem + afterF.text + ext;
            } else {
                to = baseF.text + String(n++).padStart(Math.min(9, parseInt(digitsF.text) || 1), "0") + ext;
            }
            out.push(to);
        }
        return out;
    }
    readonly property var clashes: {
        const seen = {}, bad = {};
        paths.forEach((p, i) => { const full = p.slice(0, p.lastIndexOf("/") + 1) + names[i]; if (seen[full] !== undefined) { bad[i] = true; bad[seen[full]] = true } seen[full] = i });
        return bad;
    }
    readonly property int changed: paths.filter((p, i) => names[i] !== p.split("/").pop()).length
    readonly property bool ok: changed > 0 && !Object.keys(clashes).length && names.every(n => n.length && !n.includes("/"))
    function commit() {
        if (!ok) return;
        const e = Ops.renameMany(paths, paths.map((p, i) => p.slice(0, p.lastIndexOf("/") + 1) + names[i]));
        if (e.length) error = e; else close();
    }

    component Opt: Row {
        property alias on: t.on
        property string text
        spacing: Theme.s2
        height: Theme.controlSm
        Toggle { id: t }
        Txt { anchors.verticalCenter: parent.verticalCenter; text: parent.text; color: Theme.textBody }
    }
    contentItem: Column {
        spacing: Theme.s3
        Section { width: parent.width; text: "Rename " + box.paths.length + " items" }
        Seg { width: parent.width; fill: true; height: Theme.controlSm; model: box.modes.map(t => ({ text: t })); currentIndex: box.mode; onActivated: (i) => box.mode = i }
        Row {
            visible: box.mode === 0
            width: parent.width
            spacing: Theme.s2
            Field { id: findF; width: (parent.width - Theme.s2) / 2; placeholder: "Find"; onAccepted: box.commit(); onEscaped: box.close() }
            Field { id: replF; width: (parent.width - Theme.s2) / 2; placeholder: "Replace with"; onAccepted: box.commit(); onEscaped: box.close() }
        }
        Row {
            visible: box.mode === 0
            spacing: Theme.s4
            Opt { id: caseOf; text: "Match case" }
            Opt { id: regex; text: "Regular expression" }
        }
        Row {
            visible: box.mode === 1
            width: parent.width
            spacing: Theme.s2
            Field { id: beforeF; width: (parent.width - Theme.s2) / 2; placeholder: "Before name"; onAccepted: box.commit(); onEscaped: box.close() }
            Field { id: afterF; width: (parent.width - Theme.s2) / 2; placeholder: "After name"; onAccepted: box.commit(); onEscaped: box.close() }
        }
        Row {
            visible: box.mode === 2
            width: parent.width
            spacing: Theme.s2
            Field { id: baseF; width: parent.width - Theme.px(260) - Theme.s2 * 4; placeholder: "Name"; onAccepted: box.commit(); onEscaped: box.close() }
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Start at"; color: Theme.textMuted }
            Field { id: startF; width: Theme.px(70); input.validator: IntValidator { bottom: 0; top: 999999 } onAccepted: box.commit(); onEscaped: box.close() }
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Digits"; color: Theme.textMuted }
            Field { id: digitsF; width: Theme.px(50); input.validator: IntValidator { bottom: 1; top: 9 } onAccepted: box.commit(); onEscaped: box.close() }
        }
        Rectangle {
            width: parent.width
            height: Math.min(Theme.px(260), list.contentHeight + Theme.s2 * 2)
            radius: Theme.rControl
            color: Theme.inner
            ListView {
                id: list
                anchors.fill: parent
                anchors.margins: Theme.s2
                clip: true
                model: box.visible ? box.paths : []
                boundsBehavior: Flickable.StopAtBounds
                C.ScrollBar.vertical: Scroll {}
                SmoothScroll { flickable: list }
                delegate: Item {
                    required property string modelData
                    required property int index
                    readonly property string old: modelData.split("/").pop()
                    readonly property string to: box.names[index] || ""
                    width: list.width - Theme.s3
                    height: Theme.px(24)
                    Txt { id: a; width: parent.width * 0.46; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: old; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                    Icon { anchors.left: a.right; anchors.leftMargin: Theme.px(6); anchors.verticalCenter: parent.verticalCenter; name: "arrow-right"; size: Theme.px(11); color: Theme.textFaint }
                    Txt {
                        anchors.right: parent.right
                        width: parent.width * 0.46
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideMiddle
                        textFormat: Text.PlainText
                        text: to
                        color: box.clashes[index] ? Theme.red : to !== old ? Theme.textPrimary : Theme.textFaint
                        font.pixelSize: Theme.fsSmall
                    }
                }
            }
        }
        Txt {
            visible: text.length > 0
            width: parent.width
            wrapMode: Text.Wrap
            text: box.error.length ? box.error : box.badPattern.length ? box.badPattern : Object.keys(box.clashes).length ? "Two or more items would have the same name" : ""
            color: Theme.red
            font.pixelSize: Theme.fsCaption
        }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            Button { compact: true; text: "cancel"; onClicked: box.close() }
            Button { compact: true; kind: "primary"; text: "rename"; enabled: box.ok; onClicked: box.commit() }
        }
    }
}
