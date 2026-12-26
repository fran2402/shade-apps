// Shade app icon concepts: typst compile sheet.typ "Shade icon concepts.pdf"
#let ground = rgb("#1a1511")
#let raised = rgb("#211c18")
#let rule = rgb("#443b36")
#let hi = rgb("#e6dcd5")
#let body = rgb("#c8bbb2")
#let muted = rgb("#afa299")
#let acc = rgb("#edb792")
#let paper = rgb("#efe9e4")
#set document(title: "Shade icon concepts")
#set page(width: 1280pt, height: 800pt, margin: (x: 64pt, top: 52pt, bottom: 44pt), fill: ground)
#set text(font: "Maple Mono", size: 13pt, weight: "semibold", fill: body, ligatures: false)
#set par(leading: .6em)
#let ic(s, a, w) = image("svg/" + s + "-" + a + ".svg", width: w, height: w)
#let title(t) = text(size: 34pt, weight: "extrabold", fill: hi, t)

#let apps = (
  ("write", "Write"),
  ("sheets", "Sheets"),
  ("slides", "Slides"),
  ("pdf", "PDF"),
  ("edit", "Text"),
  ("photos", "Photos"),
  ("develop", "Develop"),
  ("studio", "Studio"),
  ("video", "Video"),
  ("film", "Film"),
  ("audio", "Audio"),
  ("encode", "Encode"),
  ("files", "Files"),
  ("organizer", "Organizer"),
  ("weather", "Weather"),
  ("settings", "Settings"),
  ("printers", "Printers"),
)
#let sets = (
  ("a", "Line", [The marks already used inside the apps, on a dark tile. One solid accent per icon, which could follow the wallpaper.],
   [Closest to the current interface.], [Least color: apps are told apart by shape alone.]),
  ("b", "Half-Light", [One bold silhouette, no tile. A slanted shadow edge crosses each icon at the same place, and every detail swaps tone as it crosses.],
   [Shows the name Shade in every icon; strong shapes.], [The edge can break up fine details at 16 px.]),
  ("c", "Slats", [Each picture is cut into seven slats of a window shade, darker toward the bottom.],
   [The most distinctive drawing style.], [The most abstract, and the palest slats fade on a light background.]),
  ("d", "Solids", [Small objects under one light: top lit, left in half shade, right in deep shade.],
   [Easiest to recognize at large sizes.], [Fine parts are lost below 32 px.]),
  ("e", "Close-Up", [A full-color tile holding one detail of the subject, so near that it runs off the edges.],
   [Most color and presence in a launcher.], [Tiles share one outline, so color does much of the work.]),
  ("f", "Initials", [Two letters of the app name. A shade is pulled halfway down the tile, and the letters change tone where it ends.],
   [Nothing to interpret; stays clear when small.], [Says little about what the app does, and recalls the Adobe icons.]),
  ("g", "Pixels", [Drawn by hand on a grid of 12 by 12, in three tones.],
   [Perfectly sharp at 24, 48 and 96 px.], [A retro look that the rest of the interface does not share.]),
  ("h", "Relief", [The subject is cut down into a pale tile in steps, each deeper one in more shade.],
   [Depth made only of shade; strong on dark backgrounds.], [The steps merge at 16 px.]),
  ("i", "One Line", [A single stroke that never leaves the paper. No tile and no fill.],
   [Light, quick and consistent.], [The least weight in a launcher.]),
  ("j", "Halftone", [No edges, only dots that swell toward the shade.],
   [Striking at large sizes.], [Unclear below 32 px, so small sizes would need another drawing.]),
  ("k", "Long Shadow", [A pale shape stands on a bright tile and casts its shade to the edge.],
   [Very clear shapes, and a literal use of the name.], [A well-known style from around 2013.]),
  ("l", "Panes", [Sheets of colored glass. Where they cross, the color deepens.],
   [Suits the glass windows of the desktop.], [Soft contrast inside the shapes.]),
  ("m", "Blocks", [Nine toy blocks per icon: squares, rounds, triangles and balls.],
   [Playful, with a strict shared grid.], [Abstract: some icons have to be learned.]),
  ("n", "Tokens", [Thick round pieces with the subject standing up from the face.],
   [The only round set; feels like something to press.], [Round pieces leave less room for the subject.]),
  ("o", "Soft Light", [Smooth gradients under one lamp, with a soft shadow below the subject.],
   [The most familiar and polished look.], [The least original: close to many other icon sets.]),
)

