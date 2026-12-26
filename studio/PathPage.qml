import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// What is done to the paths themselves: their points, dashes, what is built around them, and cutting.
PanelPage {
    id: page
    required property var app
    Trial { app: page.app }
    Commands { app: page.app; group: "anchors" }
    Commands { app: page.app; group: "dashes" }
    Commands { app: page.app; group: "around" }
    Commands { app: page.app; group: "cutting" }
    Commands { app: page.app; group: "cleanup" }
    Commands { app: page.app; group: "halftone" }
}
