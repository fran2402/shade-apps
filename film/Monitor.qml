import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice

// One monitor: the picture, what can be moved in it, and under it the time and the buttons to run it.
Item {
    id: m
    required property var app
    required property string which
    readonly property bool program: which === "program"
    readonly property var o: program ? (app.hasSeq ? app.seq : null) : (app.hasSource ? app.source : null)      // what it shows
    readonly property bool there: o !== null
    readonly property real frame: there ? o.fd : app.fd
    readonly property real t: program ? app.now : app.sourceNow
    readonly property real start: program ? 0 : there ? o.s : 0
    readonly property real end: program ? (there ? o.end : 0) : there ? o.e : 0
    readonly property bool runs: app.clock.playing === which
    readonly property bool front: app.active_ === which
    readonly property var units: there ? { fd: o.fd, base: o.base, startFrame: o.startFrame || 0, drop: o.drop === true } : ({ fd: app.fd, base: 25, startFrame: 0, drop: false })
    readonly property real ratio: there && o.w && o.h ? o.w / o.h : 16 / 9
    property real zoom: 0                   // 0: as large as fits
    property real panX: 0
    property real panY: 0
    property bool guides: Store.flag("film/guides", false)
    onGuidesChanged: Store.setValue("film/guides", guides)
    property bool cams: false               // the cameras of a multi-camera clip, to choose from
    readonly property bool camsHere: program && there && Array.from(app.seq.video).some(tr => Array.from(tr.clips).some(c => c.cam && c.s <= t && t < c.s + c.d))
    function mark(id) { app.run("markers." + id, { target: which }) }
    // everywhere there is to go
    function goTo(from) {
        const a = app, w = { target: which }, q = program;
        a.menuAt(from, 0, 0, [
            a.item("in", "arrow-line-left", "markers.goToIn", w, { enabled: o["in"] !== null }), a.item("out", "arrow-line-right", "markers.goToOut", w, { enabled: o.out !== null }),
            a.item("previous marker", "bookmark-simple", "markers.goPrev", w), a.item("next marker", "bookmark-simple", "markers.goNext", w), null,
            q ? a.item("previous gap", "caret-left", "sequence.goToPrevGap") : undefined, q ? a.item("next gap", "caret-right", "sequence.goToNextGap") : undefined,
            q ? a.item("selected clip start", "skip-back", "playhead.selectedClipStart", undefined, { enabled: a.sel.clips.length > 0 }) : undefined,
            q ? a.item("selected clip end", "skip-forward", "playhead.selectedClipEnd", undefined, { enabled: a.sel.clips.length > 0 }) : undefined, q ? null : undefined,
            q ? a.item("match frame", "film-strip", "sequence.matchFrame") : a.item("reverse match frame", "rows", "sequence.reverseMatchFrame"), null,
            { text: "split in and out points…", icon: "crosshair", run: () => Qt.callLater(() => a.menuAt(from, 0, 0, [["VideoIn", "video in"], ["VideoOut", "video out"], ["AudioIn", "audio in"], ["AudioOut", "audio out"]].map(m => ({ text: m[1], icon: "crosshair", run: () => a.run("markers.goToSplit" + m[0], w) })))) },
            { text: "set video in", icon: "eye", run: () => a.run("markers.markSplitVideoIn", w) }, { text: "set video out", icon: "eye", run: () => a.run("markers.markSplitVideoOut", w) },
            { text: "set audio in", icon: "speaker-high", run: () => a.run("markers.markSplitAudioIn", w) }, { text: "set audio out", icon: "speaker-high", run: () => a.run("markers.markSplitAudioOut", w) },
            { text: "clear in and out", icon: "x", key: a.keyOf("markers.clearInOut"), run: () => a.run("markers.clearInOut", w) }]);
    }
    // the picture on a screen of its own
    function sendAway(at) {
        const a = app, l = [];
        for (const s of Array.from(Qt.application.screens)) { if (a.screen && s.name === a.screen.name) continue; for (const w of camsHere ? [["program", "program"], ["cameras", "multicam view"]] : [["program", "program"]]) l.push({ text: w[1] + " on " + (s.model || s.name), raw: false, icon: w[0] === "cameras" ? "squares-four" : "monitor", run: () => { a.awayScreen = s; a.away = w[0] } }) }
        a.menuAt(at, 0, 0, l);
    }
    function step(n) { app.seek(Math.max(start, Math.min(end - (program ? 0 : frame), t + n * frame)), which) }

    Rectangle {
        id: stage
        width: parent.width; height: parent.height - (m.app.full ? 0 : under.height + Theme.px(4))
        radius: m.app.full ? 0 : Theme.rounding
        color: m.app.full ? "black" : Qt.rgba(0, 0, 0, 0.28)
        border.width: m.app.full ? 0 : 1
        border.color: m.front && m.app.sourceShown ? Theme.soft(Theme.primary, 0.7) : Theme.hair
        clip: true
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.MiddleButton; property point was; onPressed: (e) => { was = Qt.point(e.x, e.y); m.app.front = m.which; m.app.back(true) }
            onPositionChanged: (e) => { if (m.zoom > 0) { m.panX += e.x - was.x; m.panY += e.y - was.y; was = Qt.point(e.x, e.y) } }
            onDoubleClicked: m.app.toggle(m.which)
            onWheel: (w) => {
                if (w.modifiers & Qt.ControlModifier) { const fit = pic.fitW / m.o.w, z = (m.zoom || fit) * (w.angleDelta.y > 0 ? 1.15 : 1 / 1.15); m.zoom = z <= fit ? 0 : Math.min(8, z); if (!m.zoom) { m.panX = 0; m.panY = 0 } }
                else m.step(w.angleDelta.y > 0 ? -1 : 1);
            } }
        Item {
            id: pic
            readonly property real room: m.app.full ? 0 : Theme.px(10)
            readonly property real fitW: Math.max(16, Math.min(stage.width - 2 * room, (stage.height - 2 * room) * m.ratio))
            width: Math.round(m.zoom > 0 ? m.o.w * m.zoom : fitW); height: Math.round(width / m.ratio)
            x: Math.round((stage.width - width) / 2 + m.panX); y: Math.round((stage.height - height) / 2 + m.panY)
            visible: m.there
            readonly property real k: m.there && m.o.w ? width / m.o.w : 1         // window pixels in one of the film's
            Rectangle { anchors.fill: parent; color: "black" }
            Shot {
                id: shot
                anchors.fill: parent
                office: m.app.engine
                key: m.there && m.visible ? m.which : ""
                arg: ({ draw: m.which, w: Math.round(Math.min(m.o ? m.o.w || 1920 : 16, parent.width * Screen.devicePixelRatio)), h: Math.round(Math.min(m.o ? m.o.h || 1080 : 16, parent.height * Screen.devicePixelRatio)) })
            }
            // a sound on its own is shown as what it sounds like
            Wave { visible: !m.program && m.there && !m.o.video; anchors.fill: parent; anchors.topMargin: parent.height * 0.25; anchors.bottomMargin: parent.height * 0.25; office: visible ? m.app.engine : null; item: visible ? m.o.media : 0; from: m.start / m.app.second; span: Math.max(0.01, (m.end - m.start) / m.app.second); color: m.app.kindInk("audio") }
            Rectangle { visible: !m.program && m.there && !m.o.video; x: (m.t - m.start) / Math.max(1, m.end - m.start) * parent.width; width: Theme.px(2); height: parent.height; color: Theme.primary }
            Item {
                visible: m.guides
                anchors.fill: parent
                Repeater { model: [0.9, 0.8]; delegate: Rectangle { required property var modelData; anchors.centerIn: parent; width: parent.width * modelData; height: parent.height * modelData; color: "transparent"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.45) } }
                Repeater { model: 2; delegate: Item { required property int index; anchors.fill: parent; Rectangle { x: parent.width * (index + 1) / 3; width: 1; height: parent.height; color: Qt.rgba(1, 1, 1, 0.22) } Rectangle { y: parent.height * (index + 1) / 3; height: 1; width: parent.width; color: Qt.rgba(1, 1, 1, 0.22) } } }
            }
            Loader { anchors.fill: parent; active: m.program && !m.runs && !m.app.full && !m.cams && m.app.hasClip && m.app.clip.video === true; sourceComponent: Handles { app: m.app; k: pic.k } }
            Loader { anchors.fill: parent; active: m.cams && m.camsHere; sourceComponent: Cameras { app: m.app } }
        }
        Column {
            visible: !m.there
            anchors.centerIn: parent
            spacing: Theme.s2
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "monitor-play"; size: Theme.px(34); color: Theme.textFaint }
            Txt { anchors.horizontalCenter: parent.horizontalCenter; text: "Drag a clip here or onto the timeline to start"; color: Theme.textMuted }
        }
        // whose picture it is, where there are two
        Row {
            visible: m.app.sourceShown && !m.app.full
            x: Theme.s2; y: Theme.s2; spacing: Theme.px(4)
            Rectangle { width: who.width + Theme.s3; height: Theme.px(22); radius: Theme.rControl; color: Qt.rgba(0, 0, 0, 0.55); Txt { id: who; anchors.centerIn: parent; width: Math.min(implicitWidth, stage.width - Theme.px(80)); elide: Text.ElideMiddle; text: m.program ? (m.there ? m.o.name || "Program" : "Program") : m.there ? m.o.name : ""; textFormat: Text.PlainText; color: "white"; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong } }
        }
        SmallButton { visible: !m.program; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.px(6); icon: "x"; tip: "close clip"; onClicked: { if (m.runs) m.app.stop(); m.app.showSource = false } }
        // another way to look at the film, over it
        Loader {
            anchors.fill: parent; anchors.margins: 1
            active: m.program && m.there && !m.app.full && (m.app.slipping !== null || m.app.view.length > 0)
            sourceComponent: m.app.slipping !== null ? slip : m.app.view === "trim" ? trim : compare
            Component { id: slip; Slip { app: m.app; of: m.app.slipping || ({ clip: 0, delta: 0 }) } }
            Component { id: trim; Trim { app: m.app; onDone: Qt.callLater(() => { m.app.view = "" }) } }
            Component { id: compare; Compare { app: m.app; onDone: m.app.view = "" } }
        }
    }

    Item {
        id: under
        visible: !m.app.full
        anchors.bottom: parent.bottom
        width: parent.width; height: scrub.height + Theme.px(34)
        // a clip has no timeline of its own: here it is
        Item {
            id: scrub
            visible: !m.program
            width: parent.width; height: m.program ? 0 : Theme.px(20)
            readonly property real all: Math.max(1, m.end - m.start)
            function xOf(v) { return (v - m.start) / all * width }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.px(8); radius: Theme.px(3); color: Theme.inner }
            Rectangle { visible: m.there && !m.program && (m.o["in"] !== null || m.o.out !== null); x: scrub.xOf(m.o && m.o["in"] !== null && m.o["in"] !== undefined ? m.o["in"] : m.start); width: scrub.xOf(m.o && m.o.out !== null && m.o.out !== undefined ? m.o.out + m.frame : m.end) - x; anchors.verticalCenter: parent.verticalCenter; height: Theme.px(8); radius: Theme.px(3); color: Theme.soft(Theme.primary, 0.5) }
            Repeater { model: m.program || !m.there ? [] : m.o.markers; delegate: Rectangle { required property var modelData; x: scrub.xOf(modelData.s) - width / 2; width: Theme.px(4); height: Theme.px(12); radius: Theme.px(1); anchors.verticalCenter: parent.verticalCenter; color: m.app.tone(modelData.color) } }
            Rectangle { x: scrub.xOf(m.t) - width / 2; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(3); height: Theme.px(18); radius: Theme.px(1); color: Theme.primary }
            MouseArea { anchors.fill: parent; preventStealing: true; cursorShape: Qt.PointingHandCursor; function go(e) { m.app.seek(m.app.snapFrame(m.start + Math.max(0, Math.min(1, e.x / width)) * (scrub.all - m.frame), m.frame), "source") } onPressed: (e) => go(e); onPositionChanged: (e) => go(e) }
        }
        Item {
            id: keysRow
            anchors.bottom: parent.bottom
            width: parent.width; height: Theme.px(30)
            readonly property bool tight: width < Theme.px(560)
            ValueBox {
                id: at
                anchors.verticalCenter: parent.verticalCenter
                size: Theme.fsBody
                height: Theme.px(26)
                name: "time"
                color: "transparent"
                ink: m.runs ? Theme.primary : Theme.textPrimary
                text: m.app.tc(m.t, m.program ? undefined : m.units)
                onTyped: (n, text) => { const v = m.app.readTime(text, m.t, m.program ? undefined : m.units); if (!isNaN(v)) m.app.seek(v, m.which) }
            }
            Row {
                anchors.centerIn: parent
                spacing: Theme.px(1)
                component B: IconButton { compact: true; width: Theme.px(30); height: Theme.px(28); color: checked ? Theme.selBg : hovered ? Theme.hoverBg : "transparent" }
                B { visible: !keysRow.tight; icon: "bookmark-simple"; enabled: m.there; tip: "add marker (M)"; onClicked: m.app.run("markers.add", { target: m.which }) }
                B { icon: "arrow-line-left"; enabled: m.there; tip: "set in point (I)"; checked: m.there && m.o["in"] !== null && m.o["in"] !== undefined; onClicked: m.mark("markIn") }
                B { icon: "arrow-line-right"; enabled: m.there; tip: "set out point (O)"; checked: m.there && m.o.out !== null && m.o.out !== undefined; onClicked: m.mark("markOut") }
                B { visible: !keysRow.tight; icon: "skip-back"; enabled: m.there; tip: m.program ? "previous cut (Up)" : "go to start"; onClicked: m.program ? m.app.run("playhead.prevEdit") : m.app.seek(m.start, m.which) }
                B { icon: "caret-left"; enabled: m.there; tip: "previous frame (Left)"; onClicked: m.step(-1) }
                Button { width: Theme.px(44); height: Theme.px(28); compact: true; enabled: m.there; kind: m.front ? "primary" : "plain"; icon: m.runs ? "pause" : "play"; iconSize: Theme.px(16); tip: m.runs ? "stop (Space)" : "play (Space). J, K and L: reverse, stop, forward"; onClicked: m.app.toggle(m.which) }
                B { icon: "caret-right"; enabled: m.there; tip: "next frame (Right)"; onClicked: m.step(1) }
                B { visible: !keysRow.tight; icon: "skip-forward"; enabled: m.there; tip: m.program ? "next cut (Down)" : "go to end"; onClicked: m.program ? m.app.run("playhead.nextEdit") : m.app.seek(m.end - m.frame, m.which) }
                B { visible: !keysRow.tight; icon: "repeat"; checked: m.app.looping; tip: "loop"; onClicked: m.app.looping = !m.app.looping }
                B { visible: !m.program; icon: "arrow-elbow-down-right"; enabled: m.there && m.app.hasSeq; tip: "insert (,)"; onClicked: m.app.run("source.insert", {}) }
                B { visible: !m.program; icon: "arrow-line-down"; enabled: m.there && m.app.hasSeq; tip: "overwrite (.)"; onClicked: m.app.run("source.overwrite", {}) }
                B { visible: m.program && !keysRow.tight; icon: "arrow-square-out"; enabled: m.there && (m.o["in"] !== null || m.o.out !== null); tip: "extract in to out ('), lift (;)"; onClicked: m.app.run("sequence.extract") }
                B { visible: m.program && !keysRow.tight; icon: "scissors"; enabled: m.there; checked: m.app.view === "trim"; tip: m.app.tipOf("trim edit", "trim.edit"); onClicked: m.app.view === "trim" ? m.app.view = "" : m.app.trim() }
                B { visible: m.program && !keysRow.tight; icon: "columns"; enabled: m.there; checked: m.app.view === "compare"; tip: "comparison view"; onClicked: m.app.view = m.app.view === "compare" ? "" : "compare" }
                B { id: goes; icon: "crosshair"; enabled: m.there; tip: "go to"; onClicked: m.goTo(goes) }
                B { visible: m.program && m.camsHere; icon: "squares-four"; checked: m.cams; tip: "multicam view"; onClicked: m.cams = !m.cams }
            }
            Row {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(2)
                Txt { visible: !keysRow.tight; anchors.verticalCenter: parent.verticalCenter; rightPadding: Theme.s2; text: m.there ? m.app.tc(m.program ? m.end : m.end - m.start, { fd: m.frame, base: m.units.base, startFrame: 0, drop: m.units.drop }) : ""; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
                SmallButton {
                    id: how
                    icon: "dots-three"; tip: "monitor settings"
                    onClicked: {
                        const a = m.app, q = (n, v) => ({ text: n, icon: a.quality === v ? "check" : "", run: () => a.quality = v }), z = (n, v) => ({ text: n, icon: m.zoom === v ? "check" : "", run: () => { m.zoom = v; m.panX = 0; m.panY = 0 } });
                        a.menuAt(how, 0, 0, [q("full resolution", 100), q("half resolution", 50), q("quarter resolution", 25), null, z("fit", 0), z("zoom 50%", 0.5 / Screen.devicePixelRatio), z("zoom 100%", 1 / Screen.devicePixelRatio), null,
                            { text: m.guides ? "hide guides" : "show guides", icon: "=panelguides", run: () => m.guides = !m.guides },
                            { text: "export frame…", icon: "camera", enabled: m.there, run: () => a.chooseSave("export frame", (m.o.name || "frame").replace(/\.[^.]*$/, "") + ".png", ["*.png", "*.jpg", "*.tif"], (f) => a.run("file.exportFrame", { path: f, target: m.which, format: /\.jpe?g$/i.test(f) ? "jpeg" : /\.tiff?$/i.test(f) ? "tiff" : "png" }, () => a.say("saved as " + a.fileName(f), "done"))) },
                            a.item("audio scrubbing", "waveform", "audio.toggleScrubbing"),
                            { text: "full screen", icon: "arrows-out-simple", key: "F", run: () => a.visibility = Window.FullScreen },
                            m.program ? { text: a.away.length ? "close second display" : "show on second display…", icon: "monitor", enabled: a.away.length > 0 || Qt.application.screens.length > 1, run: () => { if (a.away.length) a.away = ""; else Qt.callLater(() => m.sendAway(how)) } } : undefined,
                            m.program ? { text: "render in to out", icon: "gauge", key: a.keyOf("sequence.renderEffectsInToOut"), run: () => a.run("sequence.renderEffectsInToOut") } : undefined,
                            { text: a.switches.proxies ? "use original media" : "use proxies", icon: "gauge", run: () => a.look("media.toggleProxies", {}) }]);
                    }
                }
            }
        }
    }
}
