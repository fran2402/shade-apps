import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// Copying or moving to a folder where a name is taken: skip, keep both, replace, or merge two folders,
// for one item or all that are left. Nothing starts before the last answer; what is replaced goes to
// the trash.
Popup {
    id: box
    property var paths: []
    property string dest
    property bool move: false
    property var left: []                  // Ops.conflicts()
    property var policy: ({})
    readonly property var now: left.length ? left[0] : ({ there: {} })
    readonly property bool merge: !!now.canMerge
    parent: C.Overlay.overlay
    anchors.centerIn: parent
    width: Theme.px(480)
    modal: true
    closePolicy: C.Popup.CloseOnEscape

    function begin(p, d, m) {
        const taken = Ops.conflicts(p, d);
        if (!taken.length) { m ? Ops.move(p, d) : Ops.copy(p, d); return; }
        paths = p; dest = d; move = m; policy = ({}); left = taken;
        all.on = false;
        open();
    }
    // how: "skip" "keep" "replace" (two folders: merged)
    function answer(how) {
        const these = all.on ? left : [now];
        for (const c of these) policy[c.path] = how === "replace" && c.canMerge ? "merge" : how;
        left = all.on ? [] : left.slice(1);
        if (left.length) return;
        close();
        move ? Ops.move(paths, dest, policy) : Ops.copy(paths, dest, policy);
    }

    component Side: Rectangle {
        property string label
        property var facts: ({})
        width: (parent.width - Theme.s2) / 2
        height: facts_.implicitHeight + Theme.s3 * 2
        radius: Theme.rounding
        color: Theme.inner
        Column {
            id: facts_
            x: Theme.s3; y: Theme.s3
            width: parent.width - Theme.s3 * 2
            spacing: Theme.px(3)
            Txt { text: parent.parent.label.toUpperCase(); color: Theme.textFaint; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: Theme.fsCaption * 0.14 }
            Txt { text: parent.parent.facts.isDir ? "Folder" : Fmt.size(parent.parent.facts.size || 0); font.weight: Theme.wStrong }
            Txt { width: parent.width; elide: Text.ElideRight; text: Theme.cap(Fmt.whenLong(parent.parent.facts.modified)); color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        }
    }
    contentItem: Column {
        spacing: Theme.s3
        Section { width: parent.width; icon: "warning-circle"; text: box.merge ? "Folder already exists" : "Item already exists"; context: box.left.length > 1 ? box.left.length + " conflicts" : "" }
        Txt {
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: "“" + (box.now.name || "") + "” already exists in " + Fmt.label(box.dest) + "."
                + (box.merge ? " Merging replaces files that have the same name." : "")
            color: Theme.textBody
        }
        Row {
            width: parent.width
            spacing: Theme.s2
            Side { label: "Existing"; facts: box.now.there || ({}) }
            Side { label: box.move ? "Moving" : "Copying"; facts: box.now }
        }
        Item {
            visible: box.left.length > 1
            width: parent.width
            height: Theme.controlSm
            Txt { anchors.verticalCenter: parent.verticalCenter; text: "Apply to all remaining items"; color: Theme.textBody }
            Toggle { id: all; anchors.right: parent.right }
        }
        Txt { width: parent.width; wrapMode: Text.Wrap; text: "Replaced files are moved to the Trash."; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        Row {
            anchors.right: parent.right
            spacing: Theme.px(6)
            Button { compact: true; text: "cancel"; onClicked: box.close() }
            Button { compact: true; text: "skip"; onClicked: box.answer("skip") }
            Button { compact: true; text: "keep both"; onClicked: box.answer("keep") }
            Button { compact: true; kind: "primary"; text: box.merge ? "merge" : "replace"; onClicked: box.answer("replace") }
        }
    }
}
