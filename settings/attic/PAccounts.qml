import QtQuick
import Shade
import ShadeSettings

// The accounts the desktop already uses, read where they live: mail (Herald's conf.yaml, through
// the shell's mail.py), calendars (chroncal, through events.py), cloud storage (rclone remotes)
// and GitHub (gh). Adding one opens the tool that owns it.
Page {
    id: page
    icon: "user-circle"
    title: "Accounts"
    sub: busy ? "checking…" : (mail.length + clouds.length + (gh.user ? 1 : 0)) + " accounts"

    property var mail: []           // [{ id, name, unread, error, gmail }]
    property var cals: []           // [{ id, name, color }]
    property var clouds: []         // [{ name, type, vendor, url, used, total }]
    property var gh: ({})           // { user, host, scopes }
    property int pending: 0
    readonly property bool busy: pending > 0

    function load() {
        pending = 4;
        Sys.run(["python3", Sys.shadeDir + "/scripts/mail.py"], function (code, out) {
            try { const d = JSON.parse(out); page.mail = d.accounts || []; } catch (e) { page.mail = []; }
            page.pending--;
        }, "", 40000);
        Sys.run(["python3", Sys.shadeDir + "/scripts/events.py", Qt.formatDate(new Date(), "yyyy-MM-dd"), "1"], function (code, out) {
            try { page.cals = JSON.parse(out).calendars || []; } catch (e) { page.cals = []; }
            page.pending--;
        });
        Sys.run(["rclone", "config", "dump"], function (code, out) {
            let list = [];
            try {
                const d = JSON.parse(out);
                for (const name in d) list.push({ name: name, type: d[name].type, vendor: d[name].vendor || "", url: d[name].url || "", used: -1, total: -1 });
            } catch (e) {}
            page.clouds = list;
            page.pending--;
            for (const c of list) aboutCloud(c.name);
        });
        Sys.run(["gh", "auth", "status"], function (code, out, err) {
            const t = out + err;
            const m = t.match(/Logged in to (\S+) account (\S+)/) || t.match(/Logged in to (\S+) as (\S+)/);
            page.gh = m ? { host: m[1], user: m[2], scopes: ((t.match(/Token scopes: (.*)/) || [])[1] || "").replace(/'/g, "") } : {};
            page.pending--;
        });
    }
    function aboutCloud(name) {
        Sys.run(["rclone", "about", name + ":", "--json"], function (code, out) {
            try {
                const a = JSON.parse(out);
                page.clouds = page.clouds.map(c => c.name === name ? Object.assign({}, c, { used: a.used || 0, total: a.total || 0 }) : c);
            } catch (e) {}
        }, "", 30000);
    }
    function cloudLabel(c) {
        if (c.vendor === "nextcloud" || /nextcloud/i.test(c.url)) return "Nextcloud";
        return { drive: "Google Drive", onedrive: "OneDrive", dropbox: "Dropbox", webdav: "WebDAV", s3: "S3", sftp: "SFTP", protondrive: "Proton Drive" }[c.type] || c.type;
    }
    Component.onCompleted: load()

    component Card: Rectangle {
        id: card
        property string icon
        property color tint: Theme.primary
        property string name
        property string detail
        property string status
        property bool ok: true
        default property alias body: inner.data
        width: page.half
        implicitHeight: col.implicitHeight + Theme.px(32)
        radius: Theme.rounding
        color: Theme.inner
        Column {
            id: col
            x: Theme.px(18); y: Theme.px(16)
            width: parent.width - Theme.px(36)
            spacing: Theme.s3
            Item {
                width: parent.width
                height: Theme.px(40)
                Tile { id: t; icon: card.icon; tint: card.tint; size: Theme.px(40) }
                Column {
                    anchors.left: t.right; anchors.leftMargin: Theme.s3
                    anchors.right: st.left; anchors.rightMargin: Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(3)
                    Txt { width: parent.width; text: card.name; elide: Text.ElideRight; color: Theme.textPrimary; font.pixelSize: Theme.fsLarge; font.weight: Theme.wHeavy }
                    Txt { width: parent.width; text: card.detail; elide: Text.ElideRight; color: Theme.textMuted; font.weight: Theme.wBody; font.pixelSize: Theme.fsSmall }
                }
                Row {
                    id: st
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.px(5)
                    Icon { name: card.ok ? "check-circle" : "warning-circle"; weight: "fill"; size: Theme.px(13); color: card.ok ? Theme.green : Theme.orange; anchors.verticalCenter: parent.verticalCenter }
                    Txt { text: card.status; color: card.ok ? Theme.green : Theme.orange; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption; anchors.verticalCenter: parent.verticalCenter }
                }
            }
            Column { id: inner; width: parent.width; spacing: Theme.s3 }
        }
    }

    Band {
        StatCard { span: 3; height: Theme.px(170); title: "Mail"; icon: "envelope-simple"; value: String(page.mail.length); unit: page.mail.length === 1 ? "account" : "accounts"
            line: page.mail.reduce((a, m) => a + (m.unread || 0), 0) + " unread" + (page.mail.some(m => m.error) ? " · one needs attention" : ""); trend: page.mail.some(m => m.error) ? "check" : ""; trendColor: Theme.orange }
        StatCard { span: 3; height: Theme.px(170); title: "Calendars"; icon: "calendar-blank"; value: String(page.cals.length); line: "shown in the organizer and on the lock screen" }
        StatCard { span: 3; height: Theme.px(170); title: "Cloud"; icon: "cloud"; value: String(page.clouds.length); unit: page.clouds.length === 1 ? "drive" : "drives"
            line: page.clouds.filter(c => c.total).map(c => c.name + " " + Cfg.bytes(c.used) + " of " + Cfg.bytes(c.total)).join(" · ") || "rclone remotes" }
        StatCard { span: 3; height: Theme.px(170); title: "GitHub"; icon: "github-logo"; value: page.gh && page.gh.user ? page.gh.user : "–"; line: page.gh && page.gh.user ? "signed in with gh" : "not signed in" }
    }

    Section { width: parent.width; icon: "user-circle"; text: "online accounts"; context: page.busy ? "checking…" : "read from Herald, chroncal, rclone and gh"
        Button { compact: true; icon: "arrows-clockwise"; tip: "check again"; onClicked: page.load() } }

    Flow {
        width: parent.width
        spacing: page.gap
        Repeater {
            model: page.mail
            delegate: Card {
                required property var modelData
                icon: "envelope-simple"
                tint: Theme.primary
                name: modelData.name || modelData.id
                detail: (modelData.gmail ? "Gmail" : "IMAP") + " · Herald"
                ok: !modelData.error
                status: modelData.error ? "can't sign in" : modelData.unread + " unread"
                Flow {
                    width: parent.width; spacing: Theme.px(6)
                    Chip { icon: "envelope-simple"; text: "mail"; interactive: false }
                    Chip { icon: "calendar-blank"; text: "calendar"; interactive: false; on: page.cals.length > 0 }
                }
                Txt { visible: !!modelData.error; width: parent.width; wrapMode: Text.Wrap; text: modelData.error || ""; color: Theme.orange; font.weight: Theme.wBody; font.pixelSize: Theme.fsCaption }
            }
        }
        Card {
            visible: page.cals.length > 0
            icon: "calendar-blank"
            tint: Theme.tertiary
            name: "Calendars"
            detail: "chroncal · " + page.cals.length + " calendars"
            status: "synced"
            Flow {
                width: parent.width; spacing: Theme.px(6)
                Repeater {
                    model: page.cals
                    delegate: Rectangle {
                        required property var modelData
                        width: cl.implicitWidth + Theme.px(28); height: Theme.px(26); radius: Theme.px(3); color: Theme.inner
                        Rectangle { x: Theme.px(8); width: Theme.px(8); height: width; radius: 2; color: modelData.color || Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                        Txt { id: cl; x: Theme.px(22); text: modelData.name; color: Theme.textPrimary; font.weight: Theme.wBody; font.pixelSize: Theme.fsBody; anchors.verticalCenter: parent.verticalCenter }
                    }
                }
            }
        }
        Repeater {
            model: page.clouds
            delegate: Card {
                required property var modelData
                icon: "cloud"
                tint: Theme.secondary
                name: page.cloudLabel(modelData)
                detail: modelData.name + (modelData.url ? " · " + modelData.url.replace(/^https?:\/\//, "").replace(/\/remote\.php.*$/, "") : " · rclone")
                status: modelData.total > 0 ? "connected" : modelData.total === 0 ? "connected" : "checking…"
                Row {
                    visible: modelData.total > 0
                    width: parent.width
                    spacing: Theme.s3
                    Meter { anchors.verticalCenter: parent.verticalCenter; width: parent.width - used.width - Theme.s3; frac: modelData.total > 0 ? modelData.used / modelData.total : 0; fill: Theme.primary }
                    Txt { id: used; text: Cfg.bytes(modelData.used) + " of " + Cfg.bytes(modelData.total); color: Theme.textMuted; font.weight: Theme.wBody; font.pixelSize: Theme.fsSmall }
                }
                Row {
                    spacing: Theme.s2
                    Button { kind: "outline"; compact: true; icon: "folder-open"; text: "open"; onClicked: Sys.detach(["shade-files", Sys.home + "/" + modelData.name]) }
                    Button { kind: "outline"; compact: true; icon: "gear-six"; text: "edit"; onClicked: Sys.openTerminal(["rclone", "config"], "rclone config") }
                }
            }
        }
        Card {
            visible: !!page.gh.user
            icon: "github-logo"
            tint: Theme.secondaryDim
            name: "GitHub"
            detail: (page.gh.user || "") + " · " + (page.gh.host || "github.com")
            status: "signed in"
            Flow {
                width: parent.width; spacing: Theme.px(6)
                Chip { icon: "bell"; text: "notifications"; interactive: false; on: (page.gh.scopes || "").indexOf("notifications") >= 0 }
                Chip { icon: "git-branch"; text: "repositories"; interactive: false; on: (page.gh.scopes || "").indexOf("repo") >= 0 }
                Chip { icon: "key"; text: "git credentials"; interactive: false }
            }
            Row {
                spacing: Theme.s2
                Button { kind: "outline"; compact: true; icon: "arrow-square-out"; text: "profile"; onClicked: Sys.openUrl("https://" + (page.gh.host || "github.com") + "/" + page.gh.user) }
                Button { kind: "outline"; compact: true; icon: "sign-out"; text: "sign out"; onClicked: Sys.openTerminal(["gh", "auth", "logout"], "gh") }
            }
        }
    }

    Note {
        visible: !page.busy && !page.mail.length && !page.clouds.length && !page.gh.user && !page.cals.length
        text: "No accounts found yet: add one below."
    }

    Group {
        width: parent.width
        icon: "plus-circle"; text: "add an account"
        Grid {
            width: parent.width
            columns: page.narrow ? 3 : 6
            spacing: Theme.s2
            Repeater {
                model: [
                    ["envelope-simple", "Mail", "Herald (~/.herald/conf.yaml)", "mail"],
                    ["calendar-dots", "Calendar", "chroncal", "cal"],
                    ["cloud", "Nextcloud", "rclone, WebDAV", "rclone"],
                    ["google-logo", "Google Drive", "rclone", "rclone"],
                    ["microsoft-outlook-logo", "OneDrive", "rclone", "rclone"],
                    ["github-logo", "GitHub", "gh auth login", "gh"]
                ]
                delegate: Rectangle {
                    required property var modelData
                    width: (parent.width - Theme.s2 * (parent.columns - 1)) / parent.columns
                    height: Theme.px(62)
                    radius: Theme.rControl
                    color: addArea.containsMouse ? Theme.hoverBg : Theme.inner
                    border.width: 1
                    border.color: Theme.line
                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.px(5)
                        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: modelData[0]; size: Theme.px(20); color: Theme.primary }
                        Txt { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[1]; color: Theme.textPrimary; font.pixelSize: Theme.fsBody; font.weight: Theme.wStrong }
                    }
                    MouseArea {
                        id: addArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const k = modelData[3];
                            if (k === "mail") Sys.has("herald") ? Sys.detach(["herald"]) : Sys.detach(["shade-edit", Sys.home + "/.herald/conf.yaml"]);
                            else if (k === "cal") Sys.has("chroncal") ? Sys.detach(["chroncal"]) : Ui.toast("chroncal isn't installed", true);
                            else if (k === "rclone") Sys.openTerminal(["rclone", "config"], "rclone config");
                            else Sys.openTerminal(["gh", "auth", "login"], "gh auth login");
                        }
                    }
                }
            }
        }
    }
}
