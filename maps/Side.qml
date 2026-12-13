import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import "Geo.js" as Geo

// The panel at the top left: a search field over three pages.
//   search: suggestions as you type; results (numbered on the map); or, empty: home and work, the
//           kept lists and the last searches.
//   place:  the place picked: a photo and Wikipedia's summary, what it is, whether it's open, its
//           hours, phone and site, the height and weather there, and what to do with it.
//   route:  directions through two or more stops by car, bike or on foot: the alternatives, the
//           arrival time, the climb, and every turn.
Panel {
    id: side
    required property var app
    property string page: "search"            // search · place · route
    property alias field: field
    readonly property var place: app.selected
    readonly property bool idle: page === "search" && !app.results.length && !app.searching && !app.searched.length
                                 && !field.input.activeFocus && !app.suggestions.length

    property real maxHeight: app.height - Theme.px(32)
    implicitHeight: idle ? Theme.control + Theme.s3 * 2
                         : Math.min(maxHeight, body.implicitHeight + head.height + Theme.s3 * 3)

    // ── the field (or the route's stops)
    Item {
        id: head
        x: Theme.s3
        y: Theme.s3
        width: parent.width - Theme.s3 * 2
        height: side.page === "route" ? routeHead.height : Theme.control
        Row {
            visible: side.page !== "route"
            width: parent.width
            spacing: Theme.s2
            IconButton {
                visible: side.page === "place"
                icon: "arrow-left"
                tip: "back"
                onClicked: { side.page = "search"; side.app.select(null) }
            }
            Field {
                id: field
                width: parent.width - (side.page === "place" ? Theme.control + parent.spacing : 0) - Theme.control - parent.spacing
                icon: "magnifying-glass"
                placeholder: "search places and addresses…"
                onAccepted: {
                    if (sugg.currentIndex >= 0 && side.app.suggestions[sugg.currentIndex]) side.pick(side.app.suggestions[sugg.currentIndex]);
                    else side.app.search(text);
                }
                onEscaped: { if (text.length) text = ""; else input.focus = false }
                input.Keys.onDownPressed: {
                    if (side.app.suggestions.length) sugg.currentIndex = Math.min(sugg.currentIndex + 1, side.app.suggestions.length - 1);
                    else if (list.count) { list.currentIndex = 0; list.forceActiveFocus() }
                }
                input.Keys.onUpPressed: sugg.currentIndex = Math.max(-1, sugg.currentIndex - 1)
                onTextChanged: {
                    sugg.currentIndex = -1;
                    if (!input.activeFocus) return;
                    side.app.typed(text);
                    if (!text.length) { side.app.results = []; side.app.searched = ""; side.app.category = null }
                }
            }
            IconButton {
                icon: field.text.length ? "x" : "path"
                tip: field.text.length ? "clear" : "directions (Ctrl+D)"
                onClicked: {
                    if (field.text.length) { field.text = ""; side.app.suggestions = []; side.app.results = []; side.app.searched = ""; side.app.category = null; side.page = "search"; side.app.select(null) }
                    else if (side.place) side.app.directionsTo(side.place);
                    else { side.app.stops = [side.app.hereStop(), null]; side.page = "route" }
                }
            }
        }
        // the stops: from, any between, to
        Column {
            id: routeHead
            visible: side.page === "route"
            width: parent.width
            spacing: Theme.s2
            Row {
                width: parent.width
                spacing: Theme.s2
                IconButton { icon: "arrow-left"; tip: "close directions"; onClicked: { side.app.clearRoute(); side.page = side.place ? "place" : "search" } }
                Column {
                    id: stopCol
                    width: parent.width - Theme.control * 2 - parent.spacing * 2
                    spacing: Theme.s2
                    Repeater {
                        model: side.app.stops.length
                        Row {
                            required property int index
                            readonly property var stop: side.app.stops[index]
                            readonly property bool last: index === side.app.stops.length - 1
                            width: stopCol.width
                            spacing: Theme.px(4)
                            Field {
                                width: parent.width - (side.app.stops.length > 2 ? Theme.control + parent.spacing : 0)
                                icon: index === 0 ? "radio-button" : last ? "map-pin" : "circle"
                                placeholder: index === 0 ? "from: ↵ for where I am, or home, work…" : last ? "to…" : "stop " + String.fromCharCode(65 + index) + "…"
                                text: stop ? stop.name : ""
                                onAccepted: side.app.stopTyped(index, text)
                            }
                            IconButton { visible: side.app.stops.length > 2; icon: "x"; tip: "remove this stop"; onClicked: side.app.removeStop(index) }
                        }
                    }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "arrows-down-up"
                    tip: "reverse"
                    onClicked: side.app.reverseStops()
                }
            }
            Row {
                spacing: Theme.s2
                Seg {
                    model: [{ text: "Car", icon: "car" }, { text: "Bike", icon: "bicycle" }, { text: "Foot", icon: "person-simple-walk" }]
                    currentIndex: ["car", "bike", "foot"].indexOf(side.app.mode)
                    onActivated: i => { side.app.mode = ["car", "bike", "foot"][i]; side.app.findRoute() }
                }
                Button { icon: "plus"; text: "Stop"; tip: "add a stop before the end"; onClicked: side.app.addStop() }
            }
        }
    }

    function pick(s) {
        field.text = s.name;
        side.app.suggestions = [];
        field.input.focus = false;
        side.app.recent = Store.pushRecent("maps/recent", s.name, 8);
        side.app.select(s, true);
        // the full tags (hours, phone, wiki) once there
        if (s.osm) {
            const p = side.app.selected;
            side.app.overpass("[out:json][timeout:10];" + s.osm.replace("/", "(") + ");out center tags 1;", function (d) {
                const e = d && d.elements && d.elements[0];
                if (!e || !side.app.same(side.app.selected, p)) return;
                const full = side.app.fromTags(e.tags, p.lat, p.lon, s.osm, p.icon);
                full.name = full.name || p.name;
                full.sub = full.sub || p.sub;
                full.kind = full.kind || p.kind;
                full.bbox = p.bbox; full.rank = p.rank;
                const info = side.app.placeInfo;
                side.app.selected = full;
                side.app.placeInfo = info;
                side.app.wiki(full);
            });
        }
    }

    Flickable {
        id: flick
        anchors.top: head.bottom
        anchors.topMargin: Theme.s3
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s3
        x: Theme.s3
        width: parent.width - Theme.s3 * 2
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: Scroll {}
        SmoothScroll { flickable: flick }

        Column {
            id: body
            width: flick.width
            spacing: Theme.s2

            // ── suggestions while typing
            ListView {
                id: sugg
                visible: side.page !== "route" && side.app.suggestions.length > 0 && field.input.activeFocus
                width: parent.width
                height: visible ? contentHeight : 0
                interactive: false
                currentIndex: -1
                spacing: Theme.px(2)
                model: side.app.suggestions
                delegate: PlaceRow {
                    required property var modelData
                    required property int index
                    width: sugg.width
                    title: modelData.name
                    sub: [modelData.kind, modelData.sub].filter(x => x).join(" · ")
                    icon: modelData.icon
                    trail: Geo.km(Geo.dist({ lat: side.app.map.lat, lon: side.app.map.lon }, modelData))
                    selected: sugg.currentIndex === index
                    onClicked: side.pick(modelData)
                }
                footer: Txt { text: "↵ on its own searches in full"; color: Theme.textFaint; font.pixelSize: Theme.fsMicro; leftPadding: Theme.s2; topPadding: Theme.px(4) }
            }

            // ── search: results
            Column {
                visible: side.page === "search" && !sugg.visible
                width: parent.width
                spacing: Theme.s2
                Row {
                    visible: side.app.searched.length > 0
                    spacing: Theme.s2
                    leftPadding: Theme.s2
                    Icon { name: side.app.category ? side.app.category.icon : "magnifying-glass"; size: Theme.px(14); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: side.app.searching ? (side.app.category ? "looking for " + side.app.category.name.toLowerCase() + " here…" : "searching…")
                              : side.app.results.length ? side.app.results.length + (side.app.category ? " " + side.app.category.name.toLowerCase() + " in view, nearest first" : " results for “" + side.app.searched + "”")
                              : "nothing found for “" + side.app.searched + "”"
                        color: Theme.textMuted; font.pixelSize: Theme.fsSmall; font.weight: Theme.wStrong
                    }
                }
                ListView {
                    id: list
                    visible: side.app.results.length > 0
                    width: parent.width
                    height: contentHeight
                    interactive: false
                    spacing: Theme.px(2)
                    model: side.app.results
                    keyNavigationEnabled: true
                    Keys.onReturnPressed: side.app.select(side.app.results[currentIndex], true)
                    Keys.onUpPressed: event => { if (currentIndex === 0) field.input.forceActiveFocus(); else event.accepted = false }
                    delegate: PlaceRow {
                        required property var modelData
                        required property int index
                        readonly property var open: Geo.openNow(Geo.hours(modelData.hours), new Date())
                        width: list.width
                        number: index + 1
                        title: modelData.name
                        sub: [modelData.kind, open ? open.text : "", modelData.sub].filter(x => x).join(" · ")
                        icon: modelData.icon
                        trail: Geo.km(Geo.dist({ lat: side.app.map.lat, lon: side.app.map.lon }, modelData))
                        selected: (list.activeFocus && list.currentIndex === index) || side.app.hoverResult === index
                        onClicked: side.app.select(modelData, true)
                        onHoveredChanged: side.app.hoverResult = hovered ? index : -1
                    }
                }
            }

            // ── search, empty: home and work, the lists, the last searches
            Column {
                visible: side.page === "search" && !sugg.visible && !side.app.results.length && !side.app.searching && !side.app.searched.length
                width: parent.width
                spacing: Theme.px(2)
                Row {
                    width: parent.width
                    spacing: Theme.s2
                    bottomPadding: Theme.s2
                    Repeater {
                        model: [{ id: "home", name: "Home", icon: "house" }, { id: "work", name: "Work", icon: "briefcase" }]
                        Rectangle {
                            required property var modelData
                            readonly property var at: side.app.homeWork[modelData.id]
                            width: (parent.width - Theme.s2) / 2
                            height: Theme.px(52)
                            radius: Theme.rControl
                            color: hw.containsMouse ? Theme.inner : Theme.soft(Theme.inner, 0.5)
                            Tile { id: hwt; icon: modelData.icon; size: Theme.px(32); tint: Theme.primary; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
                            Column {
                                anchors.left: hwt.right; anchors.leftMargin: Theme.s2
                                anchors.right: parent.right; anchors.rightMargin: Theme.s2
                                anchors.verticalCenter: parent.verticalCenter
                                Txt { text: modelData.name; font.weight: Theme.wStrong }
                                Txt { width: parent.width; elide: Text.ElideRight; text: parent.parent.at ? parent.parent.at.name : "set from a place"; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
                            }
                            MouseArea { id: hw; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: if (parent.at) side.app.directionsTo(parent.at); else side.app.toast("pick a place, then “Set as " + modelData.id + "” on it", "info") }
                        }
                    }
                }
                Repeater {
                    model: side.app.lists
                    Column {
                        id: lc
                        required property var modelData
                        readonly property var items: side.app.saved.filter(s => (s.list || "star") === modelData.id)
                        property bool open: true
                        visible: items.length > 0
                        width: parent.width
                        spacing: Theme.px(2)
                        Section { width: parent.width; icon: lc.modelData.icon; text: lc.modelData.name.toLowerCase(); context: lc.items.length + "" }
                        Repeater {
                            model: lc.items
                            PlaceRow {
                                required property var modelData
                                width: parent.width
                                title: modelData.name
                                sub: modelData.sub || Geo.coords(modelData.lat, modelData.lon)
                                icon: modelData.icon || "star"
                                tint: lc.modelData.tint
                                trail: Geo.km(Geo.dist({ lat: side.app.map.lat, lon: side.app.map.lon }, modelData))
                                onClicked: side.app.select(modelData, true)
                            }
                        }
                        Item { width: 1; height: Theme.s2 }
                    }
                }
                Note { visible: !side.app.saved.length; text: "Click a place on the map or search, then keep it in a list. Right-click anywhere for what's there and directions."; bottomPadding: Theme.s2 }
                Section { visible: side.app.recent.length > 0; width: parent.width; icon: "clock-counter-clockwise"; text: "searched" }
                Repeater {
                    model: side.app.recent
                    PlaceRow {
                        required property var modelData
                        width: parent.width
                        title: modelData
                        icon: "magnifying-glass"
                        compact: true
                        onClicked: { field.text = modelData; side.app.search(modelData) }
                    }
                }
            }

            // ── the place
            Column {
                id: pc
                visible: side.page === "place" && !!side.place
                width: parent.width
                spacing: Theme.s3
                readonly property var wiki: side.app.placeInfo.wiki || null
                readonly property var hours: side.place ? Geo.hours(side.place.hours) : null
                readonly property var open: Geo.openNow(hours, new Date())

                // the picture, from Wikipedia
                Rectangle {
                    visible: !!pc.wiki && pc.wiki.image.length > 0 && photo.status !== Image.Error
                    width: parent.width
                    height: visible ? Math.min(Theme.px(190), width * 0.56) : 0
                    radius: Theme.rControl
                    color: Theme.inner
                    clip: true
                    Image {
                        id: photo
                        anchors.fill: parent
                        source: pc.wiki ? pc.wiki.image.replace(/\/\d+px-/, "/500px-") : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.motionMs } }
                    }
                }
                Row {
                    width: parent.width
                    spacing: Theme.s3
                    Tile { icon: side.place ? side.place.icon || "map-pin" : "map-pin"; size: Theme.px(40); tint: Theme.primary }
                    Column {
                        width: parent.width - Theme.px(40) - Theme.s3
                        spacing: Theme.px(3)
                        Txt { width: parent.width; text: side.place ? side.place.name : ""; wrapMode: Text.Wrap; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
                        Txt { width: parent.width; text: side.place ? side.place.kind || "" : ""; visible: text.length > 0; color: Theme.primary; font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall }
                        Txt { width: parent.width; text: side.place ? side.place.sub || "" : ""; visible: text.length > 0; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
                        Txt {
                            visible: !!pc.open
                            text: pc.open ? pc.open.text : ""
                            color: pc.open && pc.open.open ? (pc.open.soon ? Theme.orange : Theme.green) : Theme.red
                            font.weight: Theme.wStrong; font.pixelSize: Theme.fsSmall
                        }
                    }
                }
                // what to do with it
                Flow {
                    width: parent.width
                    spacing: Theme.s2
                    Button { icon: "path"; text: "Directions"; kind: "primary"; onClicked: side.app.directionsTo(side.place) }
                    Button { icon: "radio-button"; tip: "directions from here"; onClicked: side.app.directionsFrom(side.place) }
                    Repeater {
                        model: side.app.lists
                        Button {
                            required property var modelData
                            readonly property bool on: side.app.savedIn(side.place).indexOf(modelData.id) >= 0
                            icon: modelData.icon
                            tip: (on ? "remove from " : "keep in ") + modelData.name
                            checked: on
                            fg: on ? modelData.tint : Theme.textPrimary
                            onClicked: side.app.toggleSaved(side.place, modelData.id)
                        }
                    }
                    Button { icon: "magnifying-glass"; tip: "nearby: browse a category around it (the chips above)"; onClicked: { side.app.map.call("flyTo", side.place.lat, side.place.lon, Math.max(side.app.map.zoom, 15)); side.page = "search"; side.app.select(null) } }
                    Button { icon: "share-fat"; tip: "copy a link"; onClicked: side.app.share(side.place) }
                    Button {
                        id: phoneBtn
                        icon: "device-mobile"
                        tip: "send to your phone (KDE Connect)"
                        visible: Os.has("kdeconnect-cli")
                        onClicked: { side.app.findPhones(); phonePop.open() }
                        Popup {
                            id: phonePop
                            y: phoneBtn.height + Theme.px(4)
                            width: Theme.px(230)
                            Column {
                                width: parent.width
                                Txt { visible: !side.app.phones.length; text: "no phone reachable"; color: Theme.textFaint; padding: Theme.s2 }
                                Repeater {
                                    model: side.app.phones
                                    SRow { required property var modelData; icon: "device-mobile"; text: modelData.name; clickable: true; onClicked: { phonePop.close(); side.app.sendToPhone(side.place, modelData) } }
                                }
                            }
                        }
                    }
                    Button { icon: "cloud-sun"; tip: "the weather there (shade weather)"; visible: Os.has("shade-weather"); onClicked: Os.detach(["shade-weather", side.place.lat + "," + side.place.lon]) }
                    Button { icon: "arrow-square-out"; tip: "open on openstreetmap.org"; onClicked: Os.openUrl(side.place.osm ? "https://www.openstreetmap.org/" + side.place.osm : side.app.linkOf(side.place)) }
                }
                // Wikipedia's summary
                Column {
                    visible: !!pc.wiki && pc.wiki.text.length > 0
                    width: parent.width
                    spacing: Theme.px(4)
                    Txt { width: parent.width; text: pc.wiki ? pc.wiki.text : ""; wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideRight; color: Theme.textBody; font.pixelSize: Theme.fsSmall; lineHeight: 1.15 }
                    Txt {
                        text: "Wikipedia ›"; color: Theme.primary; font.weight: Theme.wStrong; font.pixelSize: Theme.fsCaption
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Os.openUrl(pc.wiki.url) }
                    }
                }
                // hours, the week
                Column {
                    visible: !!pc.hours
                    width: parent.width
                    spacing: Theme.px(2)
                    Section { width: parent.width; icon: "clock"; text: "hours" }
                    Txt { visible: !!pc.hours && !pc.hours.days; width: parent.width; wrapMode: Text.Wrap; text: pc.hours ? pc.hours.raw.replace(/;\s*/g, "\n") : ""; font.pixelSize: Theme.fsSmall; color: Theme.textBody }
                    Repeater {
                        model: pc.hours && pc.hours.days ? 7 : 0
                        Row {
                            required property int index
                            readonly property bool today: (new Date().getDay() + 6) % 7 === index
                            width: pc.width
                            Txt { width: Theme.px(110); text: Qt.locale().dayName((index + 1) % 7, Locale.LongFormat); font.weight: parent.today ? Theme.wHeavy : Theme.wBody; font.pixelSize: Theme.fsSmall }
                            Txt { text: Geo.dayLine(pc.hours.days[index]); font.weight: parent.today ? Theme.wHeavy : Theme.wBody; font.pixelSize: Theme.fsSmall; color: pc.hours.days[index].length ? Theme.textBody : Theme.textFaint }
                        }
                    }
                }
                // what OpenStreetMap knows: phone, site, cuisine…
                Column {
                    visible: !!side.place && !!side.place.tags && side.place.tags.length > 0
                    width: parent.width
                    Repeater {
                        model: side.place && side.place.tags ? side.place.tags : []
                        SRow {
                            required property var modelData
                            icon: modelData.icon
                            text: modelData.value
                            sub: modelData.key
                            clickable: !!modelData.url
                            onClicked: Os.openUrl(modelData.url)
                        }
                    }
                }
                // facts
                Grid {
                    width: parent.width
                    columns: 2
                    spacing: Theme.s2
                    readonly property real cw: (width - spacing) / 2
                    Kv { width: parent.cw; key: "height"; value: side.app.placeInfo.elevation !== undefined ? Math.round(side.app.placeInfo.elevation) + " m" : "…" }
                    Kv { width: parent.cw; key: "weather now"; value: side.app.placeInfo.weather || "…" }
                    Kv {
                        width: parent.cw; key: "local time"
                        value: side.app.placeInfo.utc !== undefined ? Qt.formatTime(new Date(Date.now() + (side.app.placeInfo.utc + new Date().getTimezoneOffset() * 60) * 1000), "HH:mm") + " " + (side.app.placeInfo.tz || "") : "…"
                    }
                    Kv { width: parent.cw; key: side.app.me ? "from you" : "from the map's centre"; value: side.place ? Geo.km(Geo.dist(side.app.me || { lat: side.app.map.lat, lon: side.app.map.lon }, side.place)) : "" }
                }
                Row {
                    spacing: Theme.s2
                    Txt {
                        text: side.place ? Geo.coords(side.place.lat, side.place.lon) : ""
                        color: Theme.textMuted; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong
                        anchors.verticalCenter: parent.verticalCenter
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Os.copy(parent.text); side.app.toast("coordinates copied", "done") } }
                    }
                    Txt { text: side.place ? Geo.dms(side.place.lat, "N", "S") + "  " + Geo.dms(side.place.lon, "E", "W") : ""; color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
                }
                Flow {
                    width: parent.width
                    spacing: Theme.s2
                    Button { compact: true; icon: "house"; text: side.app.homeWork.home && side.app.same(side.app.homeWork.home, side.place) ? "Home" : "Set as home"; onClicked: side.app.setHomeWork("home", side.place) }
                    Button { compact: true; icon: "briefcase"; text: side.app.homeWork.work && side.app.same(side.app.homeWork.work, side.place) ? "Work" : "Set as work"; onClicked: side.app.setHomeWork("work", side.place) }
                }
            }

            // ── the route
            Column {
                visible: side.page === "route"
                width: parent.width
                spacing: Theme.s2
                Txt { visible: side.app.routing; text: "finding the way…"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
                Note { visible: side.app.routeError.length > 0; text: side.app.routeError; tint: Theme.orange; icon: "warning-circle" }
                Note { visible: !side.app.routing && !side.app.routes.length && !side.app.routeError.length; text: "Fill in the stops (↵ on each), pick a place and choose Directions, or right-click the map. Drag a stop's marker to move it." }
                Repeater {
                    model: side.app.routes
                    Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool here: index === side.app.routeIndex
                        width: parent.width
                        height: Theme.px(58)
                        radius: Theme.rControl
                        color: here ? Theme.selBg : ra.containsMouse ? Theme.inner : "transparent"
                        border.width: here ? 1 : 0
                        border.color: Theme.primary
                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.s3
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.s3
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.px(3)
                            Row {
                                spacing: Theme.s3
                                Txt { id: dur; text: Geo.duration(modelData.duration); font.pixelSize: Theme.fsLarge; font.weight: Theme.wHeavy; color: here ? Theme.textPrimary : Theme.textBody }
                                Txt { text: Geo.km(modelData.distance); color: Theme.textMuted; font.weight: Theme.wStrong; anchors.baseline: dur.baseline }
                                Txt { text: "arrive " + Qt.formatTime(new Date(side.app.leaveAt.getTime() + modelData.duration * 1000), "HH:mm"); color: Theme.textFaint; font.pixelSize: Theme.fsCaption; anchors.baseline: dur.baseline }
                            }
                            Txt {
                                width: parent.width; elide: Text.ElideRight
                                text: (index === 0 && side.app.routes.length > 1 ? "fastest · " : "") + modelData.legs.map(l => l.summary).filter(x => x).map(s => "via " + s).join(" · ")
                                color: Theme.textFaint; font.pixelSize: Theme.fsCaption
                            }
                        }
                        MouseArea { id: ra; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { side.app.routeIndex = index; side.app.fitRoute() } }
                    }
                }
                // the climb
                Column {
                    visible: side.app.profile.length > 1
                    width: parent.width
                    spacing: Theme.px(4)
                    Item { width: 1; height: Theme.s2 }
                    Section { width: parent.width; icon: "mountains"; text: "climb"; context: "↑ " + Math.round(side.app.climbTotals.up) + " m   ↓ " + Math.round(side.app.climbTotals.down) + " m" }
                    Canvas {
                        id: elev
                        width: parent.width
                        height: Theme.px(80)
                        readonly property var pr: side.app.profile
                        onPrChanged: requestPaint()
                        onPaint: {
                            const c = getContext("2d"), w = width, h = height, pr = elev.pr;
                            c.reset();
                            if (pr.length < 2) return;
                            const lo = Math.min(...pr.map(p => p.h)), hi = Math.max(...pr.map(p => p.h)), span = Math.max(20, hi - lo), total = pr[pr.length - 1].d;
                            const X = d => d / total * w, Y = v => h - 14 - (v - lo) / span * (h - 22);
                            c.beginPath();
                            c.moveTo(0, h - 14);
                            for (const p of pr) c.lineTo(X(p.d), Y(p.h));
                            c.lineTo(w, h - 14);
                            c.closePath();
                            c.fillStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22);
                            c.fill();
                            c.beginPath();
                            pr.forEach((p, i) => i ? c.lineTo(X(p.d), Y(p.h)) : c.moveTo(X(p.d), Y(p.h)));
                            c.strokeStyle = "" + Theme.primary;
                            c.lineWidth = 2;
                            c.stroke();
                            c.fillStyle = "" + Theme.textFaint;
                            c.font = Theme.fsMicro + "px sans-serif";
                            c.fillText(Math.round(hi) + " m", 2, Y(hi) + 10);
                            c.fillText(Math.round(lo) + " m", 2, h - 2);
                            const t = Geo.km(total);
                            c.fillText(t, w - c.measureText(t).width - 2, h - 2);
                        }
                    }
                }
                Item { width: 1; height: Theme.s2; visible: side.app.steps.length > 0 }
                Section { visible: side.app.steps.length > 0; width: parent.width; icon: "signpost"; text: "turn by turn"; context: side.app.steps.length + " steps" }
                Repeater {
                    model: side.app.steps
                    Rectangle {
                        required property var modelData
                        required property int index
                        readonly property var m: Geo.maneuver(modelData)
                        readonly property bool arrive: modelData.maneuver.type === "arrive"
                        width: parent.width
                        height: Math.max(Theme.px(40), st.implicitHeight + Theme.px(14))
                        radius: Theme.rControl
                        color: sa.containsMouse ? Theme.inner : "transparent"
                        Icon { id: si; name: parent.m.icon; size: Theme.px(16); color: parent.arrive ? Theme.tertiary : Theme.primary; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
                        Column {
                            id: st
                            anchors.left: si.right
                            anchors.leftMargin: Theme.s3
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.px(2)
                            Txt {
                                width: parent.width; wrapMode: Text.Wrap; font.pixelSize: Theme.fsSmall
                                text: parent.parent.arrive && side.app.stops[modelData.leg + 1] ? "Arrive at " + side.app.stops[modelData.leg + 1].name : parent.parent.m.text
                                font.weight: parent.parent.arrive ? Theme.wStrong : Theme.wBody
                            }
                            Txt { visible: modelData.distance > 0; text: Geo.km(modelData.distance) + " · " + Geo.duration(modelData.duration); color: Theme.textFaint; font.pixelSize: Theme.fsMicro }
                        }
                        MouseArea {
                            id: sa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { const l = modelData.maneuver.location; side.app.map.call("flyTo", l[1], l[0], Math.max(side.app.map.zoom, 17)) }
                        }
                    }
                }
            }
        }
    }

    // a row for a found or kept place
    component PlaceRow: Rectangle {
        id: r
        property string title
        property string sub
        property color subTint: Theme.textFaint
        property string icon
        property string trail
        property int number: 0
        property color tint: Theme.textMuted
        property bool selected: false
        property bool compact: false
        readonly property bool hovered: a.containsMouse
        signal clicked()
        height: compact ? Theme.px(32) : Theme.px(50)
        radius: Theme.rControl
        color: selected ? Theme.selBg : a.containsMouse ? Theme.inner : "transparent"
        border.width: selected ? 1 : 0
        border.color: Theme.primary
        Item {
            id: ri
            width: Theme.px(22); height: width
            x: Theme.px(8)
            anchors.verticalCenter: parent.verticalCenter
            Icon { visible: !r.number; anchors.centerIn: parent; name: r.icon; size: Theme.px(16); color: r.tint }
            Rectangle {
                visible: r.number > 0
                anchors.fill: parent
                radius: Theme.px(4)
                color: r.selected ? Theme.primary : "transparent"
                border.width: Theme.px(2)
                border.color: Theme.primary
                Txt { anchors.centerIn: parent; text: r.number; font.pixelSize: Theme.fsCaption; font.weight: Theme.wHeavy; color: r.selected ? Theme.primaryInk : Theme.textPrimary }
            }
        }
        Column {
            anchors.left: ri.right
            anchors.leftMargin: Theme.px(10)
            anchors.right: rt.left
            anchors.rightMargin: Theme.s2
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.px(2)
            Txt { width: parent.width; text: r.title; elide: Text.ElideRight; font.weight: Theme.wStrong }
            Txt { width: parent.width; text: r.sub; visible: text.length > 0; elide: Text.ElideRight; color: r.subTint; font.pixelSize: Theme.fsCaption }
        }
        Txt { id: rt; anchors.right: parent.right; anchors.rightMargin: Theme.px(10); anchors.verticalCenter: parent.verticalCenter; text: r.trail; color: Theme.textFaint; font.pixelSize: Theme.fsCaption }
        MouseArea { id: a; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: r.clicked() }
    }
}
