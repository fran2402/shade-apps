// Groove, the merged set: typst compile groove.typ "Shade icons - Groove.pdf"
#let ground = rgb("#1a1511")
#let raised = rgb("#211c18")
#let rule = rgb("#443b36")
#let hi = rgb("#e6dcd5")
#let body = rgb("#c8bbb2")
#let muted = rgb("#afa299")
#let acc = rgb("#edb792")
#let paper = rgb("#efe9e4")
#set document(title: "Shade icons: Groove")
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

#let label(i) = text(size: 11.5pt)[#text(fill: muted, "P" + str(i + 1)) #h(2pt) #text(fill: hi, weight: "bold", apps.at(i).at(1))]
#let two(w, gap, rowgap) = {
  let cell(i) = stack(spacing: 10pt, ic("p", apps.at(i).at(0), w), label(i))
  align(center, grid(columns: (1fr,) * 9, align: center, ..range(9).map(cell)))
  v(rowgap)
  align(center, block(width: 88.9%, grid(columns: (1fr,) * 8, align: center, ..range(9, 17).map(cell))))
}

#title[Groove]
#v(-4pt)
#box(width: 800pt)[One stroke per app, drawn so near that it runs off the tile, and pressed into the color in three steps, each deeper one in more shade.]
#v(1fr)
#two(108pt, 0pt, 34pt)
#v(1.4fr)

#pagebreak()
#title[From three sets to one]
#v(1fr)
#let from(k, name, what) = (align(left)[#text(size: 15pt, fill: if k == "p" { acc } else { hi }, weight: "extrabold", name) #v(-5pt) #text(size: 11.5pt, what)],
  ..("write", "studio", "audio", "photos", "slides", "film", "develop").map(a => ic(k, a, if k == "p" { 116pt } else { 84pt })))
#grid(columns: (220pt,) + (1fr,) * 7, row-gutter: 26pt, align: center + horizon,
  ..from("i", "One Line", "Gives the drawing: a single stroke of one weight"),
  ..from("h", "Relief", "Gives the depth: steps that darken toward the subject"),
  ..from("e", "Close-Up", "Gives the tile: full color, subject cropped by the edge"),
  grid.cell(colspan: 8, line(length: 100%, stroke: 1pt + rule)),
  ..from("p", "Groove", "All three"))
#v(1fr)

#pagebreak()
#title[Sizes]
#v(-4pt)
#box(width: 800pt)[At 24 px and below a second drawing takes over: a heavier line in a single step.]
#v(1fr)
#let strip(bg, ink) = block(fill: bg, radius: 5pt, inset: (x: 26pt, y: 22pt), width: 100%,
  stack(spacing: 18pt, ..((64, "p"), (48, "p"), (32, "p"), (24, "ps"), (16, "ps")).map(((px, k)) => grid(columns: (60pt,) + (1fr,) * 17, align: center + horizon,
    align(left, text(size: 12pt, fill: ink)[#px px]), ..apps.map(a => ic(k, a.at(0), px * .75pt))))))
#strip(raised, muted)
#v(20pt)
#strip(paper, rgb("#5d5149"))
#v(1fr)

#for (a, b) in ((0, 6), (6, 12), (12, 17)) {
  pagebreak()
  v(1fr)
  grid(columns: (1fr,) * 3, row-gutter: 34pt, align: center, ..range(a, b).map(i => stack(spacing: 14pt, ic("p", apps.at(i).at(0), 272pt), label(i))))
  v(1fr)
}
