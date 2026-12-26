//! What helps to put things in their place: where edges line up and the marks that show it, and
//! several layers handled together, one of which can be the key layer the others align to.

use photocraft_doc::LayerId;
use shade_office_bridge::serde_json::{Value, json};
use shade_office_bridge::{num, text, yes};
use vectorcraft_tools::Cursor;

use crate::tools::extent;
use crate::{Done, Fail, Studio};

/// What things snap to besides each other.
pub struct Aids {
    pub smart: bool,
    pub guides: bool,
    pub grid: Option<f64>,
}

impl Default for Aids {
    fn default() -> Self {
        Aids { smart: true, guides: true, grid: None }
    }
}

/// What a drag on shapes takes along, for what VectorCraft can't see: the guides and other layers.
#[derive(Clone, Copy, Default)]
pub enum Hold {
    #[default]
    Free,
    /// The place of the pointer itself.
    Point,
    /// A frame, and where it was taken.
    Body([f64; 4], [f64; 2]),
}

fn middle(f: &[f64; 4], i: usize) -> f64 {
    (f[i] + f[i + 2]) / 2.0
}

/// The gaps in a row of frames along `i`.
fn gap(a: &[f64; 4], b: &[f64; 4], i: usize) -> f64 {
    b[i] - a[i + 2]
}

impl Studio {
    pub fn set_aids(&mut self, a: &Value) {
        self.aids = Aids { smart: yes(a, "smart"), guides: yes(a, "guides"), grid: a.get("grid").and_then(Value::as_f64).filter(|g| *g >= 1.0) };
        let v = &mut self.v.view;
        (v.smart_guides, v.snap_to_pixel) = (yes(a, "smart"), yes(a, "pixel"));
        (v.corner_widgets, v.shape_widgets) = (yes(a, "corners"), yes(a, "corners"));
        self.touch();
    }

    /// How far `f` is from where it lines up, along both axes, and with what. `f` can be a point, and
    /// a side it does not have is NaN. `canvas`: with the edges and the middle of the canvas as well.
    fn lines_up(&self, f: [f64; 4], tol: f64, canvas: bool) -> [Option<(f64, f64)>; 2] {
        let Some(d) = self.p.active() else { return [None, None] };
        let size = [f64::from(d.doc.size.width), f64::from(d.doc.size.height)];
        [0, 1].map(|i| {
            let mut own: Vec<f64> = vec![f[i], middle(&f, i), f[i + 2]];
            own.retain(|v| v.is_finite());
            let mut at = vec![];
            if self.aids.guides {
                at.extend(if i == 0 { &d.doc.guides.vertical } else { &d.doc.guides.horizontal });
            }
            let mut mids = vec![];
            if self.aids.smart {
                if canvas {
                    at.extend([0.0, size[i] / 2.0, size[i]]);
                }
                at.extend(self.near.iter().flat_map(|n| [n[i], middle(n, i), n[i + 2]]));
                // where its middle would have to be for the same gaps
                let row = self.row(&f, i);
                let wide = f[i + 2] - f[i];
                for w in row.windows(2).filter(|_| wide > 0.0) {
                    let g = gap(&w[0], &w[1], i);
                    if g >= 0.0 {
                        // after the second, before the first, and in the middle between them
                        mids.extend([w[1][i + 2] + g + wide / 2.0, w[0][i] - g - wide / 2.0]);
                    }
                    if g >= wide {
                        mids.push(w[0][i + 2] + g / 2.0);
                    }
                }
            }
            let near = |l: &mut dyn Iterator<Item = (f64, f64)>| l.filter(|(off, _)| off.abs() <= tol * 0.75).min_by(|a, b| a.0.abs().total_cmp(&b.0.abs()));
            let best = near(&mut at.iter().flat_map(|to| own.iter().map(move |o| (to - o, *to))).chain(mids.iter().map(|to| (to - middle(&f, i), *to))));
            // (the grid takes what nothing else does)
            best.or_else(|| self.aids.grid.and_then(|g| near(&mut own.iter().map(|o| ((o / g).round() * g - o, (o / g).round() * g)))))
        })
    }

