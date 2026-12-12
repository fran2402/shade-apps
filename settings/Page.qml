import QtQuick
import QtQuick.Controls.Basic as C
import Shade

// A settings page: big duotone icon + title + line, then the page's sections, scrolling.
// `half` and `third` are column widths for side-by-side groups.
Flickable {
    id: page
    property string icon
    property string title
    property string sub
    default property alias content: body.data
    readonly property real gap: Theme.px(24)
    // columns follow the page's width: side by side when there's room, stacked when narrow.
    // Pages put groups in a Flow sized with these, so they wrap instead of overlapping.
    readonly property bool narrow: body.width < Theme.px(820)
    readonly property real half: narrow ? body.width : (body.width - gap) / 2
    readonly property real third: narrow ? body.width : body.width < Theme.px(1100) ? (body.width - gap) / 2 : (body.width - gap * 2) / 3
    // the live previews (drawn at 460 × 288 and scaled to this width) and what sits beside one
    readonly property real previewWidth: narrow ? Math.min(body.width, Theme.px(560)) : Math.min(Theme.px(460), half)
    readonly property real besidePreview: narrow ? body.width : body.width - previewWidth - gap
    signal shown()

    contentWidth: width
    contentHeight: head.height + body.implicitHeight + Theme.px(26) * 2 + Theme.px(18)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    C.ScrollBar.vertical: Scroll {}
    SmoothScroll { flickable: page }

    Row {
        id: head
        x: Theme.px(32)
        y: Theme.px(26)
        spacing: Theme.s3
        Icon { name: page.icon; weight: "duotone"; size: Theme.px(26); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
        Column {
            spacing: Theme.px(3)
            anchors.verticalCenter: parent.verticalCenter
            Txt { text: page.title; color: Theme.textPrimary; font.pixelSize: Theme.fs(20); font.weight: Theme.wHeavy }
            Txt { text: page.sub; visible: text.length > 0; color: Theme.textFaint; font.weight: Theme.wBody; font.pixelSize: Theme.fsSmall }
        }
    }
    Column {
        id: body
        x: Theme.px(32)
        y: head.y + head.height + Theme.px(18)
        width: page.width - Theme.px(64)
        spacing: Theme.px(18)
    }
}
