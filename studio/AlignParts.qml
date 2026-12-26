import QtQuick
import Shade
import ShadeOffice
import ShadeStudio

// Lining up and spacing out what is chosen: objects of a layer, or several layers. The one that is
// clicked once more is the key one: the others move, it stays.
Column {
    id: a
    required property var app
    readonly property bool several: app.several
    readonly property bool layers: app.together !== null
    readonly property int count: layers ? app.together.count : app.art.count
    readonly property bool points: app.art.points > 1
    readonly property var chosen: layers ? app.layers.filter(l => l.on) : app.objects.filter(o => o.on)
    readonly property var key: app.keyOne
    readonly property bool board: key === null && app.alignTo === "artboard"
    readonly property string over: board || !several && !points ? "artboard" : "selection"
    function said(n) { return String(n).replace(/[<>]/g, "") }
    width: parent ? parent.width : 0
    spacing: Theme.s3
    Part {
        icon: "=panelalign"
        text: "Align"
        Choices {
            flat: true
            columns: 6
            model: [["horizontal", "left", "align-left", "Horizontal Align Left"], ["horizontal", "center", "align-center-horizontal", "Horizontal Align Center"], ["horizontal", "right", "align-right", "Horizontal Align Right"], ["vertical", "top", "align-top", "Vertical Align Top"], ["vertical", "center", "align-center-vertical", "Vertical Align Center"], ["vertical", "bottom", "align-bottom", "Vertical Align Bottom"]]
                .map(m => ({ axis: m[0], way: m[1], icon: m[2], tip: m[3] }))
            onPicked: (i, m) => a.app.align(m.axis, m.way)
        }
        Label { visible: a.several; name: "Align To" }
        Seg {
            id: ways
            visible: a.several
            width: parent.width; implicitHeight: Theme.px(28); fill: true
            model: [{ text: "Selection" }, { text: "Key Object" }, { text: "Artboard" }]
            onActivated: (i) => {
                if (i !== 1) { a.app.alignTo = i ? "artboard" : "selection"; if (a.key !== null) a.app.setKey(null) }
                else if (a.key === null && a.chosen.length) a.app.setKey(a.chosen[0].id);
            }
            Binding { target: ways; property: "currentIndex"; value: a.key !== null ? 1 : a.app.alignTo === "artboard" ? 2 : 0 }
        }
        Drop {
            visible: a.several && a.key !== null
            width: parent.width; implicitHeight: Theme.px(28)
            anchors.verticalCenter: undefined
            placeholder: "Key Object"
            options: a.chosen.map(o => ({ text: a.said(o.name), value: o.id }))
            current: { const o = a.chosen.find(o => o.id === a.key); return o ? a.said(o.name) : "" }
            onPicked: (i, v) => a.app.setKey(v)
        }
        Txt { visible: a.several && a.key === null; width: parent.width; wrapMode: Text.Wrap; text: "Click a selected object again to make it the key object."; color: Theme.textMuted; font.pixelSize: Theme.fsSmall }
        Choices {
            visible: !a.layers && a.several && a.key !== null
            columns: 4
            flat: true
            model: [["horizontal", "outsideLeft", "arrow-line-left", "Align Outside Left Edge"], ["horizontal", "outsideRight", "arrow-line-right", "Align Outside Right Edge"], ["vertical", "outsideTop", "arrow-line-up", "Align Above"], ["vertical", "outsideBottom", "arrow-line-down", "Align Below"]].map(m => ({ axis: m[0], way: m[1], icon: m[2], tip: m[3] }))
            onPicked: (i, m) => a.app.align(m.axis, m.way)
        }
    }
    Part {
        visible: a.several || a.app.art.points > 2
        icon: "=distribute"
        text: "Distribute"
        Choices {
            flat: true
            columns: 6
            enabled: a.count > 2 || a.app.art.points > 2 || a.board && !a.layers
            opacity: enabled ? 1 : 0.4
            model: [["horizontal", "left", "align-left", "Horizontal Distribute Left", "leftEdges"], ["horizontal", "center", "align-center-horizontal", "Horizontal Distribute Center", "horizontalCenters"], ["horizontal", "right", "align-right", "Horizontal Distribute Right", "rightEdges"], ["vertical", "top", "align-top", "Vertical Distribute Top", "topEdges"], ["vertical", "center", "align-center-vertical", "Vertical Distribute Center", "verticalCenters"], ["vertical", "bottom", "align-bottom", "Vertical Distribute Bottom", "bottomEdges"]]
                .map(m => ({ axis: m[0], way: m[1], icon: m[2], tip: m[3], layer: m[4] }))
            onPicked: (i, m) => { if (a.layers) a.app.run("layer.distribute." + m.layer); else a.app.vec("object.distribute", { to: a.over, [m.axis]: m.way }) }
        }
        Label { name: "Distribute Spacing" }
        Acts {
            enabled: a.count > 2 || a.board && !a.layers
            opacity: enabled ? 1 : 0.4
            of: [{ text: "Horizontal Distribute Space", axis: "horizontal" }, { text: "Vertical Distribute Space", axis: "vertical" }]
            onPicked: (i, m) => { if (a.layers) a.app.ask("space", { axis: m.axis }); else a.app.vec("object.distributeSpacing", { axis: m.axis, to: a.over }) }
        }
        Pairs {
            visible: a.several
            model: [{ name: "Horizontal gap", value: "–" }, { name: "Vertical gap", value: "–" }]
            // (an exact gap is counted from one that stays: the key one, else the first)
            onTyped: (i, v) => {
                const axis = i ? "vertical" : "horizontal", app = a.app, key = a.key;
                if (a.layers) { app.ask("space", { axis: axis, gap: app.meant(v) }); return }
                if (key === null) app.setKey(app.art.id);
                app.vec("object.distributeSpacing", { axis: axis, spacing: app.meant(v) });
                if (key === null) app.setKey(null);
            }
        }
        Acts {
            visible: a.several && !a.layers
            of: [{ text: "Pack Horizontally", tip: "Moves objects together until their edges touch", axis: "horizontal" }, { text: "Pack Vertically", tip: "Stacks objects until their edges touch", axis: "vertical" }]
            onPicked: (i, m) => a.app.vec("object.pushTogether", { axis: m.axis })
        }
    }
}