    /// Those beside `f` along `i`: they share some of its height, or its width.
    fn row(&self, f: &[f64; 4], i: usize) -> Vec<[f64; 4]> {
        let j = 1 - i;
        let mut row: Vec<_> = self.near.iter().filter(|n| n[j] < f[j + 2] && n[j + 2] > f[j]).copied().collect();
        row.sort_by(|a, b| a[i].total_cmp(&b[i]));
        row
    }

    /// The marks for a frame that stopped at `to`: a line through everything that lines up there, and
    /// the gaps that are the same, with how wide they are.
    pub fn point_out(&mut self, f: [f64; 4], to: [Option<f64>; 2]) {
        let Some(d) = self.p.active() else { return };
        let size = [f64::from(d.doc.size.width), f64::from(d.doc.size.height)];
        let mut marks = vec![];
        let place = |i: usize, along: f64, across: f64| if i == 0 { json!([along, across]) } else { json!([across, along]) };
        for i in 0..2 {
            let (Some(to), j) = (to[i], 1 - i) else { continue };
            let there = |v: f64| (v - to).abs() < 0.75;
            let on: Vec<_> = self.near.iter().filter(|n| there(n[i]) || there(middle(n, i)) || there(n[i + 2])).collect();
            let edge = [0.0, size[i] / 2.0, size[i]].into_iter().any(there);
            let guide = self.aids.guides && (if i == 0 { &d.doc.guides.vertical } else { &d.doc.guides.horizontal }).iter().any(|g| there(*g));
            if !on.is_empty() || edge || guide {
                let (mut lo, mut hi) = (f[j], f[j + 2]);
                for n in &on {
                    (lo, hi) = (lo.min(n[j]), hi.max(n[j + 2]));
                }
                if on.is_empty() {
                    (lo, hi) = (lo.min(0.0), hi.max(size[j]));
                }
                marks.push(json!({ "a": place(i, to, lo), "b": place(i, to, hi) }));
                continue;
            }
            let mut row = self.row(&f, i);
            let k = row.partition_point(|n| n[i] < f[i]);
            row.insert(k, f);
            let gaps: Vec<_> = row.windows(2).map(|w| gap(&w[0], &w[1], i)).collect();
            for own in [k.checked_sub(1), Some(k)].into_iter().flatten().filter(|g| *g < gaps.len() && gaps[*g] > 0.5) {
                let same: Vec<_> = (0..gaps.len()).filter(|g| (gaps[*g] - gaps[own]).abs() < 1.5).collect();
                if same.len() < 2 {
                    continue;
                }
                for g in same {
                    let (a, b) = (&row[g], &row[g + 1]);
                    let across = (a[j].max(b[j]) + a[j + 2].min(b[j + 2])) / 2.0;
                    marks.push(json!({ "a": place(i, a[i + 2], across), "b": place(i, b[i], across), "text": format!("{} px", gaps[g].round()) }));
                }
                break;
            }
        }
        self.snaps = marks;
    }

    /// A frame that is moved by `p` stops where it lines up.
    pub fn snap(&mut self, p: &mut Value, f: [f64; 4], tol: f64) {
        let by = ["dx", "dy"].map(|k| p[k].as_f64().unwrap_or(0.0));
        let mut now = [f[0] + by[0], f[1] + by[1], f[2] + by[0], f[3] + by[1]];
        let found = self.lines_up(now, tol, true);
        for (i, key) in ["dx", "dy"].into_iter().enumerate() {
            if let Some((off, _)) = found[i] {
                p[key] = json!((by[i] + off).round() as i64);
                (now[i], now[i + 2]) = (now[i] + off, now[i + 2] + off);
            }
        }
        self.point_out(now, found.map(|o| o.map(|o| o.1)));
    }

