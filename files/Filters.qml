import QtQuick
import Shade

// Narrowing a search: where it looks, kind, date and size. Save keeps the search in the places.
Flow {
    id: f
    property var folder                    // the FolderModel
    property bool canSave: false
    signal changed()
    signal saveAsked()
    spacing: Theme.s2
    readonly property var v: folder ? folder.filter : ({})
    readonly property bool active: !!v.kind || !!v.days || !!v.min || !!v.max || !!v.where
    readonly property real mb: 1048576
    function set(o) { folder.filter = Object.assign({}, v, o); changed() }
    component Pick: Drop {
        property var values: []            // [[text, value]]
        property var value
        anchors.verticalCenter: undefined
        implicitHeight: Theme.controlSm
        implicitWidth: Theme.px(150)
        options: values.map(o => ({ text: o[0], value: o[1] }))
        current: { const o = values.find(o => o[1] === value) || values[0]; return o[0] }
    }
    Pick { value: f.v.where || ""; values: [["Names and contents", ""], ["Names only", "names"], ["Contents only", "contents"]]; implicitWidth: Theme.px(190); onPicked: (i, x) => f.set({ where: x }) }
    Pick { value: f.v.kind || ""; values: [["Any kind", ""], ["Folders", "folder"], ["Documents", "document"], ["Images", "image"], ["Videos", "video"], ["Audio", "audio"], ["Archives", "archive"], ["Source code", "code"]]; onPicked: (i, x) => f.set({ kind: x }) }
    Pick { value: f.v.days || 0; values: [["Any date", 0], ["Today", 1], ["Last 7 days", 7], ["Last 30 days", 30], ["Last 12 months", 365]]; onPicked: (i, x) => f.set({ days: x }) }
    Pick {
        value: (f.v.min || 0) + "-" + (f.v.max || 0)
        values: [["Any size", "0-0"], ["Under 1 MB", "0-" + f.mb], ["1 to 100 MB", f.mb + "-" + 100 * f.mb], ["100 MB to 1 GB", 100 * f.mb + "-" + 1024 * f.mb], ["Over 1 GB", 1024 * f.mb + "-0"]]
        onPicked: (i, x) => f.set({ min: +x.split("-")[0], max: +x.split("-")[1] })
    }
    IconButton { compact: true; visible: f.active; icon: "x"; tip: "Clear filters"; onClicked: { f.folder.filter = ({}); f.changed() } }
    Button { compact: true; visible: f.canSave; icon: "bookmark-simple"; text: "save search"; onClicked: f.saveAsked() }
}
