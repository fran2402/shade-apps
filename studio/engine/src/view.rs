//! What the window shows of the document: PhotoCraft's composite, kept in tiles so that a stroke or a
//! pan only costs what changed, at the resolution of the screen.

use std::collections::HashMap;

use photocraft_compose::{render, render_reduced_by};
use photocraft_doc::{Document, Layer, LayerContent, LayerId};
use photocraft_geom::Rect;
use rayon::prelude::*;
use shade_office_bridge::num;
use shade_office_bridge::serde_json::Value;

use crate::lens::Pens;

/// Cells on a side of a tile. A cell is `level` by `level` document pixels.
const SIDE: i32 = 256;
/// Tiles kept: about 260 MB at most.
const KEPT: usize = 1000;
/// A picture never gets more pixels than this on a side.
const MOST: f64 = 8192.0;

/// The part of the document in the window: its top left corner, device pixels per document pixel,
/// and the size of the picture.
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct View {
    pub x: f64,
    pub y: f64,
    pub scale: f64,
    pub w: usize,
    pub h: usize,
}

impl View {
    pub fn of(v: &Value) -> Option<View> {
        let (x, y, scale) = (num(v, "x"), num(v, "y"), num(v, "scale"));
        let (w, h) = (num(v, "w").min(MOST), num(v, "h").min(MOST));
        let fine = x.is_finite() && y.is_finite() && (0.001..=256.0).contains(&scale) && w >= 1.0 && h >= 1.0;
        fine.then_some(View { x, y, scale, w: w as usize, h: h as usize })
    }

    /// The document's pixels the picture touches.
    pub fn rect(&self, bounds: Rect) -> Rect {
        let far = |at: f64, n: usize| (at + n as f64 / self.scale).ceil().clamp(-1e9, 1e9) as i32;
        let near = |at: f64| at.floor().clamp(-1e9, 1e9) as i32;
        Rect::new(near(self.x), near(self.y), far(self.x, self.w), far(self.y, self.h)).intersect(&bounds)
    }
}

struct Tile {
    /// In document pixels.
    rect: Rect,
    wide: usize,
    px: Vec<[u8; 4]>,
    /// The part that is out of date.
    stale: Rect,
}

#[derive(Default)]
pub struct Canvas {
    tiles: HashMap<(i32, i32, i32), Tile>,
    hidden: Vec<LayerId>,
    /// The document the tiles belong to.
    doc: Option<u64>,
    /// The picture as it was last, and from where.
    last: Option<(View, Vec<u8>)>,
    beside: Option<Box<Beside>>,
    /// It was drawn through the lens.
    close: bool,
}

/// What lies beside the artboards or the canvas.
struct Beside {
    /// The revision it was looked for at.
    at: u64,
    what: Option<(Document, Rect)>,
    canvas: Canvas,
}

/// Where there is paper: the artboards, or the canvas if there are none.
pub fn papers(doc: &Document) -> Vec<Rect> {
    let boards: Vec<Rect> = doc.artboards().iter().map(|b| b.2.rect).collect();
    if boards.is_empty() { vec![doc.bounds()] } else { boards }
}

/// The document as the pasteboard shows it: nothing is cut off at an artboard, and what covers
/// everything (fills, adjustments) stays on the paper. `None` if nothing sticks out.
fn spread(doc: &Document) -> Option<(Document, Rect)> {
    fn go(layers: &mut [Layer], home: Option<Rect>, plain: bool, all: &mut Rect, out: &mut bool) {
        for l in layers.iter_mut().filter(|l| l.visible) {
            let soft = if l.effects.items.is_empty() { 0 } else { 96 };
            let art = crate::vector::is_vector(l);
            match &mut l.content {
                LayerContent::Group(g) => {
                    let own = g.artboard.take().map(|b| b.rect);
                    go(&mut g.children, own.or(home), plain, all, out);
                }
                LayerContent::Fill(_) | LayerContent::Adjustment(_) | LayerContent::Filter(_) => l.visible = false,
                // (on a plain canvas only drawings go past its edge: a photo ends where it was cropped)
                _ if home.is_some() && plain && !art => l.visible = false,
                _ => {
                    let r = l.surface().map_or(Rect::EMPTY, |s| s.content_bounds());
                    if !r.is_empty() {
                        let r = r.inflate(soft);
                        *all = if all.is_empty() { r } else { all.union(&r) };
                        *out |= home.is_none_or(|h| !h.contains_rect(&r));
                    }
                }
            }
        }
    }
    let boards = !doc.artboards().is_empty();
    let mut own = doc.clone();
    let (mut all, mut out) = (Rect::EMPTY, false);
    go(&mut own.layers, (!boards).then(|| doc.bounds()), !boards, &mut all, &mut out);
    let r = Rect::new(down(all.x0, 64), down(all.y0, 64), up(all.x1, 64), up(all.y1, 64));
    (out && !r.is_empty()).then_some((own, r))
}

