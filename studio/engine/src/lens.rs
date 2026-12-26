//! Closer than the document's own pixels: the part in sight as a document of screen pixels. Photos are
//! enlarged, vector layers are drawn anew, and masks, styles and fills grow along, so shapes stay sharp
//! wherever they lie among the layers.

use photocraft_compose::{effects, has_filter_layers, proxy, render, spatial_reach_in};
use photocraft_doc::{Document, Effect, Fill, Layer, LayerContent, Size};
use photocraft_geom::{Affine as Place, Rect};
use photocraft_raster::Surface;
use rayon::prelude::*;

use crate::vector::Vectors;
use crate::view::View;

/// Who draws the vector layers; `now`: the art in hand counts, not only what is in the document.
pub struct Pens<'a> {
    pub v: &'a mut Vectors,
    pub now: bool,
}

/// Whether the picture gains by it. What reads the picture around a pixel (grain, clarity, filter
/// layers) would look different in another size: such documents stay as their pixels are.
pub fn wanted(doc: &Document, view: &View) -> bool {
    fn shapes(layers: &[Layer]) -> bool {
        layers.iter().any(|l| l.visible && (crate::vector::redrawn(l) || l.children().is_some_and(shapes)))
    }
    view.scale > 1.0 && shapes(&doc.layers) && !proxy::has_active_grain(doc) && !has_filter_layers(doc) && spatial_reach_in(&doc.layers) == 0
}

struct Lens {
    k: f64,
    /// Where the document's corner comes to lie.
    by: [f64; 2],
    /// Screen pixel 0, 0 is here.
    at: [i32; 2],
    /// What has to be there: the part that is drawn, and as far around it as styles reach.
    part: Rect,
}

impl Lens {
    fn place(&self) -> Place {
        Place { m: [self.k, 0.0, 0.0, self.k, self.by[0], self.by[1]] }
    }

    fn area(&self, r: &Rect) -> Rect {
        let [x, y] = self.by;
        let to = |v: i32, by: f64| (f64::from(v) * self.k + by).round() as i32;
        Rect::new(to(r.x0, x), to(r.y0, y), to(r.x1, x), to(r.y1, y))
    }

    /// For every pixel from `from` to `to`: the two source pixels under it, and the share of the second.
    fn shares(&self, from: i32, to: i32, by: f64) -> Vec<(i32, f32)> {
        (from..to)
            .map(|p| {
                let a = (f64::from(p) - by) / self.k;
                let size = 1.0 / self.k;
                if self.k >= 4.0 {
                    return ((a + size / 2.0).floor() as i32, 0.0);
                }
                let first = (a + 1e-9).floor();
                (first as i32, ((a + size - first - 1.0) / size).clamp(0.0, 1.0) as f32)
            })
            .collect()
    }

    fn surface(&self, s: &Surface, framed: bool) -> Surface {
        let mut out = Surface::with_default(s.format(), &s.default_pixel());
        let b = s.content_bounds();
        if b.is_empty() {
            return out;
        }
        let all = self.area(&b);
        let r = Rect::new(all.x0 - 1, all.y0 - 1, all.x1 + 1, all.y1 + 1).intersect(&self.part);
        if !r.is_empty() {
            let (xs, ys) = (self.shares(r.x0, r.x1, self.by[0]), self.shares(r.y0, r.y1, self.by[1]));
            let from = Rect::new(xs[0].0, ys[0].0, xs[xs.len() - 1].0 + 2, ys[ys.len() - 1].0 + 2);
            let src = s.read_region(from);
            let wide = from.width() as usize;
            let n = src.len() / (wide * from.height() as usize).max(1);
            let alpha = s.format().alpha;
            let mut px = vec![0f32; r.width() as usize * r.height() as usize * n];
            px.par_chunks_mut(r.width() as usize * n).zip(&ys).for_each(|(line, (y, wy))| {
                let row = (y - from.y0) as usize * wide;
                for (o, (x, wx)) in line.chunks_exact_mut(n).zip(&xs) {
                    let i = (row + (x - from.x0) as usize) * n;
                    if *wx == 0.0 && *wy == 0.0 {
                        o.copy_from_slice(&src[i..i + n]);
                        continue;
                    }
                    let mut seen = 0.0;
                    for (i, w) in [(i, (1.0 - wx) * (1.0 - wy)), (i + n, wx * (1.0 - wy)), (i + wide * n, (1.0 - wx) * wy), (i + wide * n + n, wx * wy)] {
                        let p = &src[i..i + n];
                        // (a clear pixel's color does not count)
                        let a = if alpha { w * p[n - 1] } else { w };
                        seen += a;
                        for (o, p) in o.iter_mut().zip(p) {
                            *o += p * a;
                        }
                    }
                    if seen > 0.0 {
                        o.iter_mut().for_each(|o| *o /= seen);
                    }
                    if alpha {
                        o[n - 1] = seen;
                    }
                }
            });
            out.write_region_par(r, &px);
        }
        if framed {
            self.frame(&mut out, all);
        }
        out
    }

