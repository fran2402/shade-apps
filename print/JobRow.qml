import QtQuick
import Shade
import ShadePrint

// A document on its way to a printer, or one that has been there.
SRow {
    id: j
    property var app
    property var job: ({})
    property bool past: false
    readonly property int st: job["job-state"] || 0
    icon: past ? (st === 9 ? "check" : st === 7 ? "x" : "warning-circle") : st === 5 ? "printer" : st === 4 ? "pause-circle" : "hourglass"
    iconColor: st === 8 || st === 6 ? Theme.red : st === 5 ? Theme.primary : Theme.textMuted
    text: job["job-name"] || "Document"
    sub: [Say.jobState(job), (st === 6 || st === 8) && job["job-printer-state-message"] ? job["job-printer-state-message"] : "", Say.when((past ? job["time-at-completed"] : 0) || job["time-at-creation"] || 0)].filter(x => x.length).join(" · ")
    IconButton { visible: !j.past && (j.st === 3 || j.st === 4); compact: true; icon: j.st === 4 ? "play" : "pause"; tip: j.st === 4 ? "resume" : "hold"; onClicked: Cups.job(j.job["job-id"], j.st === 4 ? "release" : "hold", j.app.told()) }
    IconButton { visible: !j.past; compact: true; icon: "x"; tip: "cancel"; onClicked: Cups.job(j.job["job-id"], "cancel", j.app.told()) }
    IconButton { visible: j.past; compact: true; icon: "arrow-clockwise"; tip: "print again"; onClicked: Cups.job(j.job["job-id"], "restart", (e) => j.app.say(e.length ? "The document is no longer stored. Print it again from its app" : "Printing again", e.length ? "warn" : "done")) }
}