/// What reaches from one artboard over another is seen there too, on top, as in Illustrator: every
/// artboard gets a share of it. `None` if nothing does.
pub fn share(doc: &Document) -> Option<Document> {
    /// Where its pixels are; what covers everything (fills, adjustments) is nowhere.
    fn reach(l: &Layer) -> Rect {
        if !l.visible {
            return Rect::EMPTY;
        }
        let r = match &l.content {
            LayerContent::Fill(_) | LayerContent::Adjustment(_) | LayerContent::Filter(_) => return Rect::EMPTY,
            LayerContent::Group(g) => g.children.iter().map(reach).filter(|r| !r.is_empty()).reduce(|a, b| a.union(&b)).unwrap_or(Rect::EMPTY),
            _ => l.surface().map_or(Rect::EMPTY, |s| s.content_bounds()),
        };
        if r.is_empty() || l.effects.items.is_empty() { r } else { r.inflate(96) }
    }
    fn renew(l: &mut Layer, next: &mut u64) {
        (l.id, *next) = (LayerId(*next), *next + 1);
        if let LayerContent::Group(g) = &mut l.content {
            for l in g.children.iter_mut() {
                // (these would change what lies under them on the other artboard)
                if !l.clipped && matches!(l.content, LayerContent::Fill(_) | LayerContent::Adjustment(_) | LayerContent::Filter(_)) {
                    l.visible = false;
                }
                renew(l, next);
            }
        }
    }
    let boards: Vec<(LayerId, Rect)> = doc.artboards().iter().map(|b| (b.0, b.2.rect)).collect();
    if boards.len() < 2 {
        return None;
    }
    let mut next = 1 << 40;
    let mut gifts: Vec<(LayerId, Layer)> = vec![];
    for (own, _) in &boards {
        let Some(LayerContent::Group(g)) = doc.layer(*own).filter(|l| l.visible).map(|l| &l.content) else { continue };
        let mut to: Vec<LayerId> = vec![];
        for l in g.children.iter() {
            // (what is clipped goes where the layer under it goes)
            if !l.clipped {
                let r = reach(l);
                to = boards.iter().filter(|(id, b)| id != own && !r.intersect(b).is_empty()).map(|b| b.0).collect();
            }
            for id in &to {
                let mut l = l.clone();
                renew(&mut l, &mut next);
                gifts.push((*id, l));
            }
        }
    }
    if gifts.is_empty() {
        return None;
    }
    let mut out = doc.clone();
    for (id, l) in gifts {
        if let Some(LayerContent::Group(g)) = out.layer_mut(id).map(|l| &mut l.content) {
            g.children.push(l);
        }
    }
    Some(out)
}

/// Straight colour in 0..1 as premultiplied bytes.
pub fn bytes(p: &[f32; 4]) -> [u8; 4] {
    let a = p[3].clamp(0.0, 1.0);
    let c = |v: f32| (v.clamp(0.0, 1.0) * a * 255.0 + 0.5) as u8;
    [c(p[0]), c(p[1]), c(p[2]), (a * 255.0 + 0.5) as u8]
}

/// Down or up to a multiple of `k`.
fn down(v: i32, k: i32) -> i32 {
    v.div_euclid(k) * k
}
fn up(v: i32, k: i32) -> i32 {
    -down(-v, k)
}

impl Canvas {
    pub fn clear(&mut self) {
        self.tiles.clear();
        self.last = None;
        self.beside = None;
    }

