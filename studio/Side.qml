import QtQuick
import QtQuick.Window
import Shade
import ShadeOffice
import ShadeStudio

// The panels' column: an upper one and a lower one under it, or one of them over the whole height. Which
// ones is chosen in the rail beside it. The line between them can be dragged.
Item {
    id: s
    required property var app
    property real share: Store.number("studio/split", 0.5)
    readonly property bool both: app.upper && app.lower.length > 0
    readonly property real cut: !app.lower.length ? height : !app.upper ? 0 : Math.round(Math.max(Theme.px(150), Math.min(height - Theme.px(200), height * share)))
    readonly property bool trying: s.app.filter && s.app.page !== "filter" && ["look", "type", "place", "boards", "channels", "print", "guides", "navigator", "info", "paths", "selects", "unite", "recolor"].indexOf(s.app.page) < 0
    Loader {
        id: top
        active: s.app.upper
        width: parent.width
        height: s.cut
        sourceComponent: ({ edit: edit, adjust: adjust, filter: filter, effect: effect, history: history, canvas: canvas, trial: trial, look: look, type: type, place: place, recolor: recolor, motion: motion, print: sheet,
                              stroke: stroke, fade: fade, mix: mix, unite: unite, guides: guides, swatches: swatches, brushes: brushes, navigator: navigator, info: info, paths: paths, selects: selects, trace: trace, textstyles: textstyles, assets: assets })[s.trying ? "trial" : s.app.page]
    }
    Component { id: trial; PanelPage { Trial { app: s.app } } }
    Component { id: look; LookPage { app: s.app } }
    Component { id: type; TypePage { app: s.app } }
    Component { id: place; PlacePage { app: s.app } }
    Component { id: stroke; StrokePage { app: s.app } }
    Component { id: fade; PanelPage { FadeParts { app: s.app } } }
    Component { id: mix; PanelPage { MixParts { app: s.app } } }
    Component { id: unite; PanelPage { Trial { app: s.app } UniteParts { app: s.app } Commands { app: s.app; group: "compound" } Commands { app: s.app; group: "weave" } Commands { app: s.app; group: "blend" } } }
    Component { id: guides; GuidesPage { app: s.app } }
    Component { id: swatches; KitPage { app: s.app; kind: "fill" } }
    Component { id: brushes; KitPage { app: s.app; kind: "brush" } }
    Component { id: navigator; NavPage { app: s.app } }
    Component { id: info; InfoPage { app: s.app } }
    Component { id: paths; PathPage { app: s.app } }
    Component { id: selects; SelectsPage { app: s.app } }
    Component { id: trace; TracePage { app: s.app } }
    Component { id: textstyles; StylesPage { app: s.app } }
    Component { id: assets; AssetsPage { app: s.app } }
    Component { id: recolor; RecolorPage { app: s.app } }
    Component { id: boards; BoardsPage { app: s.app } }
    Component { id: channels; ChannelsPage { app: s.app } }
    Component { id: motion; MotionPage { app: s.app } }
    Component { id: sheet; PrintPage { app: s.app } }
    Component { id: edit; EditPage { app: s.app } }
    Component { id: adjust; AdjustPage { app: s.app } }
    Component { id: filter; FilterPage { app: s.app } }
    Component { id: effect; EffectPage { app: s.app } }
    Component { id: history; HistoryPage { app: s.app } }
    Component { id: canvas; CanvasPage { app: s.app } }
    Rectangle { visible: s.both; y: s.cut; width: parent.width; height: grab.containsMouse || grab.pressed ? Theme.px(2) : 1; color: grab.containsMouse || grab.pressed ? Theme.primary : Theme.line }
    MouseArea {
        id: grab
        visible: s.both
        y: s.cut - Theme.px(5); width: parent.width; height: Theme.px(8); z: 1
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.SplitVCursor
        onPositionChanged: (m) => { if (pressed) s.share = Math.max(0.2, Math.min(0.85, mapToItem(s, 0, m.y).y / s.height)) }
        onReleased: Store.setValue("studio/split", s.share)
    }
    Layers { visible: s.app.lower === "layers"; y: s.cut + 1; width: parent.width; height: parent.height - y; app: s.app }
    Loader { active: s.app.lower === "channels" || s.app.lower === "boards"; y: s.cut + 1; width: parent.width; height: parent.height - y; sourceComponent: s.app.lower === "channels" ? channels : boards }
}
