import QtQuick
import Shade
import ShadeOffice

// What a command would make of the picture at the playhead, small. Only drawn while it is seen.
Rectangle {
    id: g
    required property var app
    property string run
    property var params: ({})
    property int tall: 90
    color: Qt.rgba(0, 0, 0, 0.32)
    clip: true
    Shot {
        id: shot
        anchors.fill: parent
        office: g.app.engine
        key: g.run.length ? "sample/" + g.run + "/" + JSON.stringify(g.params) : ""
        arg: ({ draw: "sample", run: g.run, params: g.params, h: g.tall })
    }
}
