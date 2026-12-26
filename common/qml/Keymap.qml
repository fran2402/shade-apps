pragma Singleton
import QtQuick

// The keys of everything more than one shade app does: one action, one name, the same keys in every
// app. Never write one of these out: Shortcut { sequences: Keymap.find; onActivated: … }.
// A new action that another app could have too goes in here first. An action only one app has keeps
// its key in that app; it must be none of these. tools/check-keys.py (run by both install.sh) holds
// the apps to it, and to tooltips naming a key that is really there. The rules: DESIGN.md, Shortcuts.
QtObject {
    // the window (AppKeys has the first four: put one in the window, never bind them yourself)
    readonly property var quit: ["Ctrl+Q"]
    readonly property var interfaceLarger: ["Ctrl+Alt+=", "Ctrl+Alt++"]
    readonly property var interfaceSmaller: ["Ctrl+Alt+-"]
    readonly property var interfaceReset: ["Ctrl+Alt+0"]
    readonly property var back: ["Escape"]                      // out of the innermost thing: field, tool, panel, full screen
    readonly property var details: ["Ctrl+I"]                   // the panel on the right
    readonly property var sidebar: ["Ctrl+B"]                   // the panel on the left
    readonly property var panels: ["F9"]                        // both side panels away and back (where Ctrl+B and Ctrl+I are bold and italic)
    readonly property var nextView: ["Ctrl+Tab", "Ctrl+PgDown"]
    readonly property var previousView: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]
    readonly property var newTab: ["Ctrl+T"]                    // only where there are tabs (as closeTab)
    readonly property var closeTab: ["Ctrl+W"]                  // the last one: the window
    function view(n) { return ["Ctrl+" + n] }                   // the n-th view or page, 1 … 8

    // files
    readonly property var create: ["Ctrl+N"]
    readonly property var open: ["Ctrl+O"]
    readonly property var save: ["Ctrl+S"]
    readonly property var saveCopy: ["Ctrl+Shift+S"]            // save as, save a copy
    readonly property var exportAs: ["Ctrl+E"]
    readonly property var printOut: ["Ctrl+P"]
    readonly property var rename: ["F2"]
    readonly property var remove: ["Delete"]                    // to the trash, or what is chosen
    readonly property var destroy: ["Shift+Delete"]             // for good

    // editing
    readonly property var undo: ["Ctrl+Z"]
    readonly property var redo: ["Ctrl+Shift+Z", "Ctrl+Y"]
    readonly property var cut: ["Ctrl+X"]
    readonly property var copy: ["Ctrl+C", "Ctrl+Insert"]
    readonly property var paste: ["Ctrl+V", "Shift+Insert"]
    readonly property var selectAll: ["Ctrl+A"]

    // getting around
    readonly property var find: ["Ctrl+F"]
    readonly property var findNext: ["F3"]
    readonly property var findPrevious: ["Shift+F3"]
    readonly property var goTo: ["Ctrl+L"]                      // type where to: a path, a place, a link
    readonly property var present: ["F5"]                       // slides: the show from the first one (an app with no slides: reload)
    readonly property var presentHere: ["Shift+F5"]
    readonly property var goBack: ["Alt+Left", "Back"]          // where you were: a folder, a page, before a link
    readonly property var goForward: ["Alt+Right", "Forward"]
    readonly property var reload: ["F5", "Ctrl+R"]
    readonly property var pin: ["Ctrl+D"]                       // keep this place, folder …; again: no longer

    // what is shown
    readonly property var zoomIn: ["Ctrl+=", "Ctrl++"]
    readonly property var zoomOut: ["Ctrl+-"]
    readonly property var zoomFit: ["Ctrl+0"]
    readonly property var zoomPage: ["Ctrl+9"]
    readonly property var fullScreen: ["F", "F11"]

    // pictures, one at a time
    readonly property var next: ["Right", "PgDown", "Space"]
    readonly property var previous: ["Left", "PgUp", "Shift+Space"]
    readonly property var first: ["Home"]
    readonly property var last: ["End"]
    readonly property var actualSize: ["Z"]
    readonly property var editPicture: ["E"]
    readonly property var again: ["Ctrl+D"]                     // once more: slides: the object, sheets: the cell above (an app with neither: pin)
    readonly property var turnLeft: ["Ctrl+["]
    readonly property var turnRight: ["Ctrl+]"]

    // drawing and photo editing (shade-studio): the keys Photoshop and Illustrator use
    readonly property var raise: ["Ctrl+]"]          // one step to the front
    readonly property var lower: ["Ctrl+["]
    readonly property var toFront: ["Ctrl+Shift+]"]
    readonly property var toBack: ["Ctrl+Shift+["]
    readonly property var rulers: ["Ctrl+R"]
    readonly property var levels: ["Ctrl+L"]

    // sound and video
    readonly property var play: ["Space", "K"]
    readonly property var mute: ["M"]

    // formatting, only where text is written: there these go before the panels and the zoom
    readonly property var bold: ["Ctrl+B"]
    readonly property var italic: ["Ctrl+I"]
    readonly property var underline: ["Ctrl+U"]
    readonly property var strike: ["Ctrl+Shift+X"]
    readonly property var code: ["Ctrl+E"]
    readonly property var link: ["Ctrl+K"]
    function heading(n) { return ["Ctrl+" + n] }                // 1 … 3; 0: a plain paragraph
}