    /// The document in the window, with whatever lies beside its paper. `revision`: the document's.
    pub fn draw(&mut self, doc: &Document, hidden: &[LayerId], damage: Option<Rect>, view: &View, revision: u64, mut pens: Option<&mut Pens>) -> Vec<u8> {
        let mut out = self.draw_in(doc, doc.bounds(), hidden, damage, view, pens.as_deref_mut());
        let papers = papers(doc);
        let spots: Vec<[usize; 4]> = papers.iter().map(|r| spot(view, r)).collect();
        if spots.iter().any(|s| *s == [0, 0, view.w, view.h]) {
            return out;
        }
        // a stroke well inside the paper changes nothing beside it
        let same = self.beside.as_ref().is_some_and(|b| match damage {
            None => false,
            Some(d) if d.is_empty() => b.at == revision,
            Some(d) => papers.iter().any(|p| p.inflate(-1).contains_rect(&d)),
        });
        let mut b = self.beside.take().filter(|_| same).unwrap_or_else(|| Box::new(Beside { at: revision, what: spread(doc), canvas: Canvas::default() }));
        b.at = revision;
        let side = b.what.as_ref().map(|(own, bounds)| b.canvas.draw_in(own, *bounds, hidden, same.then_some(Rect::EMPTY), view, pens.as_deref_mut()));
        self.beside = Some(b);
        // (fills and adjustments beside the artboards do not colour the pasteboard either)
        if side.is_none() && papers[0] == doc.bounds() {
            return out;
        }
        let wide = view.w * 4;
        out.par_chunks_mut(wide).enumerate().for_each(|(y, line)| {
            let mut from = 0;
            let mut over: Vec<_> = spots.iter().filter(|s| (s[1]..s[3]).contains(&y) && s[0] < s[2]).map(|s| (s[0], s[2])).collect();
            over.sort_unstable();
            for (a, b) in over.into_iter().chain([(view.w, view.w)]) {
                if from < a {
                    match &side {
                        Some(px) => line[from * 4..a * 4].copy_from_slice(&px[y * wide + from * 4..y * wide + a * 4]),
                        None => line[from * 4..a * 4].fill(0),
                    }
                }
                from = from.max(b);
            }
            // a pixel on the paper's edge has some of both
            let Some(px) = &side else { return };
            for [x0, y0, x1, y1] in &spots {
                if !(*y0..*y1).contains(&y) || x0 >= x1 {
                    continue;
                }
                let mut mix = |x: usize| {
                    let (u, o) = (&px[y * wide + x * 4..][..4], &mut line[x * 4..][..4]);
                    let keep = 255 - u32::from(o[3]);
                    for (o, u) in o.iter_mut().zip(u) {
                        *o = (u32::from(*o) + (u32::from(*u) * keep + 127) / 255).min(255) as u8;
                    }
                };
                if y == *y0 || y + 1 == *y1 {
                    (*x0..*x1).for_each(&mut mix);
                } else {
                    mix(*x0);
                    if x1 - x0 > 1 {
                        mix(x1 - 1);
                    }
                }
            }
        });
        out
    }

