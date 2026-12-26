import QtQuick
import QtQuick.Window
import Shade
import ShadeVideo

// shade video: the picture on the left with its controls floating over it (they fade while it
// plays), chapters and what's up next on the right. mpv underneath: every format, hardware
// decoding, subtitles of every kind; it remembers where you stopped, the subtitle and the audio
// track for each file.
Window {
    id: win
    width: Store.number("video/width", 1500)
    height: Store.number("video/height", 900)
    minimumWidth: 420
    minimumHeight: 260
    visible: true
    // the window's own colour stays translucent: an opaque one makes Qt send the compositor an
    // opaque region on the next resize, which it never takes back, so the blur stays off after
    // leaving full screen. The black goes on an item instead (declared first: drawn beneath all).
    color: Theme.windowTint
    Rectangle { anchors.fill: parent; color: "black"; visible: full }
    title: (player.idle ? "" : (player.title || fileName(player.path)) + " — ") + "Video Player"

    readonly property bool full: visibility === Window.FullScreen
    property bool pip: false
    property bool showSide: Store.flag("video/side", true)
    property bool autoplay: Store.flag("video/autoplay", true)
    readonly property bool sideShown: showSide && !full && !pip && width >= Theme.px(980)

    // what plays and what comes after: the files given, else the folder's videos in order
    property var queue: []
    property int current: -1
    readonly property var videoGlobs: ["*.mp4", "*.mkv", "*.webm", "*.mov", "*.avi", "*.m4v", "*.mpg", "*.mpeg", "*.ts", "*.m2ts", "*.wmv", "*.flv", "*.ogv", "*.3gp"]
    readonly property var subGlobs: ["*.srt", "*.ass", "*.ssa", "*.vtt", "*.sub", "*.sup"]

    function channels(t) {
        const n = t ? (t["demux-channel-count"] || t["audio-channels"] || 0) : 0;
        return n === 1 ? "mono" : n === 2 ? "stereo" : n === 6 ? "5.1" : n === 8 ? "7.1" : n ? n + " ch" : "";
    }
    readonly property var langs: ({ en: "English", eng: "English", hr: "Hrvatski", hrv: "Hrvatski", scr: "Hrvatski", nl: "Nederlands", nld: "Nederlands", dut: "Nederlands",
        de: "Deutsch", deu: "Deutsch", ger: "Deutsch", fr: "Français", fra: "Français", fre: "Français", es: "Español", spa: "Español", it: "Italiano", ita: "Italiano",
        sl: "Slovenščina", slv: "Slovenščina", sk: "Slovenčina", slk: "Slovenčina", slo: "Slovenčina", cs: "Čeština", ces: "Čeština", cze: "Čeština",
        sr: "Srpski", srp: "Srpski", bs: "Bosanski", bos: "Bosanski", pt: "Português", por: "Português", pl: "Polski", pol: "Polski", ru: "Русский", rus: "Русский",
        ja: "日本語", jpn: "日本語", ko: "한국어", kor: "한국어", zh: "中文", chi: "中文", zho: "中文", sv: "Svenska", swe: "Svenska", da: "Dansk", dan: "Dansk",
        no: "Norsk", nor: "Norsk", fi: "Suomi", fin: "Suomi", hu: "Magyar", hun: "Magyar", tr: "Türkçe", tur: "Türkçe", el: "Ελληνικά", gre: "Ελληνικά", ell: "Ελληνικά" })
    function trackName(t) {
        if (!t) return "";
        const l = t.lang ? (langs[t.lang.toLowerCase()] || t.lang) : "";
        return t.title && l ? l + " · " + t.title : t.title || l || ("track " + t.id);
    }
    function fileName(p) { return p ? decodeURIComponent(p.slice(p.lastIndexOf("/") + 1)) : "" }
    function isUrl(p) { return p.indexOf("://") > 0 }
    function fmt(t) {
        t = Math.max(0, Math.floor(t || 0));
        const h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = t % 60;
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s).padStart(2, "0");
    }
    // a file: it plays, and its folder becomes the queue. More than one: just those.
    function open(paths) {
        paths = paths.filter(p => p && p.length);
        if (!paths.length) return;
        if (paths.length === 1 && !isUrl(paths[0])) {
            const p = paths[0];
            const dir = p.slice(0, p.lastIndexOf("/"));
            const all = Os.list(dir, videoGlobs);
            queue = all.indexOf(p) >= 0 ? all : [p];
            current = queue.indexOf(p);
        } else {
            queue = paths;
            current = 0;
        }
        play(current);
    }
    function play(i) {
        if (i < 0 || i >= queue.length) return;
        current = i;
        player.load(queue[i]);
        if (!isUrl(queue[i])) Store.pushRecent("video/recent", queue[i], 10);
    }
    function next() { if (current + 1 < queue.length) play(current + 1) }
    function prev() {
        if (player.position > 5 || current <= 0) player.seek(0);
        else play(current - 1);
    }
    function choose() {
        Os.run(["shade-files", "--choose", "open", "--multiple", "--title", "open videos", "--accept", "play",
                "--filters", JSON.stringify([{ name: "Videos", globs: videoGlobs }, { name: "All files", globs: ["*"] }])],
               function (code, out) {
                   if (code === -1) { toast.show("needs shade-files to pick a file; or drop one here", "warn"); return; }
                   let r = {};
                   try { r = JSON.parse(out); } catch (e) { return; }
                   if (r.paths && r.paths.length) win.open(r.paths);
               }, "", 0);
    }
    function toastShow(m, k) { toast.show(m, k) }
    // what is said: subtitles from the audio, translated, a moment found (local AI)
    Speech { id: speech; player: player; app: win }
    readonly property alias speech: speech
    Connections { target: player; function onTracksChanged() { if (!speech.tracked) { speech.tracked = true; speech.addTracks() } } }

    function addSubtitle() {
        const dir = player.path && !isUrl(player.path) ? player.path.slice(0, player.path.lastIndexOf("/")) : Os.home;
        Os.run(["shade-files", "--choose", "open", "--title", "load subtitles", "--accept", "load",
                "--filters", JSON.stringify([{ name: "Subtitles", globs: subGlobs }, { name: "All files", globs: ["*"] }]), dir],
               function (code, out) {
                   let r = {};
                   try { r = JSON.parse(out); } catch (e) { return; }
                   if (r.paths && r.paths.length) { player.command(["sub-add", r.paths[0], "select"]); toast.show("subtitles: " + win.fileName(r.paths[0]), "done") }
               }, "", 0);
    }
    function toggleFull() {
        if (pip) togglePip();
        visibility = full ? Window.Windowed : Window.FullScreen;
    }
    // picture in picture: a small floating window, pinned to every workspace, bottom right
    function togglePip() {
        if (!Os.has("hyprctl")) { toast.show("picture in picture needs Hyprland", "warn"); return; }
        if (full) visibility = Window.Windowed;
        pip = !pip;
        if (pip) {
            const w = Math.round(Screen.width * 0.28), h = Math.round(w * 9 / 16);
            const x = Screen.virtualX + Screen.width - w - 28, y = Screen.virtualY + Screen.height - h - 28;
            Os.run(["hyprctl", "--batch", "dispatch setfloating ; dispatch resizeactive exact " + w + " " + h
                    + " ; dispatch moveactive exact " + x + " " + y + " ; dispatch pin"]);
        } else {
            Os.run(["hyprctl", "--batch", "dispatch pin ; dispatch settiled"]);
        }
    }
    function screenshot() {
        const dir = Os.home + "/Pictures/Screenshots";
        Os.mkpath(dir);
        const base = (player.title || fileName(player.path) || "frame").replace(/\.[^.]+$/, "").replace(/[\/\\:*?"<>|]/g, "_");
        const file = dir + "/" + base + " " + fmt(player.position).replace(/:/g, ".") + ".png";
        player.command(["screenshot-to-file", file, "subtitles"]);
        toast.show("frame saved to Pictures/Screenshots", "done");
    }
    function speedText(s) { return (Math.round(s * 100) / 100) + "×" }

    // ── subtitle look, kept for every file
    property real subScale: Store.number("video/subScale", 1)
    property bool subBox: Store.flag("video/subBox", true)
    // the bars beside the picture: the window's own glass in a window, black full screen and in
    // picture in picture (mpv clears them to `background-color`; the stage's tint shows through)
    readonly property bool glassBars: !full && !pip
    function applyBackdrop() {
        player.set("background", "color");
        player.set("background-color", glassBars ? "#00000000" : "#FF000000");
    }
    onGlassBarsChanged: applyBackdrop()
    function applySubStyle() {
        player.set("sub-scale", subScale);
        // a box behind the text; mpv ≥ 0.38 calls it background-box, older ones opaque-box
        if (!player.set("sub-border-style", subBox ? "background-box" : "outline-and-shadow") && subBox)
            player.set("sub-border-style", "opaque-box");
    }
    onSubScaleChanged: { Store.setValue("video/subScale", subScale); applySubStyle() }
    onSubBoxChanged: { Store.setValue("video/subBox", subBox); applySubStyle() }

    // ── the controls show on movement and fade after a moment of playing
    property bool awake: true
    // a control's menu opens just above the controls, one edge lined up with its button's: the
    // right edge for a button right of the middle, else the left (Popup's margins keep it in the
    // window). One menu at a time; its button stays lit while it's open.
    function toggleMenu(menu, at) {
        const was = menu.visible
        for (const m of [subMenu, audioMenu, speedMenu]) if (m !== menu) m.close()
        if (was) { menu.close(); return }
        const p = at.mapToItem(menu.parent, 0, 0)
        menu.fromRight = p.x + at.width / 2 > menu.parent.width / 2
        menu.x = menu.fromRight ? p.x + at.width - menu.width : p.x
        menu.bottom = Qt.binding(() => controls.y - Theme.s1)
        menu.at = at
        controls.menuFor = at
        menu.open()
    }
    readonly property bool menusOpen: subMenu.opened || audioMenu.opened || speedMenu.opened || urlBox.opened
    readonly property bool controlsShown: awake || player.paused || player.idle || menusOpen || controls.hovered
    function wake() { awake = true; sleep.restart() }
    // subtitles step up out of the way while the controls show (mpv counts in 720-line units)
    function liftSubs() {
        if (stage.height < 100) return;
        const px = controlsShown && !player.idle ? controls.height + controls.anchors.bottomMargin + Theme.s3 : Theme.s4;
        player.set("sub-margin-y", Math.round(Math.min(400, Math.max(22, px / stage.height * 720))));
    }
    onControlsShownChanged: liftSubs()
    Timer { id: sleep; interval: 2500; onTriggered: win.awake = false }

    onClosing: {
        if (!player.idle) player.saveState();
        if (!full && !pip) {
            Store.setValue("video/width", width);
            Store.setValue("video/height", height);
        }
        Store.setValue("video/side", showSide);
        Store.setValue("video/autoplay", autoplay);
    }

    // ── keys (mpv's own, where it has them)
    Shortcut { sequences: Keymap.play; onActivated: { player.paused = !player.paused; win.wake() } }
    Shortcut { sequence: "Left"; onActivated: { player.seek(-5, true); win.wake() } }
    Shortcut { sequence: "Right"; onActivated: { player.seek(5, true); win.wake() } }
    Shortcut { sequence: "J"; onActivated: { player.seek(-10, true); win.wake() } }
    Shortcut { sequence: "L"; onActivated: { player.seek(10, true); win.wake() } }
    Shortcut { sequence: "Shift+Left"; onActivated: { player.seek(-60, true); win.wake() } }
    Shortcut { sequence: "Shift+Right"; onActivated: { player.seek(60, true); win.wake() } }
    Shortcut { sequence: "Up"; onActivated: { player.volume = player.volume + 5; win.wake() } }
    Shortcut { sequence: "Down"; onActivated: { player.volume = player.volume - 5; win.wake() } }
    Shortcut { sequences: Keymap.mute; onActivated: player.muted = !player.muted }
    Shortcut { sequences: Keymap.fullScreen; onActivated: win.toggleFull() }
    Shortcut { sequences: Keymap.back; onActivated: { if (win.full) win.toggleFull(); else if (win.pip) win.togglePip() } }
    Shortcut { sequence: "C"; onActivated: { player.command(["cycle", "sub"]); win.wake() } }
    Shortcut { sequence: "V"; onActivated: player.command(["cycle", "sub-visibility"]) }
    Shortcut { sequence: "A"; onActivated: { player.command(["cycle", "audio"]); win.wake() } }
    Shortcut { sequence: "Z"; onActivated: player.command(["add", "sub-delay", -0.1]) }
    Shortcut { sequence: "X"; onActivated: player.command(["add", "sub-delay", 0.1]) }
    Shortcut { sequence: "]"; onActivated: player.speed = Math.min(4, player.speed + 0.25) }
    Shortcut { sequence: "["; onActivated: player.speed = Math.max(0.25, player.speed - 0.25) }
    Shortcut { sequence: "Backspace"; onActivated: player.speed = 1 }
    Shortcut { sequence: "."; onActivated: player.command(["frame-step"]) }
    Shortcut { sequence: ","; onActivated: player.command(["frame-back-step"]) }
    Shortcut { sequence: "PgDown"; onActivated: player.command(["add", "chapter", 1]) }
    Shortcut { sequence: "PgUp"; onActivated: player.command(["add", "chapter", -1]) }
    Shortcut { sequence: "N"; onActivated: win.next() }
    Shortcut { sequence: "P"; onActivated: win.prev() }
    Shortcut { sequence: "B"; onActivated: player.command(["ab-loop"]) }
    Shortcut { sequence: "S"; onActivated: win.screenshot() }
    Shortcut { sequence: "I"; onActivated: win.togglePip() }
    Shortcut { sequences: Keymap.open; onActivated: win.choose() }
    Shortcut { sequences: Keymap.goTo; onActivated: urlBox.open() }
    Shortcut { sequences: Keymap.details; onActivated: win.showSide = !win.showSide }

    // a button on the picture: dark glass so it reads over any frame
    component Glassy: Rectangle {
        property alias icon: gb.icon
        property alias text: gb.text
        property alias checked: gb.checked
        property alias tip: gb.tip
        signal clicked()
        width: gb.implicitWidth; height: Theme.px(30); radius: Theme.rControl
        color: Qt.rgba(0.04, 0.05, 0.04, 0.62); border.width: 1; border.color: Theme.hair
        Button { id: gb; anchors.fill: parent; compact: true; onClicked: parent.clicked() }
    }

    AppKeys { anchors.fill: parent }

    DropArea {
        anchors.fill: parent
        onDropped: (d) => {
            const paths = d.urls.map(u => { const s = u.toString(); return s.startsWith("file://") ? decodeURIComponent(s.slice(7)) : s });
            const subs = paths.filter(p => /\.(srt|ass|ssa|vtt|sub)$/i.test(p));
            if (subs.length && !player.idle) { for (const s of subs) player.command(["sub-add", s, "select"]); toast.show("subtitles added", "done"); return; }
            win.open(paths);
        }
    }

    Item {
        id: root
        anchors.fill: parent
        anchors.margins: win.full || win.pip ? 0 : Theme.padX
        anchors.topMargin: win.full || win.pip ? 0 : Theme.padY

        // ── the picture
        Rectangle {
            id: stage
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: side.visible ? side.left : parent.right
            anchors.rightMargin: side.visible ? Theme.s4 : 0
            radius: win.full || win.pip ? 0 : Theme.rounding
            color: player.idle || win.glassBars ? Qt.rgba(0, 0, 0, 0.22) : "black"
            border.width: win.full || win.pip ? 0 : 1
            border.color: Theme.hair
            clip: true
            // a menu sits where its button was: when the picture changes size, close it
            onWidthChanged: { subMenu.close(); audioMenu.close(); speedMenu.close() }

            MpvItem {
                id: player
                anchors.fill: parent
                Component.onCompleted: {
                    volume = Store.number("video/volume", 100);
                    win.applySubStyle();
                    win.applyBackdrop();
                    if (startFiles.length) win.open(startFiles);
                }
                onVolumeChanged: Store.setValue("video/volume", volume)
                onEndOfFile: (reason) => { if (reason === "error") toast.show("Could not play " + win.fileName(win.queue[win.current]) + (error.length ? ": " + error : ""), "warn") }
                onEndedChanged: if (ended && win.autoplay && win.current + 1 < win.queue.length) win.next()
                onFileLoaded: { win.wake(); win.liftSubs() }
                onHeightChanged: win.liftSubs()
            }

            // movement shows the controls; a click plays or pauses, a double click goes full screen
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: win.controlsShown ? Qt.ArrowCursor : Qt.BlankCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPositionChanged: win.wake()
                onClicked: (m) => {
                    if (player.idle) return;
                    if (m.button === Qt.RightButton) { win.showSide = !win.showSide; return; }
                    clickTimer.restart();
                }
                onDoubleClicked: { clickTimer.stop(); win.toggleFull() }
                onWheel: (w) => { player.volume = player.volume + (w.angleDelta.y > 0 ? 5 : -5); win.wake() }
                Timer { id: clickTimer; interval: 220; onTriggered: { player.paused = !player.paused; win.wake() } }
            }

            // nothing playing: drop or open
            Column {
                visible: player.idle
                anchors.centerIn: parent
                spacing: Theme.s3
                width: Math.min(parent.width - Theme.s4 * 2, Theme.px(460))
                Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "film-strip"; weight: "duotone"; size: Theme.px(48); color: Theme.primary }
                Txt { anchors.horizontalCenter: parent.horizontalCenter; text: "drop a video here"; color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsTitle; font.weight: Theme.wHeavy }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.s2
                    Button { kind: "primary"; icon: "folder-open"; text: "open…"; onClicked: win.choose() }
                    Button { kind: "outline"; icon: "link"; text: "a link…"; onClicked: urlBox.open() }
                }
                Item { width: 1; height: Theme.s2; visible: recents.count > 0 }
                Txt { visible: recents.count > 0; text: "RECENT"; color: Theme.textFaint; font.family: Theme.font; font.pixelSize: Theme.fsCaption; font.weight: Theme.wStrong; font.letterSpacing: 1 }
                Repeater {
                    id: recents
                    model: Store.list("video/recent").filter(p => Os.exists(p)).slice(0, 6)
                    delegate: Rectangle {
                        required property string modelData
                        width: parent.width
                        height: Theme.px(34)
                        radius: Theme.rControl
                        color: ra.containsMouse ? Theme.hoverBg : Theme.inner
                        Icon { id: ri; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "play"; weight: "fill"; size: Theme.px(12); color: Theme.primary }
                        Txt {
                            anchors.left: ri.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.rightMargin: Theme.s3
                            anchors.verticalCenter: parent.verticalCenter
                            text: win.fileName(modelData); elide: Text.ElideMiddle
                            color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong
                        }
                        MouseArea { id: ra; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.open([modelData]) }
                    }
                }
            }

            // paused: a big play in the middle
            Rectangle {
                visible: player.paused && !player.idle
                anchors.centerIn: parent
                width: Theme.px(64); height: width; radius: width / 2
                color: Qt.rgba(0, 0, 0, 0.45)
                border.width: 1; border.color: Theme.hair
                Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: Theme.px(2); name: "play"; weight: "fill"; size: Theme.px(26); color: "white" }
            }

            // the file and the chapter, top left
            Rectangle {
                id: titleChip
                visible: !player.idle && !win.pip
                opacity: win.controlsShown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
                x: Theme.s3; y: Theme.s3
                width: Math.min(parent.width - x * 2 - topRight.width - Theme.s3, tr.implicitWidth + Theme.s3 * 2)
                height: Theme.px(30)
                radius: Theme.rControl
                color: Qt.rgba(0.04, 0.05, 0.04, 0.62)
                border.width: 1; border.color: Theme.hair
                Row {
                    id: tr
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.s3
                    spacing: Theme.s2
                    Icon { name: "film-strip"; size: Theme.px(14); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                    Txt {
                        width: Math.min(implicitWidth, titleChip.parent.width * 0.4)
                        text: (player.title || win.fileName(player.path)).replace(/\.[a-z0-9]{2,4}$/i, "")
                        elide: Text.ElideRight
                        color: Theme.textPrimary; font.family: Theme.font; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Txt {
                        visible: player.chapter >= 0 && player.chapters.length > 0
                        text: "chapter " + (player.chapter + 1) + (player.chapters[player.chapter] && player.chapters[player.chapter].title ? " · " + player.chapters[player.chapter].title : "")
                        color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.fsSmall
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
            // open, a link, the side panel: top right
            Row {
                id: topRight
                visible: !win.pip
                opacity: win.controlsShown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.s3
                spacing: Theme.px(6)
                Glassy { icon: "folder-open"; text: "open"; tip: "open videos (Ctrl+O)"; onClicked: win.choose() }
                Glassy { icon: "link"; tip: "play a link (Ctrl+L)"; onClicked: urlBox.open() }
                Glassy { icon: "queue"; text: "queue"; checked: win.showSide; visible: !win.full && win.width >= Theme.px(980); tip: "chapters and up next (Tab)"; onClicked: win.showSide = !win.showSide }
            }

            Controls {
                id: controls
                player: player
                app: win
                visible: !player.idle
                opacity: win.controlsShown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
                // full screen: a compact bar in the middle, not the screen's whole width
                width: Math.min(parent.width - anchors.bottomMargin * 2, win.full ? Theme.px(1040) : parent.width)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: win.pip ? Theme.s2 : win.full ? Theme.s4 * 2 : Theme.s3
                onSubtitles: (at) => win.toggleMenu(subMenu, at)
                onAudio: (at) => win.toggleMenu(audioMenu, at)
                onSpeed: (at) => win.toggleMenu(speedMenu, at)
            }

            SubMenu {
                id: subMenu
                player: player
                app: win
                onAboutToHide: if (controls.menuFor === at) controls.menuFor = null
            }
            AudioMenu {
                id: audioMenu
                player: player
                app: win
                onAboutToHide: if (controls.menuFor === at) controls.menuFor = null
            }
            SpeedMenu {
                id: speedMenu
                player: player
                app: win
                onAboutToHide: if (controls.menuFor === at) controls.menuFor = null
            }
            Toast { id: toast }
        }

        Side {
            id: side
            visible: win.sideShown
            player: player
            app: win
            width: Theme.px(340)
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
        }
    }

    // a link: anything mpv opens (with yt-dlp: most video sites)
    Popup {
        id: urlBox
        parent: root
        x: (root.width - width) / 2
        y: root.height / 3
        width: Math.min(root.width - Theme.s4 * 2, Theme.px(560))
        onOpened: { urlField.text = ""; urlField.input.forceActiveFocus() }
        contentItem: Column {
            spacing: Theme.s2
            Section { width: parent.width; icon: "link"; text: "play a link"; context: Os.has("yt-dlp") ? "video sites through yt-dlp" : "direct links · install yt-dlp for video sites" }
            Row {
                width: parent.width
                spacing: Theme.s2
                Field { id: urlField; width: parent.width - go.width - Theme.s2; icon: "link"; placeholder: "https://…"; onAccepted: go.clicked(); onEscaped: urlBox.close() }
                Button { id: go; kind: "primary"; text: "play"; onClicked: { if (urlField.text.trim().length) { win.open([urlField.text.trim()]); urlBox.close() } } }
            }
        }
    }
}