// ── all of them
#title[Shade icon concepts]
#v(-6pt)
17 apps in 15 sets, 255 icons. Each icon has a code, such as B7. Sets A to E are the first round, F to O the second.
#v(1fr)
#grid(columns: (112pt,) + (1fr,) * 17, row-gutter: 7.5pt, align: center + horizon,
  [], ..range(17).map(i => text(size: 11pt, fill: muted, weight: "bold", str(i + 1))),
  ..sets.map(s => (align(left)[#text(fill: acc, weight: "extrabold", size: 14pt, upper(s.at(0))) #h(2pt) #text(size: 12pt, fill: hi, weight: "bold", s.at(1))],
    ..apps.map(a => ic(s.at(0), a.at(0), 32pt)))).flatten(),
  [], ..apps.map(a => text(size: 10pt, fill: body, a.at(1))),
)

// ── a page for each set
#for s in sets {
  pagebreak()
  let k = s.at(0)
  grid(columns: (1fr, 330pt), column-gutter: 60pt,
    [#title[#text(fill: acc, upper(k)) #s.at(1)] #v(2pt) #box(width: 640pt, s.at(2))],
    [#set text(size: 12pt); #v(6pt) #grid(columns: (76pt, 1fr), row-gutter: 10pt,
      text(fill: hi, weight: "bold")[Strength], s.at(3), text(fill: hi, weight: "bold")[Weakness], s.at(4))])
  v(1fr)
  let cell(i) = { let a = apps.at(i); stack(spacing: 9pt, ic(k, a.at(0), 104pt), text(size: 11.5pt)[#text(fill: muted, upper(k) + str(i + 1)) #h(2pt) #text(fill: hi, weight: "bold", a.at(1))]) }
  align(center, grid(columns: (1fr,) * 9, align: center, ..range(9).map(cell)))
  v(24pt)
  align(center, block(width: 88.9%, grid(columns: (1fr,) * 8, align: center, ..range(9, 17).map(cell))))
  v(1fr)
  let strip(bg, ink) = block(fill: bg, radius: 5pt, inset: (x: 18pt, y: 15pt), width: 100%,
    stack(spacing: 14pt, ..(32, 24, 16).map(px => grid(columns: (44pt,) + (1fr,) * 17, align: center + horizon,
      align(left, text(size: 10.5pt, fill: ink)[#px px]), ..apps.map(a => ic(k, a.at(0), px * .75pt))))))
  grid(columns: (1fr, 1fr), column-gutter: 20pt, strip(raised, muted), strip(paper, rgb("#5d5149")))
}

// ── a page for each app: all fifteen
#for (i, a) in apps.enumerate() {
  pagebreak()
  grid(columns: (1fr, auto), align: horizon, title(a.at(1)), text(fill: muted)[App #(i + 1)])
  v(1fr)
  grid(columns: (1fr,) * 5, row-gutter: 30pt, align: center, ..sets.map(s => { let k = s.at(0)
    stack(spacing: 11pt,
      stack(dir: ltr, spacing: 16pt, ic(k, a.at(0), 128pt),
        box(height: 128pt, align(horizon, stack(spacing: 14pt, ..(48, 32, 16).map(px => align(center, ic(k, a.at(0), px * .75pt))))))),
      text(size: 12pt)[#text(fill: acc, weight: "extrabold", upper(k) + str(i + 1)) #h(3pt) #text(fill: hi, weight: "bold", s.at(1))]) }))
  v(1fr)
}