    /// `doc` without the layers in `hidden`, as premultiplied RGBA. `damage`: what changed since the
    /// last time (`None`: anything may have).
    fn draw_in(&mut self, doc: &Document, bounds: Rect, hidden: &[LayerId], damage: Option<Rect>, view: &View, pens: Option<&mut Pens>) -> Vec<u8> {
        if self.hidden != hidden || self.doc != Some(doc.id.0) || damage.is_none() {
            self.tiles.clear();
            self.last = None;
            self.hidden = hidden.to_vec();
            self.doc = Some(doc.id.0);
        }
        if let Some(d) = damage.filter(|d| !d.is_empty()) {
            for t in self.tiles.values_mut() {
                let hit = t.rect.intersect(&d);
                if !hit.is_empty() {
                    t.stale = if t.stale.is_empty() { hit } else { t.stale.union(&hit) };
                }
            }
        }
        let mut k = 1i32;
        while view.scale * f64::from(k) <= 0.5 && k < 64 {
            k *= 2;
        }
        // hiding layers costs a copy of the tree, not of the pixels
        let less = (!hidden.is_empty()).then(|| {
            let mut d = doc.clone();
            for id in hidden {
                if let Some(l) = d.layer_mut(*id) {
                    l.visible = false;
                }
            }
            d
        });
        let pens = pens.filter(|_| crate::lens::wanted(less.as_ref().unwrap_or(doc), view));
        if std::mem::replace(&mut self.close, pens.is_some()) != pens.is_some() {
            self.last = None;
        }
        if let Some(pens) = pens {
            let out = self.draw_close(less.as_ref().unwrap_or(doc), bounds, damage, view, pens);
            self.last = Some((*view, out.clone()));
            return out;
        }
        // from the same place, only the rows with something new are made again
        let last = self.last.take().filter(|(v, _)| v == view);
        let rows = match (&last, damage) {
            (Some(_), Some(d)) if d.is_empty() => 0..0,
            (Some(_), Some(d)) => {
                let near = (f64::from(k) * view.scale).ceil() + 2.0;
                let at = |y: i32, by: f64| ((f64::from(y) - view.y) * view.scale + by).clamp(0.0, view.h as f64) as usize;
                at(d.y0, -near)..at(d.y1, near + 1.0)
            }
            _ => 0..view.h,
        };
        let mut out = last.map_or_else(|| vec![0u8; view.w * view.h * 4], |(_, px)| px);
        let seen = view.rect(bounds);
        if seen.is_empty() {
            return out;
        }
        let doc = less.as_ref().unwrap_or(doc);
        self.fill(share(doc).as_ref().unwrap_or(doc), bounds, seen, k);
        // in between, a screen pixel over an edge gets its share of both sides
        if view.scale == 1.0 || view.scale >= 4.0 {
            self.enlarge(view, bounds, rows, &mut out);
        } else {
            self.reduce(view, k, bounds, rows, &mut out);
        }
        self.last = Some((*view, out.clone()));
        out
    }

    /// Through the lens. What the last picture has of this one is moved along: only what came into
    /// sight, and what changed, is drawn.
    fn draw_close(&mut self, doc: &Document, bounds: Rect, damage: Option<Rect>, view: &View, pens: &mut Pens) -> Vec<u8> {
        let (w, h) = (view.w, view.h);
        let mut out = vec![0u8; w * h * 4];
        let mut spots = vec![[0, 0, w, h]];
        if let (Some((was, px)), Some(d)) = (self.last.take(), damage)
            && (was.scale, was.w, was.h) == (view.scale, w, h)
        {
            let by = [view.x - was.x, view.y - was.y].map(|d| d * view.scale);
            let [dx, dy] = by.map(|d| d.round() as i64);
            if by.iter().all(|d| (d - d.round()).abs() < 1e-3) && dx.unsigned_abs() < w as u64 && dy.unsigned_abs() < h as u64 {
                // the columns and rows of this picture that the last one has
                let has = |d: i64, n: usize| ((-d).max(0) as usize, (n as i64 - d.max(0)) as usize);
                let ((x0, x1), (y0, y1)) = (has(dx, w), has(dy, h));
                for y in y0..y1 {
                    let from = ((y as i64 + dy) as usize * w + (x0 as i64 + dx) as usize) * 4;
                    out[(y * w + x0) * 4..(y * w + x1) * 4].copy_from_slice(&px[from..from + (x1 - x0) * 4]);
                }
                spots = vec![[0, 0, w, y0], [0, y1, w, h], [0, y0, x0, y1], [x1, y0, w, y1]];
                if !d.is_empty() {
                    spots.push(spot(view, &d.inflate(2)));
                }
            }
        }
        let shared = share(doc);
        for s in spots.into_iter().filter(|s| s[0] < s[2] && s[1] < s[3]) {
            crate::lens::draw(shared.as_ref().unwrap_or(doc), bounds, view, s, pens, &mut out);
        }
        out
    }

