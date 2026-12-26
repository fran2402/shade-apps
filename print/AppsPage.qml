import QtQuick
import Shade
import ShadePrint

// Which apps print through this dialog, and turning that on or off.
Column {
    id: a
    property var app
    readonly property var st: app.status || ({})
    readonly property bool on: st.portal === true
    property bool busy: false
    spacing: Theme.px(22)

    function apply(what) {
        busy = true;
        Os.run(["python3", "-I", setupScript, what], (code, out, err) => {
            a.busy = false;
            a.app.look();
            if (code !== 0) a.app.say("The change could not be applied: " + err.trim().split("\n").pop(), "warn");
            else a.app.say(what === "undo" ? "System print dialog turned off" : "System print dialog turned on. Restart open apps to apply it", "done");
        });
    }

    Setup { visible: a.app.status !== null && !(a.st.running && a.st.queue); width: parent.width; app: a.app }

    Column {
        visible: a.st.running === true && a.st.queue === true
        width: parent.width
        spacing: Theme.s3
        Txt { width: parent.width; text: "System print dialog"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
        SRow {
            icon: "printer"
            text: "Use for all apps"
            sub: a.on ? "All apps print through this dialog" : "Apps use their own print dialogs"
            Flip { enabled: !a.busy; name: "Use for all apps"; value: a.on; onFlipped: (v) => a.apply(v ? "apps" : "undo") }
        }
        Note { visible: a.on && !(a.st.gtk && (a.st.browsers || []).every(b => b.on)); icon: "info"; tint: Theme.orange; text: "Some recently installed apps are not set up yet." }
        Button { visible: a.on && !(a.st.gtk && (a.st.browsers || []).every(b => b.on)); icon: "arrows-clockwise"; text: "set up apps"; enabled: !a.busy; onClicked: a.apply("apps") }
    }
    Group {
        visible: a.st.running === true && a.st.queue === true
        width: parent.width
        icon: "squares-four"
        text: "App support"
        Repeater {
            model: [
                { name: "Chromium, Electron and Flatpak apps", what: "VS Code, Obsidian and others", on: a.st.portal === true },
                { name: "GTK apps", what: "Zathura and others. Takes effect at the next login", on: a.st.portal === true && a.st.gtk === true }
            ].concat((a.st.browsers || []).map(b => ({ name: b.name, what: "Replaces the built-in preview. Takes effect after a restart of the app", on: b.on })))
             .concat([{ name: "All other apps", what: "In the app's own dialog, select the default printer, “Shade print dialog”", on: a.st.queue === true && a.st["default"] === true }])
            delegate: SRow {
                required property var modelData
                icon: modelData.on ? "check-circle" : "minus-circle"
                iconColor: modelData.on ? Theme.green : Theme.textFaint
                text: modelData.name
                sub: modelData.what
            }
        }
    }
}
