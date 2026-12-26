import QtQuick
import QtQuick.Controls.Basic as C
import Shade
import ShadeOffice

// The fonts there are, each in its own letters, and a box to find one by name. use(name).
Column {
    id: k
    required property var app
    property string current
    property int rows: 6
    signal use(string family)
    property var families: []
    readonly property var recents: Store.list("office/fonts")
    readonly property var shown: {
        const q = find.text.trim().toLowerCase();
        if (q.length) return families.filter(f => f.toLowerCase().indexOf(q) >= 0);
        const first = [...new Set([current, ...recents].filter(f => f && f.length))];
        return first.concat(families.filter(f => first.indexOf(f) < 0));
    }
    // “Inter Light” is Inter: a family of its own only where there is no plain one
    function whole(all) {
        const have = new Set(all), cut = /\s+(Thin|Hairline|ExtraLight|UltraLight|Light|SemiLight|DemiLight|Book|Regular|Roman|Medium|DemiBold|SemiBold|Bold|ExtraBold|UltraBold|Black|Heavy|Italic|Oblique|BoldOblique|BoldItalic|SemiBoldOblique|Condensed|SemiCondensed|ExtraCondensed|Demi)$/;
        return all.filter(f => { let b = f; while (cut.test(b)) { b = b.replace(cut, ""); if (have.has(b)) return false } return !/^\.|^Noto (Sans|Serif) (?!Mono|Display)[A-Z]/.test(f) || f === "Noto Sans" });
    }
    function pick(f) { Store.pushRecent("office/fonts", f, 6); find.text = ""; use(f) }
    Component.onCompleted: families = whole(Qt.fontFamilies())
    width: parent ? parent.width : 0
    spacing: Theme.px(6)
    Field { id: find; width: parent.width; implicitHeight: Theme.px(28); icon: "magnifying-glass"; placeholder: "Find a font"; onAccepted: if (k.shown.length) k.pick(k.shown[0]); onEscaped: { text = ""; k.app.back() } }
    ListView {
        id: list
        width: parent.width
        height: Math.min(count, k.rows) * Theme.px(28)
        clip: true
        model: k.shown
        boundsBehavior: Flickable.StopAtBounds
        SmoothScroll { flickable: list }
        C.ScrollBar.vertical: Scroll {}
        delegate: ListRow {
            required property var modelData
            height: Theme.px(28)
            on: modelData === k.current
            text: modelData
            readonly property bool here: Qt.fontFamilies().indexOf(modelData) >= 0
            face: here ? modelData : ""
            faceSize: Theme.fs(13)
            sub: here ? office.fontKind(modelData) : "not installed"
            onClicked: k.pick(modelData)
        }
    }
    Txt { visible: !k.shown.length && find.text.length > 0; text: "No fonts found"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
}
