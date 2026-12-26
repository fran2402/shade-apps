# shade-develop

Raw photos and pictures, developed. The window is Shade (`../common`); the engine is
[LightCraft](https://github.com/storytold/lightcraft)'s (MIT or Apache-2.0), at a pinned commit.

    ./install.sh            # needs Rust 1.95+, the Qt the other apps use, network the first time
    shade-develop [photo or folder]

- Edits are kept in `~/.local/share/shade-develop/`, never in or beside the photo: `edits/` (one file per photo,
  named by its path, so a photo that is moved or renamed starts without them), `versions/`, `marks/` (stars and
  flags) and `presets.lcpreset` (your own).
- The tools, on the rail at the right: edit, crop & straighten, remove, masks, info. On the left: the navigator,
  presets as this photo would look with them, snapshots, history. In a narrow window one side shows at a time.
- A slider of tone or color has the photo on its track, as each value along it would leave it: a piece where what it
  does shows, and that is otherwise alike from end to end. Texture, sharpness, noise and grain show the photo's own
  pixels, one to one; a mask's sliders show what they do under the mask. What moves or bends the picture, the fringes and
  the brushes have a plain track. Which it is goes by the slider, never by the photo.
- A mask's sliders show the photo from under that mask, from closer when it is a small one; the list of masks shows what
  each covers.
- Click any slider's value to type it.
- "Export" makes files of this photo, of all the strip shows, or of the picks: JPEG, PNG, TIFF, WebP, AVIF or
  JPEG XL, as `name-developed`, never over a file.

| Keys | |
|---|---|
| ← →, PgUp / PgDn, Space, Home / End | photos |
| E R Q K N | edit, crop, remove, masks, info |
| Ctrl+B, S, H | the left column; its presets, its history |
| B, Y | before; compare |
| J, O | clipping; the mask's overlay |
| W, V | pick the white balance; black and white |
| 0 … 5, P, U | stars; pick, reject |
| [ ] | brush size (Alt while painting a mask: erase) |
| Ctrl+[ ] | rotate |
| Z, double click, wheel | actual pixels; zoom (middle button moves while a tool is out) |
| Ctrl+C / V, Ctrl+U | copy and paste edits; auto |
| Ctrl+E, Ctrl+Shift+S | export…; export this one as last time |
| Ctrl+Z, Ctrl+Shift+Z, Ctrl+I, F, F5 | undo, redo, tools, full screen, reread the folder |

Alt while dragging exposure, highlights, whites, shadows or blacks shows what clips; on the sharpening sliders, what
they touch.

Subject, sky and background masks use the engine's detection without a model, so they are rough. What needs a model
to be downloaded (picking an object, AI denoise) isn't offered.

## Where things are

- `engine/src/core.rs`: one photo open in the engine, and the worker that draws it. While something is
  dragged it draws smaller pictures so each takes about 30 ms, and the full one when the hand rests.
- `engine/src/view.rs`: the window only knows places on the picture as it is shown, 0 … 1; this turns them into the
  engine's (through crop, turns, flips and the lens) and back.
- `engine/src/tests.rs`: the worker, driven as the window drives it (`cargo test --release --lib` in `engine/`).
- `engine/src/lib.rs`, `engine/engine.h`: that, as a C interface.
- `develop.cpp`: the QML side: `Develop`, `PhotoItem`, `Marks`, `Histogram`, the strip's thumbnails.
- `Main.qml`: the window, and what the tools share. `Viewer.qml` with `CropOverlay`, `HealOverlay`, `MaskOverlay`: the
  photo and what is dragged on it. `Panel.qml` with `EditPanel`, `CropPanel` …: the tools' settings.
- Presets' pictures and the sliders' strips (`Ask::Glimpses`, `Ask::Tracks`) are drawn by the worker one at a time while
  it has nothing else to do, and only again when they would look different.
- `Side.qml` with `Navigator`, `PresetPanel`, `Snapshots`, `HistoryPanel`: the left column. `Adjust.qml` decides what a
  slider's track shows; never decoration.
- A new slider is one `Adjust { control: "effects.clarity"; name: "clarity" }`: the ids are in LightCraft's
  `crates/develop/src/controls.rs`, ranges come from there too.
- The QML is built as bytecode, not C++ (see `CMakeLists.txt`): Qt 6.12's compiled bindings lose writes to an object
  filled in after it was made.

`cargo run --release --bin engine-bench -- PHOTO` (in `engine/`) times drags without the window.
