import QtQuick
import QtWebEngine
import QtWebChannel
import Shade

// A vector map: MapLibre GL in a web view, over OpenFreeMap's vector tiles (light styles, no key;
// web/map.js). call("fn", args…) drives it (queued until the page is up); what happens on it comes
// back as signals (tiles are cached by the app's default web profile, ~/.cache/<app>/QtWebEngine) and the live view (lat, lon, zoom, bearing, pitch, bounds). An app needing
// Chromium must call QtWebEngineQuick::initialize() and use the OpenGL scene graph (main.cpp).
// extraScripts: pages of the app's own (qrc URLs) loaded into the map, before any call runs.
Item {
    id: wm
    property string mapStyle: "liberty"            // liberty · bright · positron · satellite
    property real startLat: 30
    property real startLon: 0
    property real startZoom: 3
    property bool rotate: true
    property var extraScripts: []

    property real lat: startLat
    property real lon: startLon
    property real zoom: startZoom
    property real bearing: 0
    property real pitch: 0
    property var bounds: null                      // { s, w, n, e }
    property real pointerLat: NaN
    property real pointerLon: NaN
    readonly property real metersPerPixel: 40075016.686 * Math.cos(lat * Math.PI / 180) / (512 * Math.pow(2, zoom))
    property bool ready: false

    signal clicked(real lat, real lon, var poi)
    signal markerClicked(string group, string id)
    signal markerHovered(string group, string id, bool on)
    signal markerDragged(string group, string id, real lat, real lon)
    signal settled()                               // the view stopped moving
    signal event(var e)                            // anything else (from extra scripts)

    property var queue: []
    property int extrasLeft: 0
    function call(fn) {
        const msg = { fn: fn, args: Array.prototype.slice.call(arguments, 1) };
        if (!ready) { queue.push(msg); return; }
        view.runJavaScript("shade.call(" + JSON.stringify(msg) + ")");
    }
    onMapStyleChanged: call("setStyle", mapStyle)

    function handle(e) {
        switch (e.type) {
        case "hello":
            view.runJavaScript("shade.call(" + JSON.stringify({ fn: "init", args: [{
                lat: startLat, lon: startLon, zoom: startZoom, style: mapStyle, rotate: rotate,
                accent: "" + Theme.primary, ink: "" + Theme.primaryInk, font: Theme.font }] }) + ")");
            extrasLeft = extraScripts.length;
            for (const u of extraScripts)
                view.runJavaScript("(function(){var s=document.createElement('script');s.onload=s.onerror=function(){shade.send('extra')};s.src=" + JSON.stringify("" + u) + ";document.body.appendChild(s)})()");
            if (!extrasLeft) flush();
            break;
        case "extra": if (--extrasLeft <= 0) flush(); break;
        case "move": case "view":
            lat = e.lat; lon = e.lon; zoom = e.zoom; bearing = e.bearing; pitch = e.pitch;
            bounds = { s: e.s, w: e.w, n: e.n, e: e.e };
            if (e.type === "view") settled();
            break;
        case "click": clicked(e.lat, e.lon, e.poi); break;
        case "pointer": pointerLat = e.out ? NaN : e.lat; pointerLon = e.out ? NaN : e.lon; break;
        case "marker": markerClicked(e.group, e.id); break;
        case "markerHover": markerHovered(e.group, e.id, e.on); break;
        case "markerDrag": markerDragged(e.group, e.id, e.lat, e.lon); break;
        default: event(e);
        }
    }
    function flush() {
        ready = true;
        const q = queue;
        queue = [];
        for (const msg of q) view.runJavaScript("shade.call(" + JSON.stringify(msg) + ")");
    }

    QtObject {
        id: bridge
        WebChannel.id: "bridge"
        function event(json) { try { wm.handle(JSON.parse(json)); } catch (err) { console.warn("WebMap:", err); } }
    }
    WebChannel { id: channel; registeredObjects: [bridge] }

    WebEngineView {
        id: view
        anchors.fill: parent
        url: "qrc:/Shade/web/map.html"
        backgroundColor: "#f2efe9"
        webChannel: channel
        settings.localContentCanAccessRemoteUrls: true
        settings.javascriptCanOpenWindows: false
        settings.focusOnNavigationEnabled: false
        settings.showScrollBars: false
        onJavaScriptConsoleMessage: (level, message, line, source) => { if (level > 0) console.warn("map page:", message, source + ":" + line) }
        // links (the credits) open in the browser
        onNewWindowRequested: request => Qt.openUrlExternally(request.requestedUrl)
        onNavigationRequested: request => {
            if (request.url.toString().startsWith("qrc:")) return;
            request.reject();
            Qt.openUrlExternally(request.url);
        }
    }
}