    /// Make every tile that shows `seen` at level `k` current.
    fn fill(&mut self, doc: &Document, bounds: Rect, seen: Rect, k: i32) {
        let span = SIDE * k;
        if self.tiles.len() > KEPT {
            self.tiles.clear();
        }
        for ty in seen.y0.div_euclid(span)..=(seen.y1 - 1).div_euclid(span) {
            for tx in seen.x0.div_euclid(span)..=(seen.x1 - 1).div_euclid(span) {
                let rect = Rect::new(tx * span, ty * span, (tx + 1) * span, (ty + 1) * span).intersect(&bounds);
                let t = self.tiles.entry((k, tx, ty)).or_insert_with(|| {
                    let (w, h) = (rect.width().div_ceil(k as u32) as usize, rect.height().div_ceil(k as u32) as usize);
                    Tile { rect, wide: w, px: vec![[0; 4]; w * h], stale: rect }
                });
                if t.stale.is_empty() {
                    continue;
                }
                let part = Rect::new(down(t.stale.x0, k), down(t.stale.y0, k), up(t.stale.x1, k), up(t.stale.y1, k)).intersect(&t.rect);
                let got = if k == 1 { render(doc, part) } else { render_reduced_by(doc, part, k as u32) };
                let (x0, y0) = (((part.x0 - t.rect.x0) / k) as usize, ((part.y0 - t.rect.y0) / k) as usize);
                let w = got.rect.width() as usize;
                for (row, line) in got.px.chunks(w.max(1)).enumerate() {
                    let at = (y0 + row) * t.wide + x0;
                    for (o, p) in t.px[at..at + w].iter_mut().zip(line) {
                        *o = bytes(p);
                    }
                }
                t.stale = Rect::EMPTY;
            }
        }
    }

    /// The cells `x0..x1` of row `y`; nothing where there is no document.
    fn row(&self, k: i32, y: i32, x0: i32, x1: i32, out: &mut Vec<[u8; 4]>) {
        out.clear();
        out.resize((x1 - x0).max(0) as usize, [0; 4]);
        let (ty, dy) = (y.div_euclid(SIDE), y.rem_euclid(SIDE) as usize);
        for tx in x0.div_euclid(SIDE)..=(x1 - 1).div_euclid(SIDE) {
            let Some(t) = self.tiles.get(&(k, tx, ty)) else { continue };
            // (beside the paper the first tiles begin somewhere inside their span)
            let (left, top) = (t.rect.x0.div_euclid(k), (t.rect.y0.div_euclid(k) - ty * SIDE) as usize);
            let (a, b) = (x0.max(left), x1.min(left + t.wide as i32));
            if a >= b || dy < top || (dy - top + 1) * t.wide > t.px.len() {
                continue;
            }
            let from = (dy - top) * t.wide + (a - left) as usize;
            let n = (b - a) as usize;
            out[(a - x0) as usize..][..n].copy_from_slice(&t.px[from..from + n]);
        }
    }

    /// Actual size and much larger: every document pixel is a square of its own.
    fn enlarge(&self, v: &View, bounds: Rect, rows: std::ops::Range<usize>, out: &mut [u8]) {
        let at = |from: f64, i: usize| (from + (i as f64 + 0.5) / v.scale).floor() as i32;
        let (x0, x1) = (at(v.x, 0), at(v.x, v.w - 1) + 1);
        let xs: Vec<usize> = (0..v.w).map(|i| (at(v.x, i) - x0) as usize).collect();
        out[rows.start * v.w * 4..rows.end * v.w * 4].par_chunks_mut(v.w * 4).enumerate().for_each_init(Vec::new, |cells, (j, line)| {
            let j = j + rows.start;
            let y = at(v.y, j);
            if y < bounds.y0 || y >= bounds.y1 {
                return;
            }
            self.row(1, y, x0, x1, cells);
            for (o, x) in line.as_chunks_mut::<4>().0.iter_mut().zip(&xs) {
                *o = cells[*x];
            }
        });
    }

