import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// The chapters of the source; a click shows where one starts, its tools encode from or up to it.
PanelPage {
    id: g
    required property var app
    readonly property var l: app.job ? app.job.src.chapters || [] : []
    readonly property var r: app.out && app.out.range.chapters ? app.out.range.chapters : null
    function starts(i) { return l.slice(0, i).reduce((s, c) => s + c.seconds, 0) }
    function put(a, b) { app.edit((o) => { o.range = { chapters: [Math.min(a, b), Math.max(a, b)] } }) }
    SwitchLine { name: "chapter markers"; on: g.app.out !== null && g.app.out.p.ChapterMarkers === true; onToggled: (v) => g.app.put({ ChapterMarkers: v }) }
    Txt { visible: g.l.length < 2; width: parent.width; wrapMode: Text.Wrap; text: "This video has no chapters"; color: Theme.textMuted }
    Part {
        visible: g.l.length > 1
        icon: "bookmark-simple"; text: "chapters"; context: g.r ? g.r[0] + " to " + g.r[1] : "all"
        tools: SmallButton { visible: g.r !== null; icon: "arrow-counter-clockwise"; tip: "encode all chapters"; onClicked: g.app.edit((o) => { o.range = {} }) }
        Repeater {
            model: g.l.length > 1 ? g.l.length : 0
            delegate: ListRow {
                required property int index
                number: String(index + 1); text: g.l[index].name || "Chapter " + (index + 1); sub: R.clock(g.l[index].seconds)
                on: g.r !== null && index + 1 >= g.r[0] && index + 1 <= g.r[1]
                onClicked: g.app.at = g.starts(index) + 0.1
                tools: [SmallButton { icon: "arrow-line-left"; tip: "start here"; onClicked: g.put(index + 1, g.r ? Math.max(index + 1, g.r[1]) : g.l.length) }, SmallButton { icon: "arrow-line-right"; tip: "end here"; onClicked: g.put(g.r ? Math.min(index + 1, g.r[0]) : 1, index + 1) }]
            }
        }
    }
}
