import QtQuick
import Shade
import ShadePrint

// What is missing before anything prints, and the one button that puts it in place (setup.py): the system
// part asks for the password, the apps part is this person's own. Also at the head of the Apps page.
Column {
    id: s
    property var app
    property bool busy: false
    property string trouble: ""
    readonly property var st: app.status || ({})
    readonly property bool done: !!(st.queue && st.portal && st.running)
    spacing: Theme.s3

    function run() {
        busy = true; trouble = "";
        const apps = () => Os.run(["python3", "-I", setupScript, "apps"], (code, out, err) => {
            s.busy = false;
            if (code !== 0) s.trouble = s.last(err);
            s.app.look(); Cups.refresh();
        });
        if (st.running && st.queue) { apps(); return }
        Os.run(["pkexec", "python3", "-I", setupScript, "system"], (code, out, err) => {
            if (code === 0) { apps(); return }
            s.busy = false;
            s.trouble = code === 126 || code === 127 ? "Setup was canceled. It requires an administrator password." : s.last(err);
            s.app.look();
        }, "", 900000);
    }
    function last(err) { const l = err.trim().split("\n"); return l[l.length - 1] || "Setup failed." }

    Txt { width: parent.width; wrapMode: Text.Wrap; text: s.st.installed ? "The print service is not running" : "Printing is not set up"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
    Txt { width: Math.min(parent.width, Theme.px(600)); wrapMode: Text.Wrap; lineHeight: 1.3; color: Theme.textBody; text: "Setup installs the print service and changes system settings. Your password is required." }
    Column {
        width: parent.width
        spacing: Theme.px(6)
        Repeater {
            model: [
                { on: s.st.installed === true, name: "Print service", what: "CUPS, printer drivers and USB support" },
                { on: s.st.running === true, name: "Printer discovery", what: "Detects printers on the network automatically" },
                { on: s.st.queue === true && s.st.portal === true, name: "System print dialog", what: "All apps print through this dialog" }
            ]
            delegate: SRow {
                required property var modelData
                icon: modelData.on ? "check-circle" : "circle-dashed"
                iconColor: modelData.on ? Theme.green : Theme.textMuted
                text: modelData.name
                sub: modelData.what
            }
        }
    }
    Note { visible: s.trouble.length > 0; icon: "warning-circle"; tint: Theme.red; text: s.trouble }
    Row {
        spacing: Theme.s3
        Button { kind: "primary"; icon: "wrench"; text: s.busy ? "setting up…" : "set up printing"; enabled: !s.busy && s.app.status !== null; onClicked: s.run() }
        Txt { visible: s.busy; anchors.verticalCenter: parent.verticalCenter; text: "This can take a minute"; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
    }
}