    /// The pointer while it pulls `sides` of a frame: those stop where they line up.
    pub fn snap_side(&mut self, from: [f64; 2], to: [f64; 2], sides: [i8; 2], f: [f64; 4], tol: f64) -> [f64; 2] {
        let mut now = [f64::NAN; 4];
        for i in 0..2 {
            if sides[i] != 0 {
                let v = if sides[i] < 0 { f[i] } else { f[i + 2] } + to[i] - from[i];
                (now[i], now[i + 2]) = (v, v);
            }
        }
        let found = self.lines_up(now, tol, true);
        let end = [0, 1].map(|i| to[i] + found[i].map_or(0.0, |o| o.0));
        let mut all = f;
        for i in 0..2 {
            match sides[i] {
                -1 => all[i] = f[i] + end[i] - from[i],
                1 => all[i + 2] = f[i + 2] + end[i] - from[i],
                _ => {}
            }
        }
        self.point_out(all, found.map(|o| o.map(|o| o.1)));
        end
    }

    /// What a press on shapes has taken, once VectorCraft has it.
    pub fn take_hold(&mut self, x: f64, y: f64, a: &Value) {
        let at = self.v.inside(x, y);
        let drawing = crate::tools::draws(&self.tool) && !crate::tools::writes(&self.tool);
        self.hold = match self.v.s.cursor(at, crate::tools::mods(a), self.v.view) {
            Cursor::ResizeH | Cursor::ResizeV | Cursor::ResizeNwSe | Cursor::ResizeNeSw => Hold::Point,
            Cursor::Move | Cursor::SelectionMove | Cursor::SelectionCopy if self.tool == "move" => self.v.frame().map_or(Hold::Free, |f| Hold::Body(f, [x, y])),
            _ if drawing && !matches!(self.tool.as_str(), "freehand" | "blob" | "stroke") => Hold::Point,
            _ => Hold::Free,
        };
        self.near = if matches!(self.hold, Hold::Free) { vec![] } else { self.neighbors() };
    }

    /// Where the pointer counts as being while shapes are pulled: at a guide, or in line with another layer.
    pub fn attract(&mut self, a: &Value) -> Option<Value> {
        self.snaps.clear();
        let (at, tol) = ([num(a, "x"), num(a, "y")], num(a, "tol"));
        let f = match self.hold {
            _ if yes(a, "ctrl") => return None,
            Hold::Free => return None,
            Hold::Point => [at[0], at[1], at[0], at[1]],
            Hold::Body(f, from) => [f[0] + at[0] - from[0], f[1] + at[1] - from[1], f[2] + at[0] - from[0], f[3] + at[1] - from[1]],
        };
        let mut found = self.lines_up(f, tol, false);
        if yes(a, "shift") {
            // (held to a direction, or in proportion: one place decides)
            if let Hold::Body(_, from) = self.hold {
                found[usize::from((at[0] - from[0]).abs() > (at[1] - from[1]).abs())] = None;
            } else {
                return None;
            }
        }
        let off = found.map(|o| o.map_or(0.0, |o| o.0));
        self.point_out([f[0] + off[0], f[1] + off[1], f[2] + off[0], f[3] + off[1]], found.map(|o| o.map(|o| o.1)));
        let mut b = a.clone();
        (b["x"], b["y"]) = (json!(at[0] + off[0]), json!(at[1] + off[1]));
        Some(b)
    }

    // ── several layers

    /// More than one layer is chosen: the Move tool handles them as they are, not what is on them.
    pub fn together(&self) -> bool {
        self.tool == "move" && self.p.active().is_some_and(|d| d.selected_layers().len() > 1)
    }

    fn chosen(&self) -> Vec<(LayerId, [f64; 4])> {
        let Some(d) = self.p.active() else { return vec![] };
        let of = |id: &LayerId| {
            let l = d.doc.layer(*id).filter(|l| l.artboard().is_none())?;
            let r = extent(l);
            (!r.is_empty()).then(|| (*id, [r.x0, r.y0, r.x1, r.y1].map(f64::from)))
        };
        d.selected_layers().iter().filter_map(of).collect()
    }

    /// The layer the others align to.
    pub fn key_layer(&self) -> Option<LayerId> {
        self.key.filter(|k| self.together() && self.p.active().is_some_and(|d| d.is_layer_selected(*k)))
    }

