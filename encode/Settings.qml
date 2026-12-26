import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The settings of the chosen output, a page for each kind of them.
Rectangle {
    id: s
    required property var app
    readonly property bool ff: app.out !== null && R.isFf(app.out.p)
    readonly property var pages: [["format", "file-video", "format"], ["video", "film-strip", "video"], ["picture", "crop", "size and crop"], ["filters", "magic-wand", "filters"], ["audio", "waveform", "audio"], ["subtitles", "subtitles", "subtitles"], ["chapters", "bookmark-simple", "chapters"], ["log", "list-bullets", "command and log"]]
    readonly property var usable: ff ? ["format", "log"] : pages.map(p => p[0])
    readonly property string page: usable.indexOf(app.page) >= 0 ? app.page : "format"
    radius: Theme.rounding; color: Qt.rgba(0, 0, 0, 0.2); border.width: 1; border.color: Theme.hair
    Column {
        id: rail
        anchors.right: parent.right; y: Theme.s2
        width: Theme.px(46); spacing: Theme.px(2)
        Repeater { model: s.pages; delegate: RailButton { required property var modelData; atRight: true; icon: modelData[1]; tip: modelData[2]; enabled: s.usable.indexOf(modelData[0]) >= 0; on: s.page === modelData[0]; onClicked: s.app.page = modelData[0] } }
    }
    Column {
        id: head
        visible: s.app.out !== null
        x: Theme.s3; y: Theme.s3; width: rail.x - x - Theme.s2
        spacing: Theme.px(2)
        Item {
            width: parent.width; height: Theme.px(24)
            Txt { width: parent.width - (keep.visible ? keep.width + Theme.s2 : 0); elide: Text.ElideRight; text: s.app.out ? s.app.out.preset : ""; textFormat: Text.PlainText; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
            SmallButton { id: keep; visible: s.app.out !== null && s.app.out.changed === true; anchors.right: parent.right; icon: "floppy-disk"; tip: "save as preset (Ctrl+S)"; onClicked: s.app.saveAs() }
        }
        Txt { width: parent.width; elide: Text.ElideRight; text: s.app.out ? (s.app.locked ? "Encoding: settings are locked" : R.says(s.app.out.p)) : ""; color: Theme.textMuted; font.pixelSize: Theme.fsCaption }
    }
    Loader {
        x: 0; y: head.y + head.height; width: rail.x; height: parent.height - y
        active: s.app.out !== null
        enabled: !s.app.locked || s.page === "log"
        opacity: enabled ? 1 : 0.6
        sourceComponent: ({ format: format, video: video, picture: picture, filters: filters, audio: audio, subtitles: subtitles, chapters: chapters, log: log })[s.page]
    }
    Txt { visible: s.app.out === null; anchors.verticalCenter: parent.verticalCenter; x: Theme.s4; width: rail.x - 2 * x; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: "Add a video to change its settings"; color: Theme.textMuted }
    Component { id: format; FormatPage { app: s.app } }
    Component { id: video; VideoPage { app: s.app } }
    Component { id: picture; PicturePage { app: s.app } }
    Component { id: filters; FiltersPage { app: s.app } }
    Component { id: audio; AudioPage { app: s.app } }
    Component { id: subtitles; SubtitlePage { app: s.app } }
    Component { id: chapters; ChaptersPage { app: s.app } }
    Component { id: log; LogPage { app: s.app } }
}
