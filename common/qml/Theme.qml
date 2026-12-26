pragma Singleton
import QtQuick
import Shade   // the C++ types (WallPalette): a file in qml/ only sees its own folder implicitly

// The shell's Glass + Pal tokens. Color roles follow the wallpaper through WallPalette (the same
// wallcolors.py the bar runs); until it answers they are One Dark's, like Pal.qml.
QtObject {
    readonly property var p: WallPalette.colors

    // interface scale (Ctrl+Alt+= / - / 0, see AppKeys); every size below goes through px()
    readonly property real scale: Store.uiScale
    function px(n) { return Math.round(n * scale) }
    function c(key, fallback) { return (p && p[key]) ? p[key] : fallback }

    // accents
    readonly property color primary: c("primary", "#61afef")
    readonly property color primaryInk: c("primaryInk", "#1e2127")
    readonly property color secondary: c("secondary", "#56b6c2")
    readonly property color tertiary: c("tertiary", "#c678dd")
    readonly property color tertiaryInk: c("tertiaryInk", "#1e2127")
    readonly property color primaryDim: c("primaryDim", "#4d8fc4")
    readonly property color secondaryDim: c("secondaryDim", "#4a9aa4")
    readonly property color tertiaryDim: c("tertiaryDim", "#a35fb8")
    readonly property var accents: [primary, tertiary, secondary, primaryDim, tertiaryDim, secondaryDim]

    // local AI: the tertiary role and nothing else marks what a model wrote or suggests (the
    // app colours never mean AI). Edge of a suggestion · edge of an AI card · source chips and
    // highlights · fill of a suggestion. Accepted, a thing drops these and looks like the app's own.
    // Fixed orchid, apart from the wallpaper's colours (Material You never changes it), so a
    // suggestion can't be mistaken for the app's own accent
    readonly property color ai: "#e2a6d6"
    readonly property color aiInk: "#2b1528"
    readonly property color aiEdge: Qt.rgba(ai.r, ai.g, ai.b, 0.62)
    readonly property color aiCardEdge: Qt.rgba(ai.r, ai.g, ai.b, 0.32)
    readonly property color aiChip: Qt.rgba(ai.r, ai.g, ai.b, 0.16)
    readonly property color aiFill: Qt.rgba(ai.r, ai.g, ai.b, 0.06)

    // status
    readonly property color red: c("red", "#e06c75")
    readonly property color orange: c("orange", "#d19a66")
    readonly property color yellow: c("yellow", "#e5c07b")
    readonly property color green: c("green", "#98c379")

    // neutrals
    readonly property color textPrimary: c("textPrimary", "#d7dae0")
    readonly property color textBody: c("textBody", "#abb2bf")
    readonly property color textMuted: c("textMuted", "#9da5b4")
    readonly property color textFaint: c("textFaint", "#7f848e")
    readonly property color tick: c("tick", "#5c6370")
    readonly property color divider: c("divider", "#4b5263")
    readonly property color line: c("line", "#3e4451")
    readonly property color base: c("base", "#1e2127")
    readonly property color solidRaised: c("solidRaised", "#21252b")

    // glass surfaces (Glass.qml)
    readonly property color panel: Qt.rgba(33 / 255, 37 / 255, 43 / 255, 0.02)
    // a Window's color is its clear color and reaches the compositor as is, not premultiplied:
    // Window { color: Theme.panel } would add panel's full RGB over the blur as a gray veil
    readonly property color windowTint: Qt.rgba(panel.r * panel.a, panel.g * panel.a, panel.b * panel.a, panel.a)
    readonly property color panelSolid: Qt.rgba(solidRaised.r, solidRaised.g, solidRaised.b, 0.92)
    // over a Backdrop (popups, the video bar): light enough for the blur behind to show
    readonly property color panelFrost: Qt.rgba(solidRaised.r, solidRaised.g, solidRaised.b, 0.5)
    readonly property color border: Qt.rgba(0x95 / 255, 0x9b / 255, 0xa4 / 255, 0xaa / 255)
    readonly property color inner: Qt.rgba(1, 1, 1, 0.045)      // well · row · button · chip
    readonly property color hoverBg: Qt.rgba(1, 1, 1, 0.12)
    readonly property color selBg: Qt.rgba(1, 1, 1, 0.10)
    readonly property color hair: Qt.rgba(1, 1, 1, 0.08)
    readonly property color shadow: Qt.rgba(0, 0, 0, 0.45)
    function soft(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    // type: one family; weights start at SemiBold and build up from there (sizes scale with the
    // interface). Text is Txt: a raw Text that sets the family draws Regular whatever its weight.
    readonly property string font: Store.font
    readonly property int wBody: Font.DemiBold      // prose, captions, hints, menu and list items
    readonly property int wStrong: Font.Bold        // names, values, labels, buttons, section titles, the current item
    readonly property int wHeavy: Font.ExtraBold    // titles, big numbers, badges, today, unread
    // text in a Canvas: it draws Regular whatever weight it's given, unless the face is named
    // (a family without a SemiBold face of its own stays as it is)
    readonly property bool namedFaces: Qt.fontFamilies().indexOf(font + " SemiBold") >= 0
    function canvasFont(size, w) {
        const face = w === wHeavy ? " ExtraBold" : w === wStrong ? " Bold" : " SemiBold";
        return (w || wBody) + " " + size + "px '" + font + (namedFaces ? face : "") + "'";
    }

    // a button's label as it's drawn: capitalized. The shared controls do it, so labels stay as they
    // are in the code. Names and units keep their own spelling: sRGB, km/h, 8-bit, an address
    function cap(s) {
        s = s === undefined || s === null ? "" : String(s);
        return /^[a-z]+(['’…,+-][a-z]*)*$/.test(s.split(" ")[0]) ? s.charAt(0).toUpperCase() + s.slice(1) : s;
    }
    // sizes step from the default text size (Settings → Appearance → Font size, 12 px unless changed)
    readonly property int fsBase: Store.fontSize
    function fs(n) { return px(Math.round(n * fsBase / 12)) }   // any other text size, drawn at 12 px
    readonly property int fsMicro: px(fsBase - 3)
    readonly property int fsCaption: px(fsBase - 2)
    readonly property int fsSmall: px(fsBase - 1)
    readonly property int fsBody: px(fsBase)
    readonly property int fsLarge: px(fsBase + 1)
    readonly property int fsTitle: px(fsBase + 3)
    readonly property int fsDisplay: px(fsBase + 10)

    // shape and space
    readonly property int rounding: px(5)
    readonly property int rControl: px(4)
    readonly property int borderWidth: Math.max(1, px(2))
    readonly property int selOutline: Math.max(1, px(2))
    readonly property int padY: px(14)
    readonly property int padX: px(16)
    readonly property int s1: px(4)
    readonly property int s2: px(8)
    readonly property int s3: px(12)
    readonly property int s4: px(16)
    readonly property int control: px(32)
    readonly property int motionMs: 120
    readonly property int controlSm: px(28)      // compact controls: toolbars, rails
}
