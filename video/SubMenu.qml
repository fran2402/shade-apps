import QtQuick
import Shade
import ShadeVideo

// Subtitles: off or one of the tracks (embedded, or files next to the video that mpv found),
// load another file, look one up online; then the size, a box behind the text and the timing.
Menu {
    id: menu
    required property var player
    required property var app
    readonly property var subs: player.tracks.filter(t => t.type === "sub")
    readonly property var sp: app.speech
    // Translate… turns the menu to its second page, the languages (in the same popup, where it is)
    property bool picking: false
    onAboutToHide: picking = false
    icon: picking ? "translate" : "subtitles"
    title: picking ? "translate into" : "subtitles"
    context: picking ? "" : subs.length === 1 ? "1 track" : subs.length + " tracks"
    width: Theme.px(340)

    Column {
        width: parent.width
        visible: !menu.picking
        spacing: Theme.px(2)
        Pick { label: "Off"; on: menu.player.sid === false; onPicked: menu.player.set("sid", "no") }
        Repeater {
            model: menu.subs
            delegate: Pick {
                required property var modelData
                readonly property string file: modelData["external-filename"] || ""
                readonly property var tr: menu.sp.langOf(file)
                readonly property bool made: !!modelData.external && menu.sp.isMine(file)
                // made here: what it is (its language, with the flag), not the cache file's name
                label: tr ? tr.name : made ? "From the audio" : menu.app.trackName(modelData)
                flag: tr ? tr.cc : ""
                detail: tr ? "translated" : made ? "generated"
                      : modelData.external ? menu.app.fileName(file)
                      : [modelData["hearing-impaired"] ? "SDH" : "", modelData.forced ? "forced" : "", "embedded"].filter(x => x.length).join(" · ")
                on: modelData.selected === true
                removable: made
                onPicked: menu.player.set("sid", modelData.id)
                onRemoved: menu.sp.remove(modelData)
            }
        }
        // local AI: from what is said, on this machine
        Pick {
            visible: menu.sp.canSubs && !menu.sp.has
            icon: "subtitles"; ai: true
            label: menu.sp.work && menu.sp.work.what === "subs" && !menu.sp.work.error ? "Listening… " + (menu.sp.work.progress >= 0 ? Math.round(menu.sp.work.progress * 100) + "%" : menu.sp.work.status)
                 : "Generate"
            detail: menu.sp.work && menu.sp.work.what === "subs" && menu.sp.work.error ? menu.sp.work.error : "from the audio"
            onPicked: { if (menu.sp.work && menu.sp.work.what === "subs" && !menu.sp.work.error) menu.sp.stop(); else menu.sp.transcribe() }
        }
        Pick {
            id: trPick
            visible: menu.sp.canTranslateNow
            icon: "translate"; ai: true
            label: menu.sp.work && menu.sp.work.what === "translate" && !menu.sp.work.error ? "Translating… " + Math.round(menu.sp.work.progress * 100) + "%" : "Translate…"
            detail: menu.sp.work && menu.sp.work.what === "translate" && menu.sp.work.error ? menu.sp.work.error
                  : "from " + (menu.sp.sourceFile.length ? menu.app.fileName(menu.sp.sourceFile) : "the generated ones")
            onPicked: { if (menu.sp.work && menu.sp.work.what === "translate" && !menu.sp.work.error) menu.sp.stop(); else menu.picking = true }
        }
        Pick { icon: "file-text"; label: "Load a file…"; detail: ".srt .ass .vtt"; onPicked: { menu.close(); menu.app.addSubtitle() } }
        Pick {
            icon: "magnifying-glass"; label: "Search online…"; detail: "OpenSubtitles"
            onPicked: {
                const q = (menu.player.title || menu.app.fileName(menu.player.path)).replace(/\.[a-z0-9]{2,4}$/i, "").replace(/[._]/g, " ");
                Os.openUrl("https://www.opensubtitles.org/en/search2/sublanguageid-all/moviename-" + encodeURIComponent(q));
                menu.close();
            }
        }
        Item { width: 1; height: Theme.s1 }
        Divider { width: parent.width }
        Item { width: 1; height: Theme.s1 }
        Setting {
            text: "Size"
            Seg {
                implicitHeight: Theme.controlSm + Theme.px(4)
                model: [{ text: "S" }, { text: "M" }, { text: "L" }]
                currentIndex: [0.8, 1, 1.3].findIndex(s => Math.abs(s - menu.app.subScale) < 0.01)
                onActivated: (i) => menu.app.subScale = [0.8, 1, 1.3][i]
            }
        }
        Setting {
            text: "Box behind the text"
            Toggle { on: menu.app.subBox; onToggled: (v) => menu.app.subBox = v }
        }
        Setting {
            text: "Timing"
            Stepper {
                text: (menu.player.subDelay > 0 ? "+" : "") + menu.player.subDelay.toFixed(1) + " s"
                changed: Math.abs(menu.player.subDelay) > 0.01
                lessTip: "earlier (Z)"; moreTip: "later (X)"
                onLess: menu.player.command(["add", "sub-delay", -0.1])
                onMore: menu.player.command(["add", "sub-delay", 0.1])
                onReset: menu.player.set("sub-delay", 0)
            }
        }
    }

    // ── the languages: a pick starts the translation (and is remembered for next time)
    Column {
        width: parent.width
        visible: menu.picking
        spacing: Theme.px(2)
        Pick { icon: "caret-left"; label: "Back"; onPicked: menu.picking = false }
        Flickable {
            width: parent.width
            height: Math.min(langs.implicitHeight, Theme.px(34) * 9)
            contentHeight: langs.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: langs
                width: parent.width
                spacing: Theme.px(2)
                Repeater {
                    model: menu.sp.languages
                    delegate: Pick {
                        required property var modelData
                        flag: modelData.cc
                        label: modelData.name
                        on: modelData.name === menu.sp.lang
                        onPicked: { menu.sp.lang = modelData.name; menu.close(); menu.sp.translate(modelData.name) }
                    }
                }
            }
        }
    }
}
