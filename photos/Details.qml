import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadePhotos

// What the file and the camera say: size, when, which camera and lens, the exposure, where
// (the map opens in the browser), the folder, and whether it was edited (the original kept).
Item {
    id: dt
    required property var app
    required property var editor
    property var exif: ({})
    property var file: ({})
    property var dims: ({})
    property string backup: ""
    readonly property string path: app.current

    function reload() {
        exif = {};
        file = path.length ? Os.info(path) : {};
        dims = path.length ? editor.imageSize(path) : {};
        backup = path.length ? editor.backupOf(path) : "";
        if (!path.length || !Os.has("exiftool")) return;
        const want = path;
        Os.run(["exiftool", "-j", "-Make", "-Model", "-LensModel", "-FNumber", "-ExposureTime", "-ISO", "-FocalLength",
                "-FocalLengthIn35mmFormat", "-DateTimeOriginal", "-CreateDate", "-GPSLatitude#", "-GPSLongitude#",
                "-Software", "-Flash", "-ImageDescription", want],
               function (code, out) {
                   if (want !== dt.path) return;
                   try { dt.exif = JSON.parse(out)[0] || {}; } catch (e) { dt.exif = {}; }
               });
    }
    onPathChanged: reload()
    Component.onCompleted: reload()

    function bytes(n) {
        if (!n) return "";
        const u = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (n >= 1024 && i < 3) { n /= 1024; i++; }
        return (i ? n.toFixed(n < 10 ? 1 : 0) : n) + " " + u[i];
    }
    function when() {
        const s = String(exif.DateTimeOriginal || exif.CreateDate || "");
        const m = s.match(/^(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d)/);
        const d = m ? new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]) : (file.modified ? new Date(file.modified) : null);
        return d ? Qt.formatDateTime(d, "ddd d MMM yyyy · HH:mm") + (m ? "" : " (file)") : "";
    }
    readonly property var rows: {
        const r = [];
        if (!path.length) return r;
        r.push(["size", (dims.width ? dims.width + " × " + dims.height : "") + (file.size ? " · " + bytes(file.size) : ""), "frame-corners"]);
        const w = when();
        if (w) r.push(["taken", w, "calendar-blank"]);
        const cam = [exif.Make, exif.Model].filter(x => x).join(" ").replace(/^(\w+) \1 /i, "$1 ");
        if (cam) r.push(["camera", cam + (exif.LensModel ? " · " + exif.LensModel : ""), "camera"]);
        const ex = [exif.FNumber ? "f/" + exif.FNumber : "", exif.ExposureTime ? exif.ExposureTime + " s" : "", exif.ISO ? "ISO " + exif.ISO : "",
                    exif.FocalLengthIn35mmFormat ? exif.FocalLengthIn35mmFormat + " (35 mm)" : exif.FocalLength || ""].filter(x => x.length);
        if (ex.length) r.push(["exposure", ex.join(" · "), "aperture"]);
        if (exif.GPSLatitude !== undefined && exif.GPSLongitude !== undefined)
            r.push(["place", Number(exif.GPSLatitude).toFixed(4) + ", " + Number(exif.GPSLongitude).toFixed(4), "map-pin", "map"]);
        r.push(["folder", app.dirName(path), "folder-simple", "folder"]);
        r.push(["kind", (file.suffix || "").toUpperCase() + (exif.Software ? " · " + exif.Software : ""), "file-image"]);
        if (exif.ImageDescription && String(exif.ImageDescription).trim().length) r.push(["note", String(exif.ImageDescription).trim(), "note"]);
        return r;
    }

    Flickable {
        anchors.fill: parent
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        Column {
            id: col
            width: parent.width - Theme.px(6)
            spacing: Theme.s2

            Section { width: parent.width; icon: "info"; text: "details"; context: Os.has("exiftool") ? "" : "install exiftool for the camera's details" }
            Repeater {
                model: dt.rows
                delegate: Rectangle {
                    required property var modelData
                    width: col.width
                    height: Math.max(Theme.px(40), val.implicitHeight + Theme.s2 * 2)
                    radius: Theme.rControl
                    color: rm.containsMouse && modelData[3] ? Theme.hoverBg : Theme.inner
                    Icon { id: ric; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: modelData[2]; size: Theme.px(14); color: Theme.textMuted }
                    Text {
                        id: key
                        anchors.left: ric.right; anchors.leftMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.px(70)
                        text: modelData[0].toUpperCase()
                        color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 0.5
                    }
                    Text {
                        id: val
                        anchors.left: key.right; anchors.right: go.left; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData[1]
                        wrapMode: Text.Wrap
                        color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong
                    }
                    Icon { id: go; anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter
                        visible: !!modelData[3]; name: "arrow-square-out"; size: Theme.px(13); color: Theme.textFaint }
                    MouseArea {
                        id: rm
                        anchors.fill: parent
                        enabled: !!modelData[3]
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData[3] === "map")
                                Os.openUrl("https://www.openstreetmap.org/?mlat=" + dt.exif.GPSLatitude + "&mlon=" + dt.exif.GPSLongitude + "#map=15/" + dt.exif.GPSLatitude + "/" + dt.exif.GPSLongitude);
                            else if (!Os.detach(["shade-files", dt.path])) Os.openUrl(dt.app.folder);
                        }
                    }
                }
            }

            Item { width: 1; height: Theme.s2 }
            Section { width: parent.width; icon: "sliders-horizontal"; text: "edited"; context: dt.backup.length ? "original kept" : "" }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: dt.backup.length ? "Saved with edits from shade photos. The picture as it came is kept aside and can come back."
                                       : "No. Edit (E) to crop, turn and adjust it; saving keeps the original aside."
                color: Theme.textBody; font.family: Theme.font; font.pixelSize: Theme.fsSmall
            }
            Row {
                spacing: Theme.s2
                Button { kind: "outline"; icon: "sliders-horizontal"; text: "edit"; onClicked: dt.app.mode = "edit" }
                Button {
                    visible: dt.backup.length > 0
                    icon: "clock-counter-clockwise"; text: "bring back the original"
                    onClicked: { if (dt.editor.restore(dt.path)) { dt.app.notify("the original is back", "done"); dt.reload() } }
                }
            }
        }
    }
}
