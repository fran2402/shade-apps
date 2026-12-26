# shade-studio

Pixels and shapes in one picture, on one list of layers. The window is Shade (`../common`, with the panels' controls of
`../office/ui`); the engines are storytold's [PhotoCraft](https://github.com/storytold/photocraft) and
[VectorCraft](https://github.com/storytold/vectorcraft) (MIT or Apache-2.0), at pinned commits.

    ./install.sh            # needs Rust 1.100+, the Qt the other apps use, network the first time; the first build is long
    shade-studio [file]

- The window is laid out as Photoshop and Illustrator are, without their menu bar: the options bar on top, tools at the
  left, the open documents as tabs in the title bar, the status bar under the canvas and the panels at the right. Names are the ones used there too.
- The panels have no tabs: the ribbon at the right edge (`PanelRail.qml`, its lists are `dock` and `lowers` in `Main.qml`) has a button for each,
  as the tools have at the left. One of the upper panels stands over one of the lower (Layers, Channels, Artboards); the button of an open
  panel puts it away, and the other takes the whole height. The ribbon is always one column: its buttons stand closer in a low window, then it
  scrolls. Its top button shows the names.
- `Commands.qml`: parts of a panel that are lists of engine commands (Select Same, Path Tools, Edit Colors…). To add one, put its id in a group there;
  its name, its settings and whether it can be used now come from the engines (ask `some`).
- The options bar has the tool's settings, then the actions wanted most for what is chosen: `Quicks.qml` (`groups`; an action is an engine command
  or a function). What has no room is in the card at its end. The title bar has Quick Access: any command found with Ctrl+K can be pinned there
  (the pin in its row), a right-click moves or removes it.
- An action that can't be used now is dimmed and its tip says why: `Acts` and `Quicks` ask the engines for it (ask `can`, `askCan` in `Main.qml`).
- Quick Mask (Shift+Q) shows what isn't selected under a red film (`Easel` `veil`); brushes and gradients then paint the selection. Color samplers and
  counted marks are drawn by `Pins.qml` and read in Info. Snapshots are under History. Blend If and the other Blending Options are under Layer Styles.
- Previews of brushes, swatches and effects are drawn in the theme's colors on a ground of the theme (`Sample.qml`, `engine/src/tint.rs`).
  What is applied has the same colors and is kept as "Name (Theme)"; the panels' Theme Colors switch gives the library's own (ask `kit`).
- On the canvas: rulers and guides (`Guides.qml`), Smart Guides with equal gaps and measurements (`engine/src/aids.rs`, drawn by `Marks` in `easel.cpp`),
  Live Corner widgets (Alt-click changes the corner style), and the Contextual Task Bar (`TaskBar.qml`). Ctrl suspends snapping.
- Key object: click one of several selected objects or layers again, and the others align to it.
- There are no workspaces: one set of tools, letters (Photoshop's, and Illustrator's where those are free) and panels for
  pixels and shapes. A tool goes by the layer: the eraser and the magic wand work on pixels or on objects, and a tool for
  objects finds the one it is pointed at, whatever layer is chosen.
- Drawing a shape makes a vector layer, painting beside one makes a pixel layer.
- Artboards lie on a plain pasteboard. Objects can lie anywhere: beside an artboard, or over two (each shows and exports
  what is on it). An object belongs to the artboard its middle is on. The Artboard tool (Shift+V)
  draws, moves and sizes them.
- The start screen has recent files with thumbnails, presets by category, every setting of a new document (size, units,
  resolution, artboards, color mode, bit depth, background), templates, and Photomerge, HDR, stacks and video frames.
- Isolate Vector Layers (in View Options) shows only them, for work on a logo over a photo; nothing in the document changes by it.
- An SVG gets every vector layer that is seen. Pixels, layer masks and layer effects are left out, and it says so.
- A vector layer is a smart object holding an SVG with VectorCraft's own document in it: it stays editable here, and
  other editors that read `.psd` see it as it looks.
- Ctrl+K finds everything both engines can do by its name, also what has no button. What has settings is tried on the
  picture, with its controls at the right, until it is kept or left.
- Several documents are tabs. What is copied reaches other programs as a picture, shapes also as SVG.
- The eye beside the zoom turns and mirrors the view, shows only outlines, before and after, an overview, a second view.
- Pages (artboards) and slices are exported one by one, in several sizes at once; settings can be kept under a name. A text
  or picture can be filled in from a `.csv`, a file for each line.
- A double-click on text with a selection tool goes on writing there (`words_at`, `release` in `engine/src/tools.rs`); Escape goes back to the
  tool it was made with. Between the letters the text is what is clicked, not what lies under it.
- An object can have any number of strokes and fills: `StackList.qml` (Appearance, Stroke, Properties) adds, hides, duplicates and deletes them
  and changes their order by dragging, or Alt with up and down. The chosen row (`art.row`) is what the Stroke and Gradient panels edit.