    /// The frames of the chosen layers, as marks.
    pub fn layer_marks(&self) -> Value {
        let key = self.key_layer();
        let lines: Vec<_> = self
            .chosen()
            .into_iter()
            .map(|(id, [l, t, r, b])| json!({ "d": format!("M{l},{t} L{r},{t} L{r},{b} L{l},{b} Z"), "kind": if key == Some(id) { "key" } else { "picked" } }))
            .collect();
        json!({ "lines": lines, "dots": [], "notes": [], "fills": [], "frame": null })
    }

    fn board_of(&self, id: LayerId) -> Option<[f64; 4]> {
        let doc = &self.p.active()?.doc;
        let r = doc.artboard_of(id).and_then(|b| doc.layer(b)?.artboard().map(|b| b.rect)).unwrap_or(doc.bounds());
        Some([r.x0, r.y0, r.x1, r.y1].map(f64::from))
    }

    fn shift_layers(&mut self, label: &str, by: Vec<(LayerId, [f64; 2])>) -> Done {
        self.as_one(label, |s| {
            for (id, [dx, dy]) in by {
                let by = [dx.round() as i64, dy.round() as i64];
                if by != [0, 0] {
                    s.run("layer.translate", json!({ "layer": id.0, "dx": by[0], "dy": by[1] }))?;
                }
            }
            Ok(Value::Null)
        })
    }

    /// Align the chosen layers: `way` (left, center, right, top, bottom) of `to` (selection, artboard).
    /// With a key layer they go to that one, and it stays.
    pub fn align_layers(&mut self, a: &Value) -> Done {
        self.finish()?;
        let i = usize::from(text(a, "axis") == Some("vertical"));
        let all = self.chosen();
        let key = self.key_layer().filter(|_| text(a, "to") != Some("artboard"));
        let union = all.iter().map(|l| l.1).reduce(|a, b| [a[0].min(b[0]), a[1].min(b[1]), a[2].max(b[2]), a[3].max(b[3])]).ok_or("Select layers to align")?;
        let own = match key {
            Some(k) => all.iter().find(|l| l.0 == k).ok_or("The key layer is empty")?.1,
            None => union,
        };
        let board = text(a, "to") == Some("artboard");
        let by = all
            .iter()
            .filter(|l| Some(l.0) != key)
            .filter_map(|(id, f)| {
                let to = if board { self.board_of(*id)? } else { own };
                let mut by = [0.0; 2];
                by[i] = match text(a, "way") {
                    Some("left" | "top") => to[i] - f[i],
                    Some("right" | "bottom") => to[i + 2] - f[i + 2],
                    _ => middle(&to, i) - middle(f, i),
                };
                Some((*id, by))
            })
            .collect();
        self.shift_layers("Align Layers", by)
    }

    /// The same space between the chosen layers: `gap`, counted from the key layer or the first, else
    /// what there is between the outermost.
    pub fn space_layers(&mut self, a: &Value) -> Done {
        self.finish()?;
        let i = usize::from(text(a, "axis") == Some("vertical"));
        let mut all = self.chosen();
        all.sort_by(|a, b| a.1[i].total_cmp(&b.1[i]));
        let (Some(first), Some(last)) = (all.first(), all.last()) else { return Err(Fail("Select layers to distribute".into())) };
        let wide: f64 = all.iter().map(|l| l.1[i + 2] - l.1[i]).sum();
        let exact = a.get("gap").and_then(Value::as_f64);
        if all.len() < if exact.is_some() { 2 } else { 3 } {
            return Err(Fail("Select at least three layers to distribute".into()));
        }
        let space = exact.unwrap_or((last.1[i + 2] - first.1[i] - wide) / (all.len() - 1) as f64);
        let mut at = first.1[i];
        let mut to: Vec<f64> = vec![];
        for (_, f) in &all {
            to.push(at);
            at += f[i + 2] - f[i] + space;
        }
        let stays = exact.and(self.key_layer()).and_then(|k| all.iter().position(|l| l.0 == k)).unwrap_or(0);
        let off = all[stays].1[i] - to[stays];
        let by = all.iter().zip(to).map(|((id, f), to)| (*id, if i == 0 { [to + off - f[0], 0.0] } else { [0.0, to + off - f[1]] })).collect();
        self.shift_layers("Distribute Layers", by)
    }
}
