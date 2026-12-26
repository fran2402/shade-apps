// Round 3: typst compile round3.typ "Shade icons - Round 3.pdf"
#let ground = rgb("#1a1511")
#let raised = rgb("#211c18")
#let rule = rgb("#443b36")
#let hi = rgb("#e6dcd5")
#let body = rgb("#c8bbb2")
#let muted = rgb("#afa299")
#let acc = rgb("#edb792")
#let paper = rgb("#efe9e4")
#set document(title: "Shade icons: round 3")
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
  ("p", "P", "Groove", [A flat tile, the icon, and three thin lines that follow its outside. Nothing crosses the icon itself.]),
  ("pf", "PF", "Groove, flat steps", [The same drawings with flat steps of color in place of the lines.]),
  ("q", "Q", "Fields", [The object is dark, the tile is light, and one line lies between them.]),
  ("r", "R", "Macro", [One very heavy line in one color.]),
  ("s", "S", "Halo", [Complete objects without a tile, each in a dark surround with a bright rim.]),
  ("t", "T", "Overprint", [A heavy line printed twice, slightly apart, in two inks. Where they overlap, the color is darkest.]),
  ("u", "U", "Engraving", [Level lines fill the ground and stop short of the icon.]),
)
#title[Shade icons, round 3]
#v(-4pt)
Seven sets, redrawn after a review in which the icons were named without labels.
#v(1fr)
#grid(columns: (150pt,) + (1fr,) * 17, row-gutter: 17pt, align: center + horizon,
  [], ..range(17).map(i => text(size: 12pt, fill: muted, weight: "bold", str(i + 1))),
  ..sets.map(((k, id, name, _)) => (align(left)[#box(width: 26pt, text(fill: acc, weight: "extrabold", size: 14pt, id)) #text(size: 12pt, fill: hi, weight: "bold", if k == "pf" { "Flat steps" } else { name })],
    ..apps.map(a => ic(k, a.at(0), 50pt)))).flatten(),
  [], ..apps.map(a => text(size: 9.5pt, a.at(1))))
#v(1fr)
#for (k, id, name, what) in sets {
  pagebreak()
  title[#text(fill: acc, id) #name]
  v(-4pt)
  what
  v(1fr)
  let cell(i) = stack(spacing: 9pt, ic(k, apps.at(i).at(0), 112pt), text(size: 11.5pt)[#text(fill: muted, id + str(i + 1)) #h(2pt) #text(fill: hi, weight: "bold", apps.at(i).at(1))])
  align(center, grid(columns: (1fr,) * 9, align: center, ..range(9).map(cell)))
  v(24pt)
  align(center, block(width: 88.9%, grid(columns: (1fr,) * 8, align: center, ..range(9, 17).map(cell))))
  v(1fr)
  let strip(bg, ink) = block(fill: bg, radius: 5pt, inset: (x: 18pt, y: 15pt), width: 100%,
    stack(spacing: 13pt, ..(32, 24, 16).map(px => grid(columns: (44pt,) + (1fr,) * 17, align: center + horizon,
      align(left, text(size: 10.5pt, fill: ink)[#px px]), ..apps.map(a => ic(if k == "p" and px < 32 { "ps" } else { k }, a.at(0), px * .75pt))))))
  grid(columns: (1fr, 1fr), column-gutter: 20pt, strip(raised, muted), strip(paper, rgb("#5d5149")))
}