- There are no Symbols or Graphic Styles panels and no symbol tools: not wanted. Files that hold them still open and keep them.
- “Go inside” opens what a group, mask, clip, warp, pattern or symbol holds; the bar on top leads out again. A picture kept
  whole can be opened, swapped, or linked to its file: it is read again when the window is come back to.
- Under History, what is done to pixels can be recorded and done again, also to all pictures of a folder. Changes to shapes
  are not recorded.
- Animation: each layer is a picture, kept as a GIF. Print: ink preview, profiles, a check, crop marks, bleed; to a printer or a PDF.
- The first page makes one picture out of several (panorama, exposures, a video), and has templates and own sizes.
- Saves `.pcraft` and `.psd`. Opens those, photos, raw photos, SVG, AI, EPS and PDF; exports PNG, JPEG, WebP, TIFF, SVG, PSD, PDF,
  JPEG XL, EXR, GIF, BMP, TGA, AI, EPS and DXF, or each layer as a file. Loads brushes (`.abr`) and color looks (`.cube`).
- Click any slider's value to type it. The right button over the picture offers what can be done there.

Tools have the letters of Photoshop, and Illustrator's where those are free; Shift+letter goes through a group.

| Keys | |
|---|---|
| X, D, [ ] | switch colors, default colors, brush size |
| 1 … 9, 0 | opacity 10 % … 90 %, 100 % |
| Ctrl+K | search |
| Ctrl+L M U | Levels, Curves, Hue/Saturation |
| Ctrl+D, Ctrl+Shift+D | deselect (without a selection: duplicate); reselect, in Vector transform again |
| Ctrl+J, G, Shift+G | layer via copy, group, ungroup |
| Ctrl+] [ (Shift) | bring forward, send backward (to front, to back) |
| Ctrl+Alt+G, Ctrl+Shift+E | clipping mask, merge visible |
| Ctrl+Shift+J, Ctrl+Shift+C, Ctrl+Alt+Shift+E | layer via cut, copy merged, stamp visible |
| Ctrl+Alt+F, Ctrl+Shift+F, Shift+Q | last filter, fade, Quick Mask |
| Ctrl+2, Ctrl+3 (Alt) | lock, hide objects (unlock all, show all) |
| Ctrl+7, Ctrl+8 (Alt), Ctrl+Shift+O | clipping mask, compound path (release), create outlines |
| Alt / Ctrl+Backspace | fill with the foreground / background color |
| Ctrl+0, Ctrl+9, Ctrl+1, Z | fit artboard, fit all, 100 %, Zoom tool |
| Ctrl+R, Ctrl+' | rulers, grid |
| F7, F8 | outline view, before and after |
| Space, middle button, wheel | move the view (Shift: sideways); Ctrl+wheel zooms |
| Ctrl+Tab, Ctrl+W | next document, close |
| Ctrl+N O S E | new, open, save, export |
| Ctrl+, | preferences, where all of these can be changed |

## Where things are

- `engine/src/lib.rs`: what is asked and answered, and what the window is told. PhotoCraft's document is the one truth:
  it has the layers, the history and the file. `vector.rs`: the vector layer in hand, open in VectorCraft; each change
  goes back into its layer as one step. `more.rs`: what goes past one picture: pages, lists, going inside, merging, animation.
- `engine/src/tools.rs`: the tools, pressed, dragged and released. `view.rs`: the part of the canvas in sight.
  `looks.rs`: the small pictures of adjustments and filters. `offers.json`: which there are, and their controls.
  `every.rs`: what Ctrl+K finds, read from the engines' own descriptions of their commands (`every.not`: what is left out).
- `engine/src/tests.rs`: all of it, driven as the window drives it (`cargo test --release --lib` in `engine/`).
- `easel.cpp`: `Easel`, the picture; `Marks`, what is drawn over it. `native.cpp`: one engine for each tab, the clipboard, the pen's tilt.
- `Main.qml`: the window and what its parts share. `Board.qml`: the picture and the hand on it. `ToolRail.qml`,
  `Tools.qml`: the tools, their settings and letters; `rail`: the categories of the tool rail and the sections of each flyout.
  `Signs` (in `common/qml`): the icons drawn for the shade apps, in a 24 by 24 box and kept by the name of the action; `Acts.qml`: a grid of actions as those icons
  (a new action needs an icon there, or an `icon`/`mark` of its own). `Icon` draws them when a name starts with `=`. `OptionsBar.qml`, `StatusBar.qml`. `Side.qml` with the panels and `Layers.qml`.
  `Start.qml`: the start screen, made of `Shelf`, `Gallery` and `Hollow` in `../office/ui`, as Shade Film's is.
