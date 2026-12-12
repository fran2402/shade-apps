import QtQuick
import Shade

// A labeled group of rows: Section + a column with 8 px between rows.
Column {
    id: g
    property string icon
    property string text
    property string context
    default property alias rows: list.data
    property alias head: sec.trailing      // buttons on the section line
    spacing: Theme.s2
    Section { id: sec; width: g.width; icon: g.icon; text: g.text; context: g.context }
    Column { id: list; width: g.width; spacing: Theme.s2 }
}
