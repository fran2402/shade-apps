# The office apps

`shade-write`, `shade-sheets` and `shade-slides`: documents, spreadsheets and presentations in one window layout.
The windows are Shade (`../common` and `ui/`); the engines are storytold's
[WordCraft](https://github.com/storytold/wordcraft), [GridCraft](https://github.com/storytold/gridcraft) and
[DeckCraft](https://github.com/storytold/deckcraft) (MIT or Apache-2.0), at pinned commits.

    ./install.sh            # needs Rust 1.95+, the Qt the other apps use, network the first time
    shade-write [file]      # .docx .odt .rtf .md …    → PDF
    shade-sheets [file]     # .xlsx .ods .csv …        → saves .xlsx; PDF, CSV
    shade-slides [file]     # .pptx .odp …             → saves .pptx; PDF, PNG

## How it is put together

    engine/bridge     the C interface: one engine on a thread of its own, questions in, answers and changed state out
    engine/word|grid|deck    each engine behind that interface, with its tests
    ui/               module ShadeOffice: Suite (the window all three are), its pages, rows and boxes; Office and Shot
                      (the engine and its pictures, in QML)
    write/ sheets/ slides/   what differs: the middle, the side panel and a page per tool

A window holds one file. The rail at the left has the tools and, below, undo, redo, find and the file; the panel beside
it belongs to the tool; the panel at the right has what the file is made of (outline, contents, slides). A copy of
unsaved work is kept while it is open and offered again after a crash.

| Keys, in all three | |
|---|---|
| Ctrl+N O S, Ctrl+Shift+S, Ctrl+E, Ctrl+P | new, open, save, save as, export, print (through a PDF) |
| Ctrl+Z, Ctrl+Shift+Z, Ctrl+F, F3 | undo, redo, find, next |
| Ctrl+B I U, Ctrl+Shift+X, Ctrl+K | bold, italic, underline, strike through, link |
| Ctrl+Alt+M | comment |
| Alt+1 … 9, 0 | a tool, with the keyboard in its panel: Tab and arrows go about, Space or Enter does it |
| Menu, Shift+F10 | what can be done with what is chosen |
| F9 | both panels away, and back |
| Ctrl+= / - / 0, Ctrl+wheel, pinch | zoom (about the pointer) |
| two fingers on a touchpad | move, in any direction |
| Esc | back out of the tool, then to the page |

Sheets: F2 edits the cell, F4 turns a reference fixed, Ctrl+D fills down. Slides: Ctrl+M new slide, Ctrl+D one more,
Ctrl+G / Ctrl+Shift+G group and ungroup, F5 the show, Shift+F5 from this slide.

Not drawn in sheets: shapes, slicers and form controls. They stay in the file, and the sheet page says so.

Tests: `cargo test --release` in each `engine/` folder.

## Panels

Numbers are sliders (`SlideLine`, `SizeLine`): `act: (v) => [command, params]` runs while one is dragged, through
`Suite.live`, and the engine makes the whole drag one undo (`again` in `run`). With `looks` the track is drawn with
what each value looks like (`Glimpses`). The value beside it can be typed.

What can be picked is a picture (`Choices`): `draw: [kind, …]` in an item is a drawing (`Sketch`); a `face` with a
`Film` is the engine's own picture of it, made on a scratch copy (`what: "try"`, see the top of the engines' `lib.rs`).
Effects and transitions stand still and play while pointed at or focused.

Previews are in the panel's colors (`shade` in a `Film`, `Theme` in a `Sketch`). The document's own colors show only
where they are the choice: themes, color schemes, table styles.

What is set is marked, and only from what the engine says: `on:` reads `office.state`, never a copy kept in the page.
A color nobody knows is `"?"` in `Inks`, not `""` (which marks "none").

Spelling is `engine/bridge/src/spell.rs` (craft-proof) in all three; words taught to one are known to the others
(`Suite.learn`). In `AskCard`, Return gives only a `primary` answer, never a `danger` one.

Known limits: in Write a picture's light, color and transparency each start from the original, so one clears the
others (the panel says so); Slides doesn't play sound or video or edit the master.

## Names

A label is the short, usual office term: "Page numbering", not "how pages are numbered". One thing has one name in all
three apps:

| Name | Not |
|---|---|
| Borders, Shading, Fill, Outline | lines around it, color behind it |
| Line spacing, Spacing & indents, Decrease/Increase indent | between lines, room around it |
| Average, Max, Min; Ascending, Descending | mean, largest; smallest first |
| Data labels, Chart data, Use copied cells; Column, Bar, Doughnut, Scatter | values on it; ring, points |
| Header row, Total row, Banded rows; Cell alignment | first row stands out |
| Rotation, Flip horizontal/vertical, Bring forward | turned, mirror |
| None, Remove, Delete, Reset | nothing, take it out |
| Check spelling, Ignore, Add to dictionary | leave it, it is a word |
| Format painter, Clear formatting, Paste as plain text | take this look elsewhere |

A tooltip says what the name can't; a placeholder names the field or gives an example. Messages say what happened and what
to do. Labels are written in lowercase (`Theme.cap` shows them) and must fit their tile uncut. Many strings beside a
label are commands or drawing names, not text: change only what is shown.