    /// Every other size: each screen pixel is the average of the cells under it (at most three
    /// a side, since a level halves until fewer are left).
    fn reduce(&self, v: &View, k: i32, bounds: Rect, rows: std::ops::Range<usize>, out: &mut [u8]) {
        let size = 1.0 / (v.scale * f64::from(k));
        // the last column and row of cells hold fewer pixels where the document ends inside them
        let shares = |from: f64, n: usize, start: i32, end: i32| -> Vec<(i32, [f32; 4])> {
            let (start, end) = (f64::from(start) / f64::from(k), f64::from(end) / f64::from(k));
            (0..n)
                .map(|i| {
                    let a = from / f64::from(k) + i as f64 * size;
                    let first = a.floor();
                    let mut w = [0f32; 4];
                    for (c, w) in w.iter_mut().enumerate() {
                        let cell = first + c as f64;
                        *w = (((a + size).min(cell + 1.0).min(end) - a.max(cell).max(start)) / size).max(0.0) as f32;
                    }
                    (first as i32, w)
                })
                .collect()
        };
        let xs = shares(v.x, v.w, bounds.x0, bounds.x1);
        let ys = shares(v.y, v.h, bounds.y0, bounds.y1);
        let (x0, x1) = (xs[0].0, xs[v.w - 1].0 + 4);
        out[rows.start * v.w * 4..rows.end * v.w * 4].par_chunks_mut(v.w * 4).enumerate().for_each_init(
            || (Vec::new(), Vec::new()),
            |(cells, sum), (j, line)| {
                let j = j + rows.start;
                let (first, ws) = &ys[j];
                sum.clear();
                sum.resize(v.w, [0f32; 4]);
                for (r, wy) in ws.iter().enumerate().filter(|(_, w)| **w > 0.0) {
                    self.row(k, first + r as i32, x0, x1, cells);
                    for (s, (cx, wx)) in sum.iter_mut().zip(&xs) {
                        for (c, wx) in wx.iter().enumerate().filter(|(_, w)| **w > 0.0) {
                            let p = cells[(cx - x0) as usize + c];
                            for (s, p) in s.iter_mut().zip(p) {
                                *s += f32::from(p) * wx * wy;
                            }
                        }
                    }
                }
                for (o, s) in line.as_chunks_mut::<4>().0.iter_mut().zip(sum.iter()) {
                    *o = s.map(|v| (v + 0.5) as u8);
                }
            },
        );
    }
}

/// Lay `top` over `under` (both premultiplied) at `opacity`.
pub fn over(under: &mut [u8], top: &[u8], wide: usize, opacity: f32) {
    let o = (opacity.clamp(0.0, 1.0) * 255.0 + 0.5) as u32;
    if o == 0 {
        return;
    }
    under.par_chunks_mut(wide * 4).zip(top.par_chunks(wide * 4)).for_each(|(u, t)| {
        for (u, t) in u.as_chunks_mut::<4>().0.iter_mut().zip(t.as_chunks::<4>().0) {
            if t[3] == 0 {
                continue;
            }
            let t = t.map(|v| (u32::from(v) * o + 127) / 255);
            let keep = 255 - t[3];
            for (u, t) in u.iter_mut().zip(t) {
                *u = (t + (u32::from(*u) * keep + 127) / 255).min(255) as u8;
            }
        }
    });
}

/// The picture's pixels that lie in `r`.
pub fn spot(v: &View, r: &Rect) -> [usize; 4] {
    let at = |edge: i32, from: f64, n: usize| ((f64::from(edge) - from) * v.scale).round().clamp(0.0, n as f64) as usize;
    [at(r.x0, v.x, v.w), at(r.y0, v.y, v.h), at(r.x1, v.x, v.w), at(r.y1, v.y, v.h)]
}

/// The outline of the selection, white where its edge runs.
pub fn ants(doc: &Document, v: &View) -> Option<Vec<u8>> {
    let s = doc.selection.as_ref()?;
    let (w, h) = (v.w + 1, v.h + 1);
    let x = |i: usize| (v.x + (i as f64 + 0.5) / v.scale).floor() as i32;
    let xs: Vec<i32> = (0..w).map(x).collect();
    let (x0, x1) = (xs[0].max(0), (xs[w - 1] + 1).min(doc.size.width as i32));
    let mut inside = vec![false; w * h];
    if x0 < x1 {
        inside.par_chunks_mut(w).enumerate().for_each_init(Vec::new, |line, (j, row)| {
            let y = (v.y + (j as f64 + 0.5) / v.scale).floor() as i32;
            if y < 0 || y >= doc.size.height as i32 {
                return;
            }
            s.read_region_into(Rect::new(x0, y, x1, y + 1), line);
            for (o, x) in row.iter_mut().zip(&xs) {
                *o = *x >= x0 && *x < x1 && line[(x - x0) as usize] >= 0.5;
            }
        });
    }
    let mut out = vec![0u8; v.w * v.h * 4];
    out.par_chunks_mut(v.w * 4).enumerate().for_each(|(j, line)| {
        for (i, o) in line.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            let here = inside[j * w + i];
            if here != inside[j * w + i + 1] || here != inside[(j + 1) * w + i] {
                *o = [255; 4];
            }
        }
    });
    Some(out)
}

