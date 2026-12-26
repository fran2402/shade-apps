import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadePrint

// Printers: the ones there are on the left, the chosen one on the right with what it is doing and how it
// prints; adding one, and which apps print through shade, are pages too.
Window {
    id: win
    width: Store.number("width", 1080)
    height: Store.number("height", 760)
    minimumWidth: Theme.px(420)
    minimumHeight: Theme.px(400)
    visible: true
    color: Theme.windowTint
    title: page === "add" ? "Add a printer" : page === "apps" ? "Apps — printers" : printer ? Say.name(printer) : "Printers"
    onClosing: { Store.setValue("width", width); Store.setValue("height", height) }

    // a printer's name, "add", "apps", or "" (none yet)
    property string page: ""
    readonly property var printer: Cups.printers.find(p => p["printer-name"] === page) || null
    property string favorite: ""
    property bool showSide: true
    property var status: null                   // setup.py status, or null until it has answered

    function go(p) { page = p; if (!roomy) showSide = false }
    function say(m, kind) { toast.show(m, kind) }
    // an answer of Cups: says what went wrong, or `done`
    function told(done) { return (e) => { if (e.length) say(e, "warn"); else if (done) say(done, "done") } }
    function look() { Os.run(["python3", "-I", setupScript, "status"], (code, out) => { try { win.status = JSON.parse(out) } catch (e) { win.status = {} } }) }
    function home() {
        favorite = Say.favorite(Cups.printers);
        if (page === "add" || page === "apps" || printer) return;
        page = favorite;
    }
    function favor(name) { Store.setValue("printer", name); favorite = Say.favorite(Cups.printers) }
    readonly property bool needed: Cups.ready && !Cups.running

    Component.onCompleted: { Cups.watching = true; look() }
    Connections { target: Cups; function onChanged() { win.home() } }

    AppKeys { anchors.fill: parent }
    Shortcut { sequences: Keymap.create; enabled: !win.needed; onActivated: win.go("add") }
    Shortcut { sequences: Keymap.sidebar; onActivated: win.showSide = !win.showSide }
    Shortcut { sequences: Keymap.reload; onActivated: { Cups.refresh(); win.look(); if (win.page === "add") Cups.search() } }
    Shortcut { sequences: Keymap.back; onActivated: { if (win.page === "add" || win.page === "apps") { win.page = ""; win.home() } } }
    Shortcut { sequences: Keymap.nextView; onActivated: win.step(1) }
    Shortcut { sequences: Keymap.previousView; onActivated: win.step(-1) }
    function step(d) {
        const l = Cups.printers.map(p => p["printer-name"]).concat(["apps"]);
        go(l[(Math.max(0, l.indexOf(page)) + d + l.length) % l.length]);
    }

    readonly property bool roomy: width >= Theme.px(740)
    onRoomyChanged: showSide = roomy
    Toast { id: toast; parent: area }

    // ── the printers
    Item {
        id: side
        visible: win.showSide
        width: win.roomy ? Theme.px(264) : win.width
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        Txt { id: heading; x: Theme.padX + Theme.px(4); y: Theme.px(20); text: "Printers"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
        IconButton { anchors.verticalCenter: heading.verticalCenter; anchors.right: parent.right; anchors.rightMargin: Theme.s3; compact: true; icon: "plus"; enabled: !win.needed; checked: win.page === "add"; tip: "add a printer (Ctrl+N)"; onClicked: win.go("add") }
        ListView {
            id: list
            anchors { left: parent.left; right: parent.right; top: heading.bottom; bottom: appsRow.top; leftMargin: Theme.s3; rightMargin: Theme.s3; topMargin: Theme.s3; bottomMargin: Theme.s2 }
            clip: true
            spacing: Theme.px(4)
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            // by name, not the lists themselves: those are new every time a printer says something
            model: Cups.printers.map(p => p["printer-name"])
            delegate: Rectangle {
                id: row
                required property string modelData
                readonly property var it: Cups.printers.find(p => p["printer-name"] === modelData) || null
                readonly property var st: it ? Say.state(it) : ({ text: "", tone: "ok", notes: [] })
                readonly property bool here: win.page === modelData
                width: list.width
                height: Theme.px(56)
                radius: Theme.rControl
                color: here ? Theme.selBg : ma.containsMouse ? Theme.hoverBg : Theme.inner
                border.width: here ? Theme.selOutline : 0
                border.color: Theme.primary
                Icon { id: pic; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "printer"; weight: "duotone"; size: Theme.px(22); color: row.here ? Theme.primary : Theme.textMuted }
                Column {
                    anchors { left: pic.right; right: mark.left; leftMargin: Theme.s3; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                    spacing: Theme.px(3)
                    Txt { width: parent.width; elide: Text.ElideRight; text: Say.name(row.it); font.weight: row.here ? Theme.wStrong : Theme.wBody }
                    Row {
                        spacing: Theme.px(6)
                        Rectangle { width: Theme.px(7); height: width; radius: Theme.px(2); anchors.verticalCenter: parent.verticalCenter; color: Say.tone(row.st.tone) }
                        Txt { text: row.st.notes.length && row.st.tone === "warn" ? row.st.notes[0] : row.st.text; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; elide: Text.ElideRight; width: Math.min(implicitWidth, list.width - Theme.px(100)) }
                    }
                }
                Icon { id: mark; anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "star"; weight: "fill"; size: Theme.px(13); color: Theme.primary; opacity: win.favorite === row.modelData ? 1 : 0 }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.go(row.modelData) }
                KeyStop { role: Accessible.Button; name: Say.name(row.it); value: row.st.text; onGo: win.go(row.modelData) }
            }
        }
        Txt {
            visible: Cups.ready && Cups.running && !Cups.printers.length
            x: Theme.padX + Theme.px(4); y: list.y + Theme.px(4); width: parent.width - 2 * x
            wrapMode: Text.Wrap; color: Theme.textMuted
            text: "No printers added"
        }
        Rectangle {
            id: appsRow
            readonly property bool here: win.page === "apps"
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.s3 }
            height: Theme.px(40)
            radius: Theme.rControl
            color: here ? Theme.selBg : appsArea.containsMouse ? Theme.hoverBg : "transparent"
            border.width: here ? Theme.selOutline : 0
            border.color: Theme.primary
            Icon { id: appsPic; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "squares-four"; size: Theme.px(16); color: appsRow.here ? Theme.primary : Theme.textMuted }
            Txt { anchors.left: appsPic.right; anchors.leftMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter; text: "Apps"; font.weight: appsRow.here ? Theme.wStrong : Theme.wBody }
            Txt { anchors.right: parent.right; anchors.rightMargin: Theme.s3; anchors.verticalCenter: parent.verticalCenter; visible: win.status !== null && !(win.status.portal && win.status.queue); text: "not set up"; color: Theme.orange; font.pixelSize: Theme.fsSmall }
            MouseArea { id: appsArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.go("apps") }
            KeyStop { role: Accessible.Button; name: "Apps"; onGo: win.go("apps") }
        }
    }
    Rectangle { id: line; visible: side.visible && win.roomy; width: 1; x: side.width; anchors { top: parent.top; bottom: parent.bottom } color: Theme.divider }

    // ── the page
    Item {
        id: area
        visible: win.roomy || !win.showSide
        anchors { left: side.visible && win.roomy ? line.right : parent.left; right: parent.right; top: parent.top; bottom: parent.bottom }
        Flickable {
            id: flick
            anchors.fill: parent
            clip: true
            contentHeight: loader.y + (loader.item ? loader.item.implicitHeight : 0) + Theme.px(32)
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            SmoothScroll { flickable: flick }
            IconButton { id: back; visible: !win.showSide; x: Theme.s3; y: Theme.s3; compact: true; icon: "sidebar-simple"; tip: "printers (Ctrl+B)"; onClicked: win.showSide = true }
            Loader {
                id: loader
                readonly property real margin: Math.max(flick.width < Theme.px(640) ? Theme.px(18) : Theme.px(32), (flick.width - Theme.px(860)) / 2)
                x: margin
                y: back.visible ? Theme.px(52) : Theme.px(24)
                width: flick.width - 2 * margin
                sourceComponent: !Cups.ready ? null : win.page === "apps" ? appsPage : win.needed ? setupPage : win.page === "add" ? addPage : win.printer ? printerPage : emptyPage
                onSourceComponentChanged: flick.contentY = 0
            }
        }
    }
    Component { id: setupPage; Setup { app: win } }
    Component { id: addPage; AddPage { app: win } }
    Component { id: appsPage; AppsPage { app: win } }
    Component { id: printerPage; PrinterPage { app: win; name: win.page } }
    Component {
        id: emptyPage
        Column {
            spacing: Theme.s3
            topPadding: Theme.px(80)
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "printer"; weight: "duotone"; size: Theme.px(44); color: Theme.primary }
            Txt { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "No printers added"; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
            Txt { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(parent.width, Theme.px(420)); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Theme.textBody; text: "Turn the printer on and connect it to the network or over USB. Saving as PDF works without a printer." }
            Item { width: 1; height: Theme.px(4) }
            Button { anchors.horizontalCenter: parent.horizontalCenter; kind: "primary"; icon: "magnifying-glass"; text: "add a printer"; onClicked: win.go("add") }
        }
    }
}
