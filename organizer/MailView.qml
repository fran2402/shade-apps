import QtQuick
import QtWebEngine
import Shade

// A message's text through Chromium, as Gmail shows it: an HTML message on a white page in its
// own fonts and colours, plain text in the theme with its links live; the quoted earlier messages
// behind •••. As tall as what it shows (the reader scrolls, not the page), shrunk to fit when the
// message is wider than the pane. Nothing in the message runs: no scripts, links go out
// (linkClicked), pictures from the web only when `remote` says so.
Item {
    id: mv
    property string body: ""              // a fragment from the helper (html or textHtml)
    property bool paper: false            // an HTML message laid out as a page: a white page of its own
    property bool themed: false           // an HTML message that's text: in the theme's colours and font
    property bool remote: false
    property string base: ""              // file:// URL of the message's parts folder: the page is written there
    readonly property string hoveredLink: web.hovered
    signal linkClicked(string url)

    implicitHeight: Math.max(Theme.px(40), web.height)

    // this pane's scale; a message wider than the pane shrinks further (fit)
    readonly property real baseZoom: Theme.px(1000) / 1000
    property real fit: 1
    property bool measured: false

    function css(c) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + c.a.toFixed(3) + ")" }
    function page() {
        const net = remote ? " https: http:" : "";
        const csp = "default-src 'none'; img-src file: data:" + net + "; style-src 'unsafe-inline'" + net
                  + "; font-src file: data:" + net + "; media-src file: data:";
        // shade's three weights: SemiBold is the lightest, also where a message asks for normal or
        // light (a family without these faces falls through to the font itself)
        const face = (range, name) => "@font-face{font-family:'shade text';font-weight:" + range + ";src:local('" + Theme.font + " " + name + "')}";
        const font = "'shade text','" + Theme.font + "', sans-serif";
        const style =
            face("1 600", "SemiBold") + face("700", "Bold") + face("800 1000", "ExtraBold")
          + "html,body{margin:0;padding:0;height:auto!important;min-height:0!important;background:transparent;overflow:hidden}"
          + "body{font:600 " + (Theme.fsBase + 1) + "px/1.55 " + font + ";color:" + css(Theme.textBody) + ";word-wrap:break-word}"
          + ".shade-paper{background:#fff;color:#222;border-radius:8px;padding:18px 22px;font:14px/1.45 Arial,Helvetica,sans-serif}"
          + ".shade-paper a{color:#1a73e8}"
          + ".shade-text{white-space:pre-wrap;padding:2px 0}"
          + ".shade-text a{color:" + css(Theme.primary) + ";text-decoration:none}"
          + ".shade-text a:hover{text-decoration:underline}"
          + "details.shade-quote>summary{list-style:none;display:inline-block;margin:10px 0 6px;padding:0 8px;height:14px;line-height:6px;"
          +   "border-radius:7px;cursor:pointer;font:bold 13px/7px Arial,sans-serif;letter-spacing:1px;user-select:none;"
          +   (paper ? "background:#e8eaed;color:#444;border:1px solid #dadce0}" : "background:" + css(Theme.inner) + ";color:" + css(Theme.textMuted) + ";border:1px solid " + css(Theme.hair) + "}")
          + "details.shade-quote>summary::-webkit-details-marker{display:none}"
          + "details.shade-quote>summary:hover{filter:brightness(" + (paper ? 0.94 : 1.4) + ")}"
          + "details.shade-quote[open]{display:block}"
          + (paper ? "" : "details.shade-quote{color:" + css(Theme.textFaint) + "}")
          + ".shade-themed,.shade-themed *{color:" + css(Theme.textBody) + "!important;background-color:transparent!important;font-family:" + font + "!important}"
          + ".shade-themed pre,.shade-themed code,.shade-themed tt{font-family:" + font + "!important;white-space:pre-wrap}"
          + ".shade-themed a,.shade-themed a *{color:" + css(Theme.primary) + "!important;text-decoration:none}"
          + ".shade-themed a:hover{text-decoration:underline}"
          + ".shade-themed b,.shade-themed strong,.shade-themed h1,.shade-themed h2,.shade-themed h3{color:" + css(Theme.textPrimary) + "!important}"
          + ".shade-themed blockquote{border-left:2px solid " + css(Theme.hair) + "!important;margin-left:4px;padding-left:10px}"
          + ".shade-themed img[src='']{display:none}"           // a picture from the web held back: no broken-image box
          + ".shade-themed hr{border:0;border-top:1px solid " + css(Theme.hair) + "}"
          + "::selection{background:" + css(Theme.soft(Theme.primary, 0.4)) + "}";
        return "<!DOCTYPE html><html><head><meta charset='utf-8'><meta http-equiv='Content-Security-Policy' content=\"" + csp + "\">"
             + "<style>" + style + "</style></head><body>"
             + (paper ? "<div class='shade-paper'>" + body + "</div>" : themed ? "<div class='shade-themed'>" + body + "</div>" : body) + "</body></html>";
    }
    // From a file, not loadHtml: that goes through a data: URL, which Chromium caps at 2 MB (a
    // newsletter with pictures inlined passes that).
    property int loads: 0
    function show() {
        measured = false;
        fit = 1;
        web.height = Theme.px(40);
        settle.stop();
        if (!body.length || !base.length) { web.url = "about:blank"; return }
        const file = base.replace(/^file:\/\//, "") + "view.html";
        if (!Os.write(file, page())) { console.warn("organizer: can't write " + file); return }
        web.url = base + "view.html?" + (++loads);
    }
    // the page didn't say how tall it is (or didn't load): show it anyway, as tall as Chromium says
    Timer {
        id: settle
        interval: 1200
        onTriggered: if (!mv.measured) { web.height = Math.max(Theme.px(40), Math.min(30000, web.contentsSize.height)); mv.measured = true }
    }
    onBodyChanged: Qt.callLater(show)          // a new message changes these together: one load
    onPaperChanged: Qt.callLater(show)
    onThemedChanged: Qt.callLater(show)
    onRemoteChanged: Qt.callLater(show)
    onWidthChanged: if (measured) { fit = 1 }       // try the full size again; the page says if it overflows

    // The page reports its size through its title, from a script in a world of our own (the
    // message's scripts don't run): height, how wide it wants to be, how wide it is.
    readonly property string watcher: "(() => { const r = () => { const b = document.body; if (!b) return;"
        + " document.title = 'm:' + Math.ceil(b.scrollHeight) + ':' + document.documentElement.scrollWidth + ':' + window.innerWidth; };"
        + " new ResizeObserver(r).observe(document.body); r(); })()"

    WebEngineView {
        id: web
        property string hovered: ""
        width: parent.width
        height: Theme.px(40)
        opacity: mv.measured ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 90 } }
        backgroundColor: "transparent"
        zoomFactor: mv.baseZoom * mv.fit
        activeFocusOnPress: false              // the app's keys (R, E, S…) keep working
        settings.javascriptEnabled: false
        settings.javascriptCanOpenWindows: false
        settings.pluginsEnabled: false
        settings.localContentCanAccessRemoteUrls: mv.remote
        settings.localContentCanAccessFileUrls: true
        settings.autoLoadImages: true
        settings.focusOnNavigationEnabled: false
        settings.showScrollBars: false

        onLoadingChanged: (r) => {
            if (r.status === WebEngineView.LoadSucceededStatus || r.status === WebEngineView.LoadFailedStatus) {
                if (r.status === WebEngineView.LoadSucceededStatus)
                    runJavaScript(mv.watcher, WebEngineScript.ApplicationWorld);
                else
                    console.warn("organizer: the message didn't load: " + r.errorString);
                settle.restart();
            }
        }
        // Chromium's renderer gone (crashed, killed): a new one, with the message again
        onRenderProcessTerminated: (status, code) => { console.warn("organizer: renderer ended (" + status + ", " + code + ")"); Qt.callLater(mv.show) }
        onTitleChanged: {
            const p = title.split(":");
            if (p[0] !== "m" || p.length < 4) return;
            const h = +p[1], sw = +p[2], iw = +p[3];
            if (sw > iw + 1 && mv.fit > 0.36) {           // wider than the pane: shrink to fit, then measure again
                mv.fit = Math.max(0.35, mv.fit * iw / sw);
                return;
            }
            height = Math.min(30000, Math.ceil(h * zoomFactor));
            mv.measured = true;
        }
        onNavigationRequested: (request) => {
            if (request.navigationType === WebEngineNavigationRequest.LinkClickedNavigation) {
                request.action = WebEngineNavigationRequest.IgnoreRequest;
                const u = request.url.toString();
                if (!u.startsWith(mv.base + "view.html"))      // a #jump inside the message: nowhere to go
                    mv.linkClicked(u);
            }
        }
        onNewWindowRequested: (request) => mv.linkClicked(request.requestedUrl.toString())
        onLinkHovered: (url) => hovered = url.toString()
        onContextMenuRequested: (request) => request.accepted = true      // no right-click menus
    }

    function copy() { web.triggerWebAction(WebEngineView.Copy) }
}
