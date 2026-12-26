import QtQuick

// The frosted surface every floating thing in the apps stands on: popups, menus, dialogs,
// tooltips, toasts, bars and cards over a view. The shell's glass, made in the window: what's
// behind it blurred hard and dimmed as Hyprland dims (Backdrop), a light dark tint, the outline,
// the corners (no grain: the user wants blur and darkening only). Its look lives here and only here.
//   follow: a popup's own Popup (it lives in the overlay: it blurs the whole window, moving with it)
//   source: for a card inside the window, the view it floats over (never an item that holds the card:
//           it would capture itself). With neither it can't blur, and stands on the solid panel.
Rectangle {
    id: f
    property QtObject follow: null
    property Item source: null
    property bool deep: false               // darker, for a panel of small text that may lie over a white page
    readonly property bool blurs: follow !== null || source !== null
    radius: Theme.rounding
    color: blurs ? (deep ? Qt.rgba(Theme.panelSolid.r, Theme.panelSolid.g, Theme.panelSolid.b, 0.92) : Theme.panelFrost) : Theme.panelSolid
    border.width: Theme.borderWidth
    border.color: Theme.border
    Backdrop { z: -1; visible: f.blurs; follow: f.follow; source: f.source; radius: f.radius }
}
