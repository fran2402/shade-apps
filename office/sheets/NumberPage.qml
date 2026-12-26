import QtQuick
import Shade
import ShadeOffice

// How the numbers are written: kind, decimals, pattern; and what the column adds up to.
PanelPage {
    id: page
    required property var app
    readonly property var look: app.look
    readonly property var stats: office.state.stats || ({})
    readonly property string code: look.code || "General"
    // ── a pattern taken apart as far as the controls go: its first part, decimals, thousands, red
    readonly property string plain: code.split(";")[0]
    readonly property string digits: plain.replace(/"[^"]*"|\\./g, "")
    readonly property bool numeric: code === "General" || /[0#]/.test(digits) && !/[ymdhs?@]/i.test(digits.replace(/E[+-]/i, "").replace(/\[[^\]]*\]/g, ""))
    readonly property int decimals: { if (code === "General") { const m = String(look.text || app.sel.text || "").match(/\.(\d+)/); return m ? Math.min(12, m[1].length) : 0 } const m = digits.match(/\.([0#]+)/); return m ? m[1].length : 0 }
    readonly property bool thousands: /#,##0|0,0/.test(digits)
    readonly property bool red: /\[red\]/i.test(code)
    function sample(n) { const s = (look.samples || []).find(x => x[0] === n); return s ? s[1].trim() : "" }
    function example(n) { const s = (look.samples || []).find(x => x[0] === n); return !!s && s[2] === true }
    function build(decimals, thousands, red) { app.format(pattern(decimals, thousands, red)); app.back() }
    function pattern(decimals, thousands, red) {
        let c = code === "General" ? "0" : plain;
        // the run of digits, wherever quoted text leaves it
        c = c.replace(/([#0,]*0)(\.[0#]+)?/, () => (thousands ? "#,##0" : "0") + (decimals > 0 ? "." + "0".repeat(decimals) : ""));
        return red ? c + ";[Red]-" + c : c;
    }
    readonly property var kinds: [
        { name: "Number", text: "Number", code: "0.00" }, { name: "Scientific", text: "Scientific", code: "0.00E+00" }, { name: "Percentage", text: "Percent", code: "0.00%" },
        { name: "Currency", text: "Currency", code: "$#,##0.00" }, { name: "Fraction", text: "Fraction", code: "# ?/?" }, { name: "Short Date", text: "Date", code: "m/d/yyyy" }, { name: "Time", text: "Time", code: "h:mm AM/PM" }, { name: "Text", text: "Text", code: "@" }
    ]
    readonly property string kind: {
        const d = digits;
        if (code === "General") return "";
        if (code === "@") return "Text";
        if (/E[+-]/i.test(d)) return "Scientific";
        if (d.indexOf("%") >= 0) return "Percentage";
        if (d.indexOf("/") >= 0 && d.indexOf("?") >= 0) return "Fraction";
        if (/[yd]/i.test(d.replace(/\[[^\]]*\]/g, ""))) return "Short Date";
        if (/[hs]/i.test(d.replace(/\[[^\]]*\]/g, ""))) return "Time";
        if (/[$€£¥]/.test(plain)) return "Currency";
        return numeric ? "Number" : "";
    }
    Formula { app: page.app }
    Part {
        icon: "hash"
        text: "number format"
        context: page.app.sel.many ? page.app.sel.range.split(",").pop() : "column " + page.app.sel.col
        Choices {
            columns: 2
            faceH: Theme.px(32)
            model: [{ text: "general", code: "General", on: page.code === "General", show: page.sample("General") || "1234.5" }].concat(page.kinds.map(k => ({ text: k.text, code: k.code, on: page.kind === k.name, show: page.sample(k.name), eg: page.example(k.name) })))
            face: Component { Item { readonly property var it: parent; anchors.fill: parent; Txt { anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - Theme.px(10)); elide: Text.ElideRight; textFormat: Text.PlainText; text: parent.it.m.show; color: parent.it.on ? Theme.primary : parent.it.m.eg ? Theme.textMuted : Theme.textPrimary; font.weight: Theme.wStrong } } }
            onPicked: (i, m) => { page.app.format(m.code); page.app.back() }
        }
        SlideLine { name: "decimals"; app: page.app; from: 0; to: 12; step: 1; enabled: page.numeric; value: page.decimals; format: (v) => String(Math.round(v)); act: (v) => ["home.numberFormat", { format: page.pattern(Math.round(v), page.thousands, page.red) }] }
        Label { name: "custom format" }
        Field { id: pat; width: parent.width; implicitHeight: Theme.px(28); placeholder: "0.00"; onAccepted: { page.app.format(text.trim() || "General"); page.app.back() } onEscaped: { text = page.code; page.app.back() } }
        Binding { target: pat; property: "text"; value: page.code; when: !pat.input.activeFocus }
        SwitchLine { name: "thousands separator"; enabled: page.numeric; on: page.thousands; onToggled: (v) => page.build(page.decimals, v, page.red) }
        SwitchLine { name: "negative numbers in red"; enabled: page.numeric; on: page.red; onToggled: (v) => page.build(page.decimals, page.thousands, v) }
    }
    Part {
        visible: page.stats.count > 0
        icon: "sigma"
        text: page.stats.many ? "selection" : "column " + page.app.sel.col
        context: page.stats.count + (page.stats.count === 1 ? " cell" : " cells")
        Txt { visible: !(page.stats.numeric > 0); text: "No numbers selected"; color: Theme.textFaint; font.pixelSize: Theme.fsSmall }
        Repeater {
            model: page.stats.numeric > 0 ? [["Maximum", page.stats.max, page.stats.maxAt], ["Minimum", page.stats.min, page.stats.minAt], ["Average", page.stats.mean], ["Sum", page.stats.sum]] : []
            delegate: ListRow { required property var modelData; boxed: true; still: !modelData[2]; text: modelData[0]; sub: modelData[1] || ""; tip: modelData[2] ? "in " + modelData[2] : ""; onClicked: page.app.goTo(modelData[2]) }
        }
    }
}