    /// A gradient or pattern of a style is laid out over the whole layer: corners that are out of sight
    /// are marked, with next to nothing.
    fn frame(&self, s: &mut Surface, all: Rect) {
        if !s.format().alpha || all.is_empty() {
            return;
        }
        for (x, y) in [(all.x0, all.y0), (all.x1 - 1, all.y1 - 1)] {
            if !self.part.contains(x, y) {
                let mut p = s.default_pixel();
                if let Some(a) = p.last_mut() {
                    *a = 1.0 / 255.0;
                }
                s.write_region(Rect::new(x, y, x + 1, y + 1), &p);
            }
        }
    }

    fn fill(&self, f: &mut Fill) {
        if let Fill::Pattern { scale, phase, .. } = f {
            *scale *= self.k as f32;
            *phase = (phase.0 * self.k as f32, phase.1 * self.k as f32);
        }
    }

    fn layer(&self, l: &mut Layer, doc: &Document, pens: &mut Pens) {
        if !l.visible {
            return;
        }
        let k = self.k as f32;
        let framed = !l.effects.items.is_empty();
        if framed {
            photocraft_engine::image_cmds::scale_effects_preview(&mut l.effects, k);
            for e in &mut l.effects.items {
                if let Effect::PatternOverlay { phase, .. } = e {
                    *phase = (phase.0 * k, phase.1 * k);
                }
            }
        }
        if let Some(f) = &mut l.frame {
            f.transform = self.place().mul(&f.transform);
            if let Some(s) = &mut f.stroke {
                s.width *= k;
            }
        }
        if let Some(m) = &mut l.mask {
            m.surface = self.surface(&m.surface, false);
            m.feather *= k;
        }
        if let Some(m) = &mut l.vector_mask {
            m.path = m.path.transform(&self.place());
            m.feather *= k;
        }
        l.fill_cache = None;
        let drawn = if crate::vector::redrawn(l) { pens.v.drawn(l, pens.now, crate::vector::kurbo(&self.place()), self.part, doc.pixel_format()) } else { None };
        if let Some((mut s, all)) = drawn {
            if framed {
                self.frame(&mut s, all);
            }
            l.content = LayerContent::Raster(s);
            return;
        }
        match &mut l.content {
            LayerContent::Group(g) => {
                if let Some(b) = &mut g.artboard {
                    b.rect = self.area(&b.rect);
                }
                if let Some(s) = &mut g.frame_stroke {
                    s.width *= k;
                }
                for l in &mut g.children {
                    self.layer(l, doc, pens);
                }
            }
            LayerContent::Fill(f) => self.fill(f),
            LayerContent::Raster(s) => *s = self.surface(s, framed),
            _ => {
                if let Some(s) = l.surface().map(|s| self.surface(s, framed)) {
                    l.content = LayerContent::Raster(s);
                }
            }
        }
    }
}

/// How far styles and soft masks reach, in document pixels.
fn margin(layers: &[Layer]) -> f64 {
    layers
        .iter()
        .filter(|l| l.visible)
        .map(|l| {
            let soft = l.mask.as_ref().map_or(0.0, |m| m.feather).max(l.vector_mask.as_ref().map_or(0.0, |m| m.feather));
            f64::from(effects::margin(l)).max(f64::from(soft) * 3.0).max(l.children().map_or(0.0, margin))
        })
        .fold(0.0, f64::max)
}

/// Draw the part `spot` (screen pixels: left, top, right, bottom) of `view` into the picture `out`.
pub fn draw(doc: &Document, bounds: Rect, view: &View, spot: [usize; 4], pens: &mut Pens, out: &mut [u8]) {
    let k = view.scale;
    let at = [view.x, view.y].map(|v| (v * k).round());
    let by = [at[0] - view.x * k, at[1] - view.y * k];
    let at = at.map(|v| v as i32);
    let far = (margin(&doc.layers) * k).ceil().min(1500.0) as i32;
    let mut lens = Lens { k, by, at, part: Rect::EMPTY };
    let s = spot.map(|v| v as i32);
    let r = Rect::new(s[0] + at[0], s[1] + at[1], s[2] + at[0], s[3] + at[1]);
    let wide = view.w * 4;
    for y in spot[1]..spot[3] {
        out[y * wide + spot[0] * 4..y * wide + spot[2] * 4].fill(0);
    }
    let r = r.intersect(&lens.area(&bounds));
    if r.is_empty() {
        return;
    }
    lens.part = r.inflate(far + 1);
    let mut own = doc.clone();
    own.size = Size::new((f64::from(doc.size.width) * k).ceil() as u32 + 1, (f64::from(doc.size.height) * k).ceil() as u32 + 1);
    (own.selection, own.quick_mask) = (None, None);
    for l in &mut own.layers {
        lens.layer(l, doc, pens);
    }
    for c in &mut own.channels {
        c.surface = lens.surface(&c.surface, false);
    }
    let got = render(&own, r);
    let n = got.rect.width() as usize;
    let left = (got.rect.x0 - lens.at[0]) as usize;
    let top = (got.rect.y0 - lens.at[1]) as usize;
    out.par_chunks_mut(wide).skip(top).zip(got.px.par_chunks(n.max(1))).for_each(|(line, px)| {
        for (o, p) in line[left * 4..].as_chunks_mut::<4>().0.iter_mut().zip(px) {
            *o = crate::view::bytes(p);
        }
    });
}