/// The Quick Mask: its color over what isn't selected.
pub fn veil(doc: &Document, v: &View) -> Option<Vec<u8>> {
    let q = doc.quick_mask.as_ref()?;
    let ink = q.color.to_rgb().map(|c| c.clamp(0.0, 1.0) * 255.0);
    let xs: Vec<i32> = (0..v.w).map(|i| (v.x + (i as f64 + 0.5) / v.scale).floor() as i32).collect();
    let (x0, x1) = (xs.first()?.max(&0).to_owned(), (xs.last()? + 1).min(doc.size.width as i32));
    let mut out = vec![0u8; v.w * v.h * 4];
    if x0 >= x1 {
        return Some(out);
    }
    out.par_chunks_mut(v.w * 4).enumerate().for_each_init(Vec::new, |line, (j, row)| {
        let y = (v.y + (j as f64 + 0.5) / v.scale).floor() as i32;
        if y < 0 || y >= doc.size.height as i32 {
            return;
        }
        q.surface.read_region_into(Rect::new(x0, y, x1, y + 1), line);
        for (o, x) in row.as_chunks_mut::<4>().0.iter_mut().zip(&xs) {
            if *x >= x0 && *x < x1 {
                let a = (q.overlay_coverage(line[(x - x0) as usize]) * q.opacity).clamp(0.0, 1.0);
                *o = [ink[0] * a, ink[1] * a, ink[2] * a, a * 255.0].map(|c| c as u8);      // premultiplied
            }
        }
    });
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use photocraft_engine::Session;
    use shade_office_bridge::serde_json::json;

    fn striped() -> Session {
        let mut s = Session::new();
        s.execute("file.new", json!({ "width": 700, "height": 500, "background": "white" })).unwrap();
        s.execute("layer.new.layer", json!({})).unwrap();
        for i in 0..7 {
            let x = i * 100;
            s.execute("select.rect", json!({ "x": x, "y": 40, "width": 50, "height": 300 })).unwrap();
            s.execute("edit.fill", json!({ "contents": "color", "color": "#cc3311" })).unwrap();
        }
        s.execute("select.deselect", json!({})).unwrap();
        s
    }

    fn views() -> [View; 4] {
        [
            View { x: 0.0, y: 0.0, scale: 1.0, w: 700, h: 500 },
            View { x: -20.3, y: 10.7, scale: 0.37, w: 300, h: 220 },
            View { x: 90.5, y: 30.0, scale: 6.0, w: 400, h: 300 },
            View { x: -300.0, y: -200.0, scale: 0.12, w: 200, h: 150 },
        ]
    }

    /// Redrawing only the damage gives the same picture as drawing it all.
    #[test]
    fn damage_is_enough() {
        for v in views() {
            let mut s = striped();
            let mut c = Canvas::default();
            c.draw(&s.active().unwrap().doc.clone(), &[], None, &v, 1, None);
            let was = s.active().unwrap().revision;
            s.execute("paint.stroke", json!({ "points": [[110, 60], [300, 200]], "size": 40, "hardness": 0.4, "color": "#2244ff" })).unwrap();
            let st = s.active().unwrap();
            let part = c.draw(&st.doc, &[], st.damage_since(was), &v, 2, None);
            let whole = Canvas::default().draw(&st.doc, &[], None, &v, 1, None);
            assert!(part == whole, "at {v:?}");
        }
    }

    #[test]
    fn white_stays_white_at_every_size_and_nothing_is_drawn_outside() {
        let mut s = Session::new();
        s.execute("file.new", json!({ "width": 333, "height": 201, "background": "white" })).unwrap();
        let doc = s.active().unwrap().doc.clone();
        for scale in [0.07, 0.3, 0.5, 0.77, 1.0, 1.5, 9.0] {
            let v = View { x: -40.0, y: -40.0, scale, w: 400, h: 300 };
            let got = Canvas::default().draw(&doc, &[], None, &v, 1, None);
            let at = |x: f64, y: f64| {
                let (i, j) = (((x - v.x) * scale) as usize, ((y - v.y) * scale) as usize);
                (i < v.w && j < v.h).then(|| <[u8; 4]>::try_from(&got[(j * v.w + i) * 4..][..4]).unwrap())
            };
            if let Some(p) = at(100.0, 100.0) {
                assert_eq!(p, [255; 4], "inside at {scale}");
            }
            assert_eq!(at(-40.0, -40.0), Some([0; 4]), "outside at {scale}");
        }
    }
}
