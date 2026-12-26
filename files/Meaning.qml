import QtQuick
import Shade

// Search by meaning (local AI, Settings → Local AI → Files): what the files under this folder are
// about, closest first, from the shared index (shade-ai search: a folder it hasn't read yet is
// read first, only what changed since). Each match: its name and folder, the passage that matched,
// how close it is. A click shows it in its folder, a double click opens it.
Rectangle {
    id: mp
    property string under: ""
    property string query: ""
    property var results: []
    property bool busy: false
    property string error: ""
    property real seconds: 0
    property int sel: -1
    signal reveal(string path)
    signal open(string path)

    function run(q) {
        query = q.trim();
        if (!query.length) { results = []; error = ""; return; }
        busy = true; error = ""; sel = -1;
        const asked = query;
        Os.run(["shade-ai", "search", "--under", under, "-k", "8", query], function (code, out, err) {
            if (asked !== mp.query) return;              // a newer question went out
            mp.busy = false;
            const lines = out.trim().split("\n");
            let o = null;
            try { o = JSON.parse(lines[lines.length - 1]); } catch (e) {}
            if (!o || o.type === "error") { mp.error = o ? o.message : (err.trim().split("\n").pop() || "The search failed. Check Local AI in Settings."); mp.results = []; return; }
            mp.results = (o.results || []).filter(r => r.score > 0.35);
            mp.seconds = o.seconds || 0;
        }, "", 600000);
    }
    // "~/Documents/thesis/papers · page 3" under ~/Documents/thesis → "papers · page 3"
    function rel(sub) {
        const base = under.replace(Os.home, "~");
        let t = sub.startsWith(base) ? sub.slice(base.length).replace(/^\//, "") : sub;
        return t.replace(/^ · /, "") || "This folder";
    }
    function icon(r) { return /\.pdf$/i.test(r.uri) ? "file-pdf" : /\.(png|jpe?g|svg)$/i.test(r.uri) ? "file-image" : /\.(py|cpp|c|h|js|ts|qml|rs|go)$/i.test(r.uri) ? "file-code" : "file-text" }

    implicitHeight: col.implicitHeight + Theme.px(16)
    radius: Theme.rounding
    color: Theme.aiFill
    border.width: 1
    border.color: Theme.aiCardEdge

    Column {
        id: col
        x: Theme.px(10); y: Theme.px(8)
        width: mp.width - Theme.px(20)
        spacing: Theme.px(4)
        Item {
            width: parent.width; height: Theme.px(22)
            Row {
                spacing: Theme.px(8); anchors.verticalCenter: parent.verticalCenter
                AiMark { size: Theme.px(13); anchors.verticalCenter: parent.verticalCenter }
                Txt { text: mp.busy ? "SEARCHING CONTENTS" : mp.results.length + (mp.results.length === 1 ? " RESULT" : " RESULTS")
                      color: Theme.ai; font.pixelSize: Theme.fs(11); font.weight: Theme.wStrong; font.letterSpacing: Theme.fs(11) * 0.14; anchors.verticalCenter: parent.verticalCenter }
            }
            Row {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.px(5)
                Icon { name: "lock-simple"; size: Theme.px(11); color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                Txt { text: Fmt.label(mp.under) + (mp.busy ? "" : " · " + mp.seconds.toFixed(1) + " s") + " · Local"
                      color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
            }
        }
        AiThinking { visible: mp.busy; width: parent.width; text: "Indexing " + Fmt.label(mp.under) + ". The first search takes longer."; stoppable: false }
        Txt { visible: !!mp.error && !mp.busy; width: parent.width; wrapMode: Text.Wrap; text: mp.error; color: Theme.orange; font.pixelSize: Theme.fsSmall }
        Txt { visible: !mp.busy && !mp.error && !mp.results.length && mp.query.length > 0; text: "No results"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: mp.busy ? [] : mp.results
            delegate: Rectangle {
                id: hit
                required property var modelData
                required property int index
                width: col.width
                height: Theme.px(48)
                radius: Theme.rControl
                color: mp.sel === index ? Theme.selBg : hm.containsMouse ? Theme.hoverBg : Theme.inner
                Icon { id: hi; x: Theme.px(10); anchors.verticalCenter: parent.verticalCenter; name: mp.icon(hit.modelData); size: Theme.px(16)
                       color: /\.pdf$/i.test(hit.modelData.uri) ? Theme.red : Theme.textMuted }
                Column {
                    anchors.left: hi.right; anchors.leftMargin: Theme.px(10)
                    anchors.right: score.left; anchors.rightMargin: Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(2)
                    Row {
                        width: parent.width; spacing: Theme.px(8)
                        Txt { id: hn; text: hit.modelData.title; font.weight: Theme.wStrong; textFormat: Text.PlainText
                              width: Math.min(implicitWidth, parent.width * 0.6); elide: Text.ElideMiddle }
                        Txt { anchors.baseline: hn.baseline; width: parent.width - hn.width - Theme.px(8); elide: Text.ElideLeft; textFormat: Text.PlainText
                              text: mp.rel(hit.modelData.sub)
                              color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                    }
                    Txt { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: hit.modelData.snippet; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                }
                Row {
                    id: score
                    anchors.right: parent.right; anchors.rightMargin: Theme.px(10); anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(8)
                    Meter { width: Theme.px(70); height: Theme.px(4); fill: Theme.ai; frac: (hit.modelData.score - 0.35) / 0.45; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: hit.modelData.score.toFixed(2); color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { mp.sel = hit.index; mp.reveal(hit.modelData.uri) }
                    onDoubleClicked: mp.open(hit.modelData.uri) }
            }
        }
    }
}
