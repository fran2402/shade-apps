#!/usr/bin/env python3
# needs fonttools + shapely: python tools/iconart.py > art.json, then paste into common/qml/Icons.qml
# Builds the GitHub folder: Phosphor's folder-simple with Phosphor's github-logo cut into its
# bottom-right corner, per weight. Output: SVG paths in em units (x right, y down from the baseline).
import sys, json
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen
from shapely.geometry import Polygon, MultiPolygon
from shapely.ops import unary_union
from shapely import affinity

FONTS = __import__("os").path.dirname(__file__) + "/../common/fonts/Phosphor-%s.ttf"
STEPS = 16

class Flat(BasePen):
    def __init__(self, gs):
        super().__init__(gs); self.rings = []; self.cur = []
    def _moveTo(self, p): self.cur = [p]
    def _lineTo(self, p): self.cur.append(p)
    def _curveToOne(self, a, b, c):
        p0 = self.cur[-1]
        for i in range(1, STEPS + 1):
            t = i / STEPS; u = 1 - t
            self.cur.append(tuple(u**3*p0[k] + 3*u*u*t*a[k] + 3*u*t*t*b[k] + t**3*c[k] for k in (0, 1)))
    def _qCurveToOne(self, a, b):
        p0 = self.cur[-1]
        for i in range(1, STEPS + 1):
            t = i / STEPS; u = 1 - t
            self.cur.append(tuple(u*u*p0[k] + 2*u*t*a[k] + t*t*b[k] for k in (0, 1)))
    def _closePath(self):
        if len(self.cur) > 2: self.rings.append(self.cur)
        self.cur = []
    _endPath = _closePath

def glyph(weight, cp):
    f = TTFont(FONTS % weight)
    gs = f.getGlyphSet(); pen = Flat(gs)
    gs[f.getBestCmap()[cp]].draw(pen)
    g = Polygon()
    for r in pen.rings:                       # even-odd, like the font's own contours
        g = g.symmetric_difference(Polygon(r).buffer(0))
    return g, pen.rings

def silhouette(rings):
    return unary_union([Polygon(r).buffer(0) for r in rings])

def svg(geom):
    polys = geom.geoms if isinstance(geom, MultiPolygon) else [geom]
    out = []
    for p in polys:
        for ring in [p.exterior] + list(p.interiors):
            pts = list(ring.coords)[:-1]
            out.append("M" + " L".join("%.4f %.4f" % (x / 1024, -y / 1024) for x, y in pts) + " Z")
    return " ".join(out)

SCALE = float(sys.argv[1]) if len(sys.argv) > 1 else 0.56
WEIGHT = 0.85                                 # the cat's strokes against the folder's: lighter keeps
                                              # its gaps (tail, legs) open at the smaller size
GAP = 0.6                                     # the cut around the cat, in strokes

def stroke_of(g):
    return 2 * g.area / g.length              # a ribbon's width: area over half its outline

def pieces(g, keep):
    parts = g.geoms if isinstance(g, MultiPolygon) else [g]
    return unary_union([p for p in parts if p.area >= keep])

def compose(weight, folder_cp, logo_cp):
    """→ (outline with the cat cut in, placing function, the cut)"""
    folder, _ = glyph(weight, folder_cp)
    logo, lrings = glyph(weight, logo_cp)
    fb = folder.bounds
    lb = silhouette(lrings).bounds
    # the cat's bottom-right sits on the folder's bottom-right corner
    def place(g):
        g = affinity.scale(g, SCALE, SCALE, origin=(lb[2], lb[1]))
        return affinity.translate(g, fb[2] - lb[2], fb[1] - lb[1])
    stroke = stroke_of(folder)
    grow = (stroke * WEIGHT - stroke_of(logo) * SCALE) / 2  # the scaled cat's strokes back up
    cat = place(logo).buffer(grow, join_style=1)
    # the grown cat still ends on the folder's corner, inside the glyph's box
    dx, dy = fb[2] - cat.bounds[2], fb[1] - cat.bounds[1]
    fit = lambda g: affinity.translate(place(g), dx, dy)
    cat = affinity.translate(cat, dx, dy)
    hole = fit(silhouette(lrings)).buffer(grow + stroke * GAP, join_style=1)
    cut = pieces(folder.difference(hole), folder.area * 0.04)   # no slivers left by the corner
    return cut.union(cat).simplify(1.0), fit, hole

bold, _, _ = compose("Bold", 0xe25a, 0xe576)
front, place, hole = compose("Duotone", 0xe25b, 0xe577)
backFolder, _ = glyph("Duotone", 0xe25a)
backCat, _ = glyph("Duotone", 0xe576)
back = pieces(backFolder.difference(hole), backFolder.area * 0.04).union(place(backCat)).simplify(1.0)
art = {
    "bold": svg(bold), "back": svg(back), "front": svg(front),
}
json.dump(art, sys.stdout)
