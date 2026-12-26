import QtQuick
import Shade

// The page's sections, in as many columns as fit (each at least `minColumn` wide, at most
// `maxColumns`): every section goes under the shortest column so far, so the columns end close
// together whatever the window's width. Narrow windows get one column. A section that should
// span the whole width sets `wide: true`.
Item {
    id: m
    property real minColumn: Theme.px(340)
    property int maxColumns: 3
    property real gap: Theme.px(24)
    width: parent ? parent.width : 0
    readonly property int columns: Math.max(1, Math.min(maxColumns, Math.floor((width + gap) / (minColumn + gap))))
    readonly property real column: (width - gap * (columns - 1)) / columns
    implicitHeight: lay()
    height: implicitHeight
    function lay() {
        const tops = new Array(columns).fill(0);
        for (let i = 0; i < children.length; i++) {
            const k = children[i];
            if (!k.visible) continue;
            if (k.wide === true) {
                const y = Math.max(...tops);
                k.width = width; k.x = 0; k.y = y;
                tops.fill(y + k.height + gap);
                continue;
            }
            k.width = column;
            let c = 0;
            for (let j = 1; j < columns; j++) if (tops[j] < tops[c] - 1) c = j;
            k.x = c * (column + gap); k.y = tops[c];
            tops[c] += k.height + gap;
        }
        return Math.max(0, Math.max(...tops) - gap);
    }
}
