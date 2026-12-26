import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic as C
import Shade
import ShadeWeather

// shade weather: places on the left; on the right the place's weather. Forecast: now and the radar,
// the meteogram, sixteen days beside the conditions in detail. Map: radar, satellite and the
// model's fields over a light map, as on zoom.earth.
// Data: Open-Meteo (forecast, air quality, geocoding, model fields), RainViewer (radar), EUMETSAT
// (satellite), OpenFreeMap / OpenStreetMap (map).
Window {
    id: win
    width: Store.number("weather/width", 1480)
    height: Store.number("weather/height", 940)
    minimumWidth: 420
    minimumHeight: 480
    visible: true
    color: Theme.windowTint
    title: (wx.place ? wx.place.name + " — " : "") + "Weather"

    property string view: "forecast"            // forecast · map
    property bool mapSeen: view === "map"       // the big map is built the first time it is wanted, then kept
    onViewChanged: if (view === "map") mapSeen = true
    // narrow windows: the places slide over from the left on demand
    readonly property bool narrow: width < Theme.px(1100)
    property bool drawer: false
    onNarrowChanged: drawer = false
    Wx { id: wx }

    // where to start: the command line, the last place, the shell's place, else locate
    Component.onCompleted: {
        let p = null;
        if (startPlace && startPlace.lat !== undefined) p = startPlace;
        else { try { p = JSON.parse(Store.value("weather/current", "null")); } catch (e) {} }
        if (!p && homePlace && homePlace.lat !== undefined) p = homePlace;
        if (p) wx.place = p;
        else places.locate();
        if (startQuery.length) { places.search.text = startQuery; places.search.input.forceActiveFocus(); }
    }
    property var home: homePlace && homePlace.lat !== undefined ? { name: homePlace.name || "Here", sub: homePlace.sub || "your location", lat: homePlace.lat, lon: homePlace.lon } : null
    function go(p) {
        if (!p) return;
        drawer = false;
        wx.place = { name: p.name, sub: p.sub || "", lat: p.lat, lon: p.lon };
        Store.setValue("weather/current", JSON.stringify(wx.place));
        flick.contentY = 0;
        details.picked = -1;
        graph.start = Qt.binding(() => wx.nowIndex);
    }
    onClosing: { Store.setValue("weather/width", width); Store.setValue("weather/height", height) }

    Shortcut { sequences: [...Keymap.find, ...Keymap.goTo]; onActivated: places.search.input.forceActiveFocus() }
    Shortcut { sequences: Keymap.reload; onActivated: wx.load() }
    Shortcut { sequences: Keymap.view(1); onActivated: win.view = "forecast" }
    Shortcut { sequences: Keymap.view(2); onActivated: win.view = "map" }
    Shortcut { sequences: [...Keymap.nextView, ...Keymap.previousView]; onActivated: win.view = win.view === "map" ? "forecast" : "map" }
    Shortcut { sequences: Keymap.pin; onActivated: { if (places.isSaved(wx.place)) places.forget(wx.place); else places.save(wx.place) } }
    Shortcut { sequences: Keymap.back; enabled: win.drawer; onActivated: win.drawer = false }
    AppKeys { anchors.fill: parent }

    Places {
        id: places
        wx: wx
        home: win.home
        width: Theme.px(290)
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        x: !win.narrow || win.drawer ? 0 : -width - Theme.px(8)
        visible: !win.narrow || win.drawer || slide.running
        z: 3
        Behavior on x { NumberAnimation { id: slide; duration: 220; easing.type: Easing.OutCubic } }
        // over the forecast, it needs a ground of its own
        Rectangle { anchors.fill: parent; z: -1; visible: win.narrow; color: Theme.panelSolid; border.width: 1; border.color: Theme.divider }
        onChosen: p => win.go(p)
        onLocated: p => {
            win.home = p;
            win.go(p);
            places.refreshNow();
        }
    }
    // the rest of the window, dimmed while the drawer is out: a click there puts it away
    Rectangle {
        anchors.fill: parent
        z: 2
        color: Theme.shadow
        opacity: win.narrow && win.drawer ? 0.5 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        MouseArea { anchors.fill: parent; onClicked: win.drawer = false }
    }
    Rectangle { id: rule; visible: !win.narrow; width: 1; anchors.left: places.right; anchors.top: parent.top; anchors.bottom: parent.bottom; color: Theme.divider }

    // ── the place
    Item {
        id: main
        anchors.left: win.narrow ? parent.left : rule.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom

        Item {
            id: header
            x: Theme.px(22)
            y: Theme.padY
            width: parent.width - Theme.px(44)
            height: Theme.px(52)
            IconButton {
                id: menu
                visible: win.narrow
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                icon: "list"
                tip: "places"
                onClicked: win.drawer = !win.drawer
            }
            Column {
                anchors.left: menu.visible ? menu.right : parent.left
                anchors.leftMargin: menu.visible ? Theme.s2 : 0
                anchors.right: tools.left
                anchors.rightMargin: Theme.s3
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(2)
                Txt {
                    width: parent.width
                    text: wx.place ? wx.place.name : "Determining location…"
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fs(24)
                    font.weight: Theme.wHeavy
                }
                Txt {
                    width: parent.width
                    elide: Text.ElideRight
                    color: Theme.textFaint
                    font.pixelSize: Theme.fsSmall
                    text: {
                        if (!wx.place) return "";
                        const bits = [];
                        if (wx.place.sub) bits.push(wx.place.sub);
                        bits.push(Math.abs(wx.place.lat).toFixed(2) + "°" + (wx.place.lat >= 0 ? "N" : "S") + " " + Math.abs(wx.place.lon).toFixed(2) + "°" + (wx.place.lon >= 0 ? "E" : "W"));
                        if (wx.f) bits.push(Math.round(wx.f.elevation) + " m", wx.f.timezone.replace("_", " ") + " " + wx.localNow.slice(11, 16));
                        return bits.join("  ·  ");
                    }
                }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.s2
                Txt {
                    visible: main.width > Theme.px(760) || wx.error.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    color: wx.error.length ? Theme.orange : Theme.textFaint
                    font.pixelSize: Theme.fsCaption
                    text: wx.error.length ? wx.error : wx.loading ? "updating…" : wx.updated ? "updated " + Qt.formatTime(new Date(wx.updated), "HH:mm") : ""
                }
                IconButton { icon: "arrows-clockwise"; tip: "update (F5)"; onClicked: wx.load() }
                IconButton {
                    icon: "star"
                    tip: places.isSaved(wx.place) ? "forget this place (Ctrl+D)" : "keep this place (Ctrl+D)"
                    checked: places.isSaved(wx.place)
                    fg: checked ? Theme.yellow : Theme.textPrimary
                    onClicked: places.isSaved(wx.place) ? places.forget(wx.place) : places.save(wx.place)
                }
                Seg {
                    iconsOnly: main.width < Theme.px(640)
                    model: [{ text: "Forecast", icon: "cloud-sun" }, { text: "Map", icon: "map-trifold" }]
                    currentIndex: win.view === "map" ? 1 : 0
                    onActivated: i => win.view = i ? "map" : "forecast"
                }
            }
        }

        // ── forecast
        Flickable {
            id: flick
            visible: win.view === "forecast"
            anchors.top: header.bottom
            anchors.topMargin: Theme.s3
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            contentHeight: page.implicitHeight + Theme.px(28)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            C.ScrollBar.vertical: Scroll {}
            SmoothScroll { flickable: flick }
            NumberAnimation { id: scrollTo; target: flick; property: "contentY"; duration: 320; easing.type: Easing.OutCubic }

            Column {
                id: page
                x: Theme.px(22)
                width: flick.width - Theme.px(44)
                spacing: Theme.s3
                opacity: wx.f ? 1 : 0.35
                Behavior on opacity { NumberAnimation { duration: 200 } }

                Grid {
                    id: top
                    readonly property bool stacked: width < Theme.px(780)
                    width: parent.width
                    columns: stacked ? 1 : 2
                    spacing: Theme.s3
                    Now { id: now; wx: wx; width: top.stacked ? top.width : Math.max(Theme.px(380), top.width * 0.4); height: Theme.px(400) }
                    WxMap {
                        wx: wx
                        width: top.stacked ? top.width : top.width - now.width - top.spacing
                        height: top.stacked ? Theme.px(320) : now.height
                        compact: true
                        visible: win.view === "forecast"
                        onExpand: win.view = "map"
                    }
                }
                Meteogram {
                    id: graph
                    wx: wx
                    width: parent.width
                    height: Theme.px(360)
                    start: wx.nowIndex
                }
                Details {
                    id: details
                    wx: wx
                    width: parent.width
                    onPick: d => {
                        const t = wx.dy.time[d];
                        graph.start = d === wx.today ? wx.nowIndex : Math.max(0, wx.hr.time.indexOf(t + "T00:00"));
                        scrollTo.to = Math.max(0, Math.min(graph.y, flick.contentHeight - flick.height));
                        scrollTo.restart();
                    }
                }
            }
        }

        // ── the radar, large: built the first time the map is opened (a second Chromium map costs a second at start)
        Loader {
            active: win.mapSeen
            visible: win.view === "map"
            anchors.top: header.bottom
            anchors.topMargin: Theme.s3
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.px(22)
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(22)
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(22)
            focus: visible
            sourceComponent: WxMap {
                wx: wx
                compact: false
                focus: true
                onExpand: win.view = "forecast"
            }
        }
    }
}
