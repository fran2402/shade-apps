import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The command an output comes to, and what the program said when it ran.
PanelPage {
    id: g
    required property var app
    readonly property var o: app.out
    readonly property bool ff: o !== null && R.isFf(o.p)
    readonly property var cmd: {
        if (!o || !app.job) return [];
        const f = app.folderFor(app.job, o) + "/" + app.nameFor(app.job, o) + "." + R.ext(o.p);
        return ff ? ["ffmpeg"].concat(R.ffmpeg(app.job.src, o, f)) : ["HandBrakeCLI"].concat(R.handBrake(app.job.src, o, f, "preset.json"));
    }
    readonly property string line: cmd.map(a => /^[\w@%+=:,.\/-]+$/.test(a) ? a : "'" + String(a).replace(/'/g, "'\\''") + "'").join(" ")
    property string said
    function read() { const t = o ? Os.read(app.logFor(o.id), 2 << 20) : ""; said = t.length > 24000 ? "…\n" + t.slice(-24000) : t }
    onOChanged: read()
    Component.onCompleted: read()
    Timer { interval: 1500; repeat: true; running: g.app.locked; onTriggered: g.read() }
    component Paper: Rectangle {
        property alias text: t.text
        width: parent ? parent.width : 0; height: t.height + 2 * Theme.s2
        radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.25)
        TextEdit { id: t; x: Theme.s2; y: Theme.s2; width: parent.width - 2 * x; readOnly: true; selectByMouse: true; wrapMode: TextEdit.WrapAnywhere; textFormat: TextEdit.PlainText; color: Theme.textBody; selectionColor: Theme.primary; selectedTextColor: Theme.primaryInk; font.family: Theme.font; font.styleName: ""; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
    }
    Part {
        icon: "terminal-window"; text: "command"
        tools: SmallButton { icon: "copy"; tip: "copy command"; onClicked: { Os.copy(g.line); g.app.say("command copied", "done") } }
        Paper { text: g.line }
        Txt { visible: !g.ff; width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: "The video settings are in the preset file. Export it to use the command elsewhere." }
        Button { visible: !g.ff; compact: true; icon: "export"; text: "export preset file…"; onClicked: { const s = R.forHandBrake(g.app.job.src, g.o); g.app.choose("save", ["--title", "export preset file", "--accept", "save", "--name", "preset.json"], (l) => g.app.say(Os.writeJson(l[0], s) ? "preset file exported" : "Could not write the file", "done")) } }
    }
    Part {
        icon: "list-bullets"; text: "log"
        tools: SmallButton { visible: g.said.length > 0; icon: "copy"; tip: "copy log"; onClicked: { Os.copy(g.said); g.app.say("log copied", "done") } }
        Txt { visible: !g.said.length; text: "Not encoded yet"; color: Theme.textMuted }
        Paper { visible: g.said.length > 0; text: g.said }
    }
}
