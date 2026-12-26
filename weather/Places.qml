import QtQuick
import QtQuick.Controls.Basic as C
import QtPositioning
import Shade
import "Sky.js" as Sky

// The places: where you are (from the shell's weather, or located again), the ones you keep (each
// with its sky and temperature now), and a search over the world's place names (Open-Meteo's
// geocoder). Units at the bottom.
Item {
    id: pl
    required property var wx
    required property var home
    property var saved: []
    property var now: ({})                 // "lat,lon" → { t, code, day }
    property alias search: field
    signal chosen(var place)

    function key(p) { return p.lat.toFixed(3) + "," + p.lon.toFixed(3) }
    function isSaved(p) { return !!p && saved.some(s => key(s) === key(p)) }
    function save(p) {
        if (!p || isSaved(p)) return;
        saved = saved.concat([{ name: p.name, sub: p.sub || "", lat: p.lat, lon: p.lon }]);
        Store.setValue("weather/places", JSON.stringify(saved));
        refreshNow();
    }
    function forget(p) {
        saved = saved.filter(s => key(s) !== key(p));
        Store.setValue("weather/places", JSON.stringify(saved));
    }
    Component.onCompleted: {
        try { saved = JSON.parse(Store.value("weather/places", "[]")) || []; } catch (e) { saved = []; }
        refreshNow();
    }
    // the sky now at every listed place, in one request
    function refreshNow() {
        const all = [home].concat(saved).filter(p => p);
        if (!all.length) return;
        wx.get("https://api.open-meteo.com/v1/forecast?latitude=" + all.map(p => p.lat.toFixed(3)).join(",")
               + "&longitude=" + all.map(p => p.lon.toFixed(3)).join(",") + "&current=temperature_2m,weather_code,is_day&timezone=auto",
               function (d) {
                   if (!d) return;
                   const list = Array.isArray(d) ? d : [d], out = {};
                   for (let i = 0; i < all.length && i < list.length; i++)
                       if (list[i].current) out[pl.key(all[i])] = { t: list[i].current.temperature_2m, code: list[i].current.weather_code, day: list[i].current.is_day === 1 };
                   pl.now = out;
               });
    }
    Timer { interval: 15 * 60 * 1000; repeat: true; running: true; onTriggered: pl.refreshNow() }

    // ── search
    property var results: []
    property bool searching: false
    Timer {
        id: debounce
        interval: 280
        onTriggered: {
            const q = field.text.trim();
            if (q.length < 2) { pl.results = []; return; }
            pl.searching = true;
            pl.wx.get("https://geocoding-api.open-meteo.com/v1/search?count=12&format=json&name=" + encodeURIComponent(q), function (d) {
                pl.searching = false;
                if (q !== field.text.trim()) return;
                pl.results = d && d.results ? d.results.map(r => ({
                    name: r.name, lat: r.latitude, lon: r.longitude,
                    sub: [r.admin1, r.country].filter(x => x).join(", "),
                    extra: (r.elevation !== undefined ? Math.round(r.elevation) + " m" : "") + (r.population ? " · " + pop(r.population) : "")
                })) : [];
            });
        }
        function pop(n) { return n >= 1e6 ? (n / 1e6).toFixed(1) + " M people" : n >= 1e3 ? Math.round(n / 1e3) + " k people" : n + " people" }
    }

    // ── locating: the system's position service (GeoClue), else the connection's (ipapi)
    property bool locating: false
    function locate() {
        locating = true;
        gps.update();
        giveUp.restart();
    }
    PositionSource {
        id: gps
        active: false
        updateInterval: 0
        onPositionChanged: {
            if (!pl.locating || !position.coordinate.isValid) return;
            giveUp.stop();
            pl.named(position.coordinate.latitude, position.coordinate.longitude);
        }
        onSourceErrorChanged: if (pl.locating && sourceError !== PositionSource.NoError) { giveUp.stop(); pl.byIp() }
    }
    Timer { id: giveUp; interval: 6000; onTriggered: pl.byIp() }
    function byIp() {
        wx.get("https://ipapi.co/json/", function (d) {
            if (!d || d.latitude === undefined) { pl.locating = false; return; }
            pl.found({ name: d.city || "Here", sub: [d.region, d.country_name].filter(x => x).join(", "), lat: d.latitude, lon: d.longitude });
        });
    }
    // a name for a position: the town around it (Nominatim)
    function named(lat, lon) {
        wx.get("https://nominatim.openstreetmap.org/reverse?format=jsonv2&zoom=10&lat=" + lat + "&lon=" + lon, function (d) {
            const a = d && d.address ? d.address : {};
            pl.found({ name: a.city || a.town || a.village || a.municipality || (d && d.name) || "Here",
                       sub: [a.county, a.country].filter(x => x).join(", "), lat: lat, lon: lon });
        });
    }
    signal located(var place)
    function found(p) { locating = false; located(p) }

    // ── the column
    Column {
        id: top
        x: Theme.padX
        y: Theme.padY
        width: parent.width - Theme.padX - Theme.s3
        spacing: Theme.s3
        Field {
            id: field
            width: parent.width
            icon: "magnifying-glass"
            placeholder: "Search places"
            onTextChanged: debounce.restart()
            onEscaped: { text = ""; focus = false }
            onAccepted: if (pl.results.length) { pl.chosen(pl.results[0]); text = "" }
            input.Keys.onDownPressed: if (resultList.count) resultList.forceActiveFocus()
        }
    }

    Flickable {
        id: flick
        anchors.top: top.bottom
        anchors.topMargin: Theme.s3
        anchors.bottom: units.top
        anchors.bottomMargin: Theme.s3
        x: Theme.padX
        width: parent.width - Theme.padX - Theme.s3
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }
        Column {
            id: col
            width: flick.width
            spacing: Theme.px(2)

            // results while searching
            Txt { visible: field.text.trim().length >= 2 && !pl.results.length; text: pl.searching ? "searching…" : "nothing by that name"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall; leftPadding: Theme.s2 }
            ListView {
                id: resultList
                visible: field.text.trim().length >= 2
                width: parent.width
                height: contentHeight
                interactive: false
                model: pl.results
                keyNavigationEnabled: true
                Keys.onReturnPressed: { pl.chosen(pl.results[currentIndex]); field.text = "" }
                Keys.onEscapePressed: field.input.forceActiveFocus()
                delegate: Row_ {
                    required property var modelData
                    required property int index
                    width: resultList.width
                    title: modelData.name
                    sub: modelData.sub + (modelData.extra ? " · " + modelData.extra : "")
                    icon: "map-pin"
                    selected: resultList.activeFocus && resultList.currentIndex === index
                    onClicked: { pl.chosen(modelData); field.text = "" }
                }
            }

            // places
            Column {
                visible: field.text.trim().length < 2
                width: parent.width
                spacing: Theme.px(2)
                Txt { text: "HERE"; font.weight: Theme.wStrong; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; font.letterSpacing: Theme.fsCaption * 0.1; leftPadding: Theme.s2; bottomPadding: Theme.px(4) }
                Row_ {
                    visible: !!pl.home
                    width: parent.width
                    title: pl.home ? pl.home.name : ""
                    sub: pl.locating ? "locating…" : pl.home ? pl.home.sub || "your location" : ""
                    icon: "navigation-arrow"
                    place: pl.home
                    selected: !!pl.wx.place && !!pl.home && pl.key(pl.wx.place) === pl.key(pl.home)
                    onClicked: pl.chosen(pl.home)
                    actionIcon: "crosshair-simple"
                    actionTip: "locate me again"
                    onAction: pl.locate()
                }
                Txt { text: "PLACES"; font.weight: Theme.wStrong; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; font.letterSpacing: Theme.fsCaption * 0.1; leftPadding: Theme.s2; topPadding: Theme.px(12); bottomPadding: Theme.px(4) }
                Note { visible: !pl.saved.length; text: "Find a place above, then keep it with the star."; leftPadding: Theme.s2 }
                Repeater {
                    model: pl.saved
                    Row_ {
                        required property var modelData
                        width: parent.width
                        title: modelData.name
                        sub: modelData.sub
                        place: modelData
                        selected: !!pl.wx.place && pl.key(pl.wx.place) === pl.key(modelData)
                        onClicked: pl.chosen(modelData)
                        actionIcon: "x"
                        actionTip: "forget this place"
                        onAction: pl.forget(modelData)
                    }
                }
            }
        }
    }

    // a place's row: its sky and temperature now on the right
    component Row_: Rectangle {
        id: r
        property string title
        property string sub
        property string icon
        property var place: null
        property bool selected: false
        property string actionIcon
        property string actionTip
        signal clicked()
        signal action()
        readonly property var cur: place ? pl.now[pl.key(place)] : undefined
        height: Theme.px(46)
        radius: Theme.rControl
        color: selected ? Theme.selBg : area.containsMouse ? Theme.inner : "transparent"
        border.width: selected ? 1 : 0
        border.color: Theme.primary
        Icon {
            id: ri
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(10)
            anchors.verticalCenter: parent.verticalCenter
            name: r.cur ? Sky.icon(r.cur.code, r.cur.day) : r.icon || "map-pin"
            weight: r.cur ? "duotone" : "bold"
            size: Theme.px(r.cur ? 20 : 15)
            color: r.cur ? Sky.tone(r.cur.code, r.cur.day, Theme) : Theme.textMuted
        }
        Column {
            anchors.left: ri.right
            anchors.leftMargin: Theme.px(10)
            anchors.right: tail.left
            anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            Txt { width: parent.width; text: r.title; elide: Text.ElideRight; font.weight: Theme.wStrong }
            Txt { width: parent.width; text: r.sub; elide: Text.ElideRight; visible: text.length > 0; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        }
        Item {
            id: tail
            anchors.right: parent.right
            anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(temp.implicitWidth, act.visible ? act.width : 0)
            height: parent.height
            Txt { id: temp; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; visible: !act.visible && !!r.cur; text: r.cur ? pl.wx.t(r.cur.t) : ""; font.pixelSize: Theme.fsLarge; font.weight: Theme.wStrong }
            IconButton {
                id: act
                compact: true
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: r.actionIcon.length > 0 && (area.containsMouse || hovered)
                icon: r.actionIcon
                tip: r.actionTip
                onClicked: r.action()
            }
        }
        MouseArea { id: area; anchors.fill: parent; z: -1; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: r.clicked() }
    }

    // ── units: a labelled row each, the switch filling the rest
    Column {
        id: units
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.padY
        x: Theme.padX
        width: parent.width - Theme.padX - Theme.s3
        spacing: Theme.s2
        Txt { text: "UNITS"; font.weight: Theme.wStrong; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; font.letterSpacing: Theme.fsCaption * 0.1; leftPadding: Theme.s2 }
        Unit {
            label: "Temperature"
            model: [{ text: "°C" }, { text: "°F" }]
            currentIndex: pl.wx.tempUnit === "F" ? 1 : 0
            onActivated: i => pl.wx.tempUnit = i ? "F" : "C"
        }
        Unit {
            label: "Wind"
            model: [{ text: "km/h" }, { text: "m/s" }, { text: "mph" }, { text: "kn" }]
            currentIndex: ["km/h", "m/s", "mph", "kn"].indexOf(pl.wx.windUnit)
            onActivated: i => pl.wx.windUnit = ["km/h", "m/s", "mph", "kn"][i]
        }
        Txt { text: "Open-Meteo · RainViewer · EUMETSAT · OpenStreetMap"; color: Theme.textFaint; font.pixelSize: Theme.fsMicro; width: parent.width; elide: Text.ElideRight; leftPadding: Theme.s2; topPadding: Theme.px(4) }
    }
    component Unit: Item {
        id: u
        property string label
        property alias model: sw.model
        property alias currentIndex: sw.currentIndex
        signal activated(int index)
        width: units.width
        height: Theme.controlSm
        Txt { anchors.left: parent.left; anchors.leftMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter; text: u.label; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Seg {
            id: sw
            raw: true
            fill: true
            anchors.right: parent.right
            width: parent.width * 0.62
            height: parent.height
            onActivated: i => u.activated(i)
        }
    }
}
