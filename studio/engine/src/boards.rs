//! Artboards: finding, making, moving and sizing them, and which one a layer belongs to.

use std::collections::HashMap;
use std::sync::{Arc, Weak};

use photocraft_doc::{Document, Layer, LayerContent, LayerId};
use photocraft_geom::Rect;
use shade_office_bridge::serde_json::{Value, json};
use shade_office_bridge::{num, yes};

use crate::tools::{Drag, Grip, extent, near_side};
use crate::vector::layer_with;
use crate::view::View;
use crate::{Done, Fail, Studio};

/// Between one artboard and the next.
pub const GAP: i32 = 100;

fn four(r: &Rect) -> [f64; 4] {
    [r.x0, r.y0, r.x1, r.y1].map(f64::from)
}

/// Where everything stands: the boards, the layers and the guides.
fn places(doc: &Document) -> HashMap<u64, [i64; 2]> {
    fn go(layers: &[Layer], out: &mut HashMap<u64, [i64; 2]>) {
        for l in layers {
            let r = extent(l);
            if !r.is_empty() {
                out.insert(l.id.0, [i64::from(r.x0), i64::from(r.y0)]);
            }
            if let LayerContent::Group(g) = &l.content {
                go(&g.children, out);
            }
        }
    }
    let mut out = HashMap::new();
    go(&doc.layers, &mut out);
    out
}

impl Studio {
    // ── a document that grows to the left or upwards moves all it holds: the window stays where it is

    /// Notice how far the last command moved the document as a whole.
    pub fn placed(&mut self) {
        let now = self.p.active().map(|d| d.doc.clone());
        let hint = self.aside.take();
        let (Some(now), Some(was)) = (&now, &self.stood) else {
            (self.corner, self.corners, self.stood) = ([0; 2], vec![], now);
            return;
        };
        if Arc::ptr_eq(now, was) {
            return;
        }
        if now.id != was.id {
            (self.corner, self.corners) = ([0; 2], vec![]);
        } else if let Some((_, c)) = self.corners.iter().find(|(d, _)| std::ptr::eq(d.as_ptr(), Arc::as_ptr(now))) {
            self.corner = *c;
        } else if let Some(by) = hint {
            self.corner = [self.corner[0] + by[0], self.corner[1] + by[1]];
        } else if now.size != was.size && !now.artboards().is_empty() {
            // most things did not move by themselves
            let (from, to) = (places(was), places(now));
            let mut votes: HashMap<[i64; 2], usize> = HashMap::new();
            for (id, a) in &from {
                if let Some(b) = to.get(id) {
                    *votes.entry([b[0] - a[0], b[1] - a[1]]).or_default() += 1;
                }
            }
            if let Some((by, _)) = votes.into_iter().max_by_key(|(by, n)| (*n, *by == [0, 0])) {
                self.corner = [self.corner[0] + by[0], self.corner[1] + by[1]];
            }
        }
        self.corners.retain(|(d, _)| Weak::strong_count(d) > 0);
        if !self.corners.iter().any(|(d, _)| std::ptr::eq(d.as_ptr(), Arc::as_ptr(now))) {
            self.corners.push((Arc::downgrade(now), self.corner));
        }
        self.stood = Some(now.clone());
    }

    /// A place the window sends counts from the corner the window knew (`c`).
    pub fn here(&self, a: &Value) -> Option<Value> {
        let c = a.get("c")?;
        let by = [0, 1].map(|i| self.corner[i] as f64 - c[i].as_f64().unwrap_or(0.0));
        if by == [0.0, 0.0] {
            return None;
        }
        let mut a = a.clone();
        for (i, k) in ["x", "y"].into_iter().enumerate() {
            a[k] = json!(num(&a, k) + by[i]);
        }
        let shift = |p: &mut Value| {
            for (i, by) in by.iter().enumerate() {
                if let Some(v) = p.get(i).and_then(Value::as_f64) {
                    p[i] = json!(v + by);
                }
            }
        };
        if let Some(l) = a.get_mut("at").and_then(Value::as_array_mut) {
            if l.first().is_some_and(Value::is_array) {
                l.iter_mut().for_each(shift);
            } else {
                let mut one = Value::Array(std::mem::take(l));
                shift(&mut one);
                a["at"] = one;
            }
        }
        Some(a)
    }

    pub fn view(&self, a: &Value) -> Option<View> {
        View::of(self.here(a).as_ref().unwrap_or(a))
    }

    // ── which one

    fn boards(&self) -> Vec<(LayerId, Rect)> {
        self.p.active().map_or(vec![], |d| d.doc.artboards().iter().map(|(id, _, b)| (*id, b.rect)).collect())
    }

    pub fn board_at(&self, x: f64, y: f64) -> Option<LayerId> {
        self.boards().into_iter().rev().find(|(_, r)| r.contains(x.floor() as i32, y.floor() as i32)).map(|b| b.0)
    }

    /// The board that is chosen, or that holds what is.
    fn board(&self) -> Option<(LayerId, Rect)> {
        let d = self.p.active()?;
        let id = d.active_layer?;
        let own = d.doc.artboard_of(id).or(Some(id));
        self.boards().into_iter().find(|b| Some(b.0) == own)
    }

    /// Something is about to be drawn at this place: it goes to the artboard that is there, on the
    /// uppermost layer that can take it, or on a new one.
    pub fn go_to_board(&mut self, x: f64, y: f64, fits: fn(&Layer) -> bool) -> Result<(), Fail> {
        let Some(to) = self.board_at(x, y) else { return Ok(()) };
        if self.board().is_some_and(|b| b.0 == to) {
            return Ok(());
        }
        self.finish()?;
        let d = self.p.active().ok_or("No document is open")?;
        let layer = d.doc.layer(to).and_then(|l| l.children()).and_then(|c| c.iter().rev().find(|l| l.visible && !l.locks.all && fits(l))).map_or(to, |l| l.id);
        self.choose(layer, false)
    }

    /// Several commands as one step.
    pub fn as_one(&mut self, label: &str, f: impl FnOnce(&mut Self) -> Done) -> Done {
        let past = |s: &Self| s.p.active().map_or(0, |d| d.history.past_len());
        let from = past(self);
        let r = f(self);
        let n = past(self).saturating_sub(from);
        if r.is_err() {
            for _ in 0..n {
                self.p.undo();
            }
            self.follow()?;
        } else if n > 1 {
            let d = self.p.active().ok_or("No document is open")?;
            let (doc, to) = (d.doc.clone(), d.active_layer);
            for _ in 0..n {
                self.p.undo();
            }
            self.p.edit(label, |d, active| {
                *d = (*doc).clone();
                *active = to;
                Ok(())
            })?;
            self.follow()?;
        }
        self.touch();
        r
    }

    // ── making and changing them

    /// The canvas becomes the first artboard, with all there is on it.
    fn first_board(&mut self) -> Result<(), Fail> {
        let doc = &self.p.active().ok_or("No document is open")?.doc;
        let (r, paper) = (doc.bounds(), if doc.background().is_some() { "white" } else { "transparent" });
        let made = self.run("layer.new.artboard", json!({ "rect": [0, 0, r.width(), r.height()], "background": paper, "takeBackground": true, "exactFit": true }))?;
        let id = LayerId(made["layer"].as_u64().ok_or("no artboard")?);
        self.p.edit("New Artboard", |doc, _| {
            let all = std::mem::take(&mut doc.layers);
            let (board, rest): (Vec<_>, Vec<_>) = all.into_iter().partition(|l| l.id == id);
            doc.layers = board.into();
            if let Some(LayerContent::Group(g)) = doc.layer_mut(id).map(|l| &mut l.content) {
                g.children.extend(rest);
            }
            Ok(())
        })?;
        self.follow()
    }

    /// `op`: `add` (at `box`, or beside the others), `copy`, `set` (`box`, with `stay`: what lies on it stays).
    pub fn boarding(&mut self, a: &Value) -> Done {
        self.finish()?;
        let r = a.get("box").and_then(Value::as_array).map(|b| [0, 1, 2, 3].map(|i| b.get(i).and_then(Value::as_f64).unwrap_or(1.0).round() as i64));
        let id = a.get("id").and_then(Value::as_u64);
        match a["op"].as_str().unwrap_or("") {
            "add" => self.as_one("New Artboard", |s| {
                let paper = a.get("paper").cloned().unwrap_or(json!("white"));
                if s.boards().is_empty() {
                    s.first_board()?;
                }
                let n = num(a, "count").max(1.0) as usize;
                let mut last = Value::Null;
                for _ in 0..n {
                    let mut p = json!({ "exactFit": true, "background": paper });
                    let (w, h) = s.board().or(s.boards().last().copied()).map_or((1, 1), |b| (b.1.width(), b.1.height()));
                    p["rect"] = match r {
                        Some(r) => json!(r),
                        None => json!([s.boards().iter().map(|b| b.1.x1).max().unwrap_or(0) + GAP, s.boards().iter().map(|b| b.1.y0).min().unwrap_or(0), w, h]),
                    };
                    last = s.run("layer.new.artboard", p)?;
                    s.note(LayerId(last["layer"].as_u64().unwrap_or(0)), &last["rect"]);
                }
                Ok(last)
            }),
            "only" => self.as_one("New Artboard", |s| s.first_board().map(|_| Value::Null)),
            "copy" => self.as_one("Duplicate Artboard", |s| {
                let from = LayerId(id.ok_or("no artboard")?);
                let (_, was) = s.boards().into_iter().find(|b| b.0 == from).ok_or("no artboard")?;
                s.choose(from, false)?;
                s.run("layer.duplicate", json!({ "layer": from.0 }))?;
                let (new, now) = s.board().filter(|b| b.0 != from).ok_or("The artboard can't be duplicated")?;
                let to = r.unwrap_or_else(|| [i64::from(s.boards().iter().filter(|b| b.0 != new).map(|b| b.1.x1).max().unwrap_or(was.x1) + GAP), i64::from(was.y0), i64::from(was.width()), i64::from(was.height())]);
                if [i64::from(now.x0), i64::from(now.y0)] == [to[0], to[1]] {
                    return Ok(Value::Null);
                }
                s.set_board(new, to, false)
            }),
            "set" => self.set_board(LayerId(id.ok_or("no artboard")?), r.ok_or("no place")?, yes(a, "stay")),
            // as large as what is on it
            "fit" => {
                let id = LayerId(id.ok_or("no artboard")?);
                let art = self.p.active().and_then(|d| match &d.doc.layer(id)?.content {
                    LayerContent::Group(g) => g.children.iter().filter(|c| c.visible).map(crate::tools::extent).filter(|r| !r.is_empty()).reduce(|a, b| a.union(&b)),
                    _ => None,
                });
                let r = art.ok_or("There is no artwork on this artboard")?;
                self.set_board(id, [r.x0.into(), r.y0.into(), r.width().into(), r.height().into()], true)
            }
            // in rows, in the order they stand in now
            "tidy" => self.as_one("Rearrange All Artboards", |s| {
                let (columns, gap) = (num(a, "columns").max(1.0) as usize, num(a, "spacing").max(0.0) as i64);
                let mut l = s.boards();
                l.sort_by_key(|b| (b.1.y0, b.1.x0));
                let left = l.iter().map(|b| i64::from(b.1.x0)).min().ok_or("There are no artboards")?;
                let mut y = l.iter().map(|b| i64::from(b.1.y0)).min().unwrap_or(0);
                let wide = l.iter().map(|b| i64::from(b.1.width())).max().unwrap_or(0);
                let mut to = vec![];
                for row in l.chunks(columns) {
                    for (i, b) in row.iter().enumerate() {
                        to.push((b.0, [left + i as i64 * (wide + gap), y, b.1.width().into(), b.1.height().into()]));
                    }
                    y += row.iter().map(|b| i64::from(b.1.height())).max().unwrap_or(0) + gap;
                }
                for (id, r) in to {
                    s.set_board(id, r, false)?;
                }
                Ok(Value::Null)
            }),
            _ => Err("no such thing".into()),
        }
    }

    fn set_board(&mut self, id: LayerId, [x, y, w, h]: [i64; 4], stay: bool) -> Done {
        let v = self.run("layer.artboard.set", json!({ "layer": id.0, "x": x, "y": y, "width": w.max(1), "height": h.max(1), "moveContents": !stay }))?;
        self.note(id, &v["rect"]);
        Ok(v)
    }

    /// It was asked for at `to` and is somewhere else: the document made room.
    fn note(&mut self, id: LayerId, to: &Value) {
        if let Some((_, r)) = self.boards().into_iter().find(|b| b.0 == id) {
            let by = [i64::from(r.x0) - to[0].as_i64().unwrap_or(0), i64::from(r.y0) - to[1].as_i64().unwrap_or(0)];
            let was = self.aside.unwrap_or([0; 2]);
            self.aside = Some([was[0] + by[0], was[1] + by[1]]);
        }
    }

    // ── by hand

    pub fn press_board(&mut self, x: f64, y: f64, a: &Value) -> Done {
        self.finish()?;
        let tol = num(a, "tol").max(1e-6);
        if let Some((id, r)) = self.board()
            && let Some((sx, sy)) = near_side(four(&r), x, y, tol)
        {
            self.drag = Some(Drag::Board { id, grip: Grip::Side(sx, sy), from: [x, y], was: four(&r), now: four(&r), copy: false });
        } else if let Some(id) = self.board_at(x, y) {
            if self.p.active().is_none_or(|d| d.active_layer != Some(id)) {
                self.choose(id, false)?;
            }
            let (_, r) = self.board().ok_or("no artboard")?;
            self.drag = Some(Drag::Board { id, grip: Grip::Body, from: [x, y], was: four(&r), now: four(&r), copy: yes(a, "alt") });
        } else {
            self.drag = Some(Drag::Marquee { from: [x, y], to: [x, y], mode: "replace" });
        }
        self.near = self.boards().iter().filter(|b| !matches!(&self.drag, Some(Drag::Board { id, copy: false, .. }) if *id == b.0)).map(|b| four(&b.1)).collect();
        self.touch();
        Ok(Value::Null)
    }

    /// Where the board would be with the pointer here; it stops where it lines up with the others.
    pub fn pull_board(&mut self, to: [f64; 2], a: &Value) {
        let near = std::mem::take(&mut self.near);
        self.snapped = [None, None];
        if let Some(Drag::Board { grip, from, was, now, .. }) = &mut self.drag {
            let mut by = [to[0] - from[0], to[1] - from[1]];
            if *grip == Grip::Body && yes(a, "shift") {
                let i = usize::from(by[0].abs() > by[1].abs());
                by[i] = 0.0;
            }
            let own = |i: usize| match *grip {
                Grip::Side(x, y) => match [x, y][i] {
                    -1 => vec![was[i]],
                    1 => vec![was[i + 2]],
                    _ => vec![],
                },
                _ => vec![was[i], (was[i] + was[i + 2]) / 2.0, was[i + 2]],
            };
            for i in 0..2 {
                let best = near.iter().flat_map(|n| [n[i], (n[i] + n[i + 2]) / 2.0, n[i + 2]]).flat_map(|t| own(i).into_iter().map(move |o| (t - o, t))).min_by(|a, b| (a.0 - by[i]).abs().total_cmp(&(b.0 - by[i]).abs()));
                if let Some((d, t)) = best.filter(|(d, _)| !yes(a, "ctrl") && (d - by[i]).abs() <= num(a, "tol") * 0.75) {
                    by[i] = d;
                    self.snapped[i] = Some(t);
                }
                by[i] = by[i].round();
            }
            *now = *was;
            for i in 0..2 {
                match *grip {
                    Grip::Side(x, y) => match [x, y][i] {
                        -1 => now[i] = (was[i] + by[i]).min(was[i + 2] - 1.0),
                        1 => now[i + 2] = (was[i + 2] + by[i]).max(was[i] + 1.0),
                        _ => {}
                    },
                    _ => (now[i], now[i + 2]) = (was[i] + by[i], was[i + 2] + by[i]),
                }
            }
        }
        self.near = near;
        self.snaps.clear();
        if let Some(Drag::Board { now, .. }) = &self.drag {
            let now = *now;
            self.point_out(now, self.snapped);
        }
    }

    /// What was drawn out with the Artboard tool.
    pub fn draw_board(&mut self, r: [f64; 4]) -> Done {
        let doc = &self.p.active().ok_or("No document is open")?.doc;
        let all = doc.bounds();
        let on = all.contains((r[0] + r[2] / 2.0) as i32, (r[1] + r[3] / 2.0) as i32);
        if doc.artboards().is_empty() && on {
            // the first one, drawn on the canvas, takes the canvas' place
            return self.as_one("New Artboard", |s| {
                s.first_board()?;
                let id = s.boards().first().ok_or("no artboard")?.0;
                s.set_board(id, r.map(|v| v as i64), true)
            });
        }
        self.boarding(&json!({ "op": "add", "box": r }))
    }

    pub fn board_frame(&self) -> Option<[f64; 4]> {
        match &self.drag {
            Some(Drag::Board { now, .. }) => Some(*now),
            Some(Drag::Marquee { .. }) => None,
            _ => self.board().map(|b| four(&b.1)),
        }
    }

    /// Its size, while it is being changed.
    pub fn board_marks(&self) -> Value {
        match &self.drag {
            Some(Drag::Board { now, grip: Grip::Side(..), .. }) => json!({ "notes": [{ "at": [now[2], now[3]], "text": format!("{} × {}", now[2] - now[0], now[3] - now[1]) }] }),
            _ => Value::Null,
        }
    }

    // ── what was dropped on another artboard belongs to that one

    /// The shapes in hand, after they were moved.
    pub fn rehome(&mut self, steps: usize) -> Result<(), Fail> {
        let d = self.p.active().ok_or("No document is open")?;
        let now = d.history.past_len();
        let ids = self.v.picked();
        let (Some(layer), false, true) = (self.v.layer(), ids.is_empty(), now > steps) else { return Ok(()) };
        let own = d.doc.artboard_of(layer);
        let Some(b) = self.v.s.shown_box(&ids) else { return Ok(()) };
        let c = b.corners();
        let mid = self.v.place() * c[0].midpoint(c[2]);
        let Some(to) = self.board_at(mid.x, mid.y).filter(|t| Some(*t) != own) else { return Ok(()) };
        let canvas = (d.doc.size.width, d.doc.size.height);
        let art = self.v.art().ok_or("no shapes")?.clone();
        // (as if both had been done with the one drag)
        let doc = d.doc.clone();
        let all = art.layers.iter().filter_map(|l| l.children()).map(|c| c.len()).sum::<usize>() == ids.len();
        let mut new = doc.layer(layer).ok_or("no layer")?.clone();
        let (left, moved) = if all { (None, None) } else { layer_with(&art, &ids).map_or((None, None), |(a, b)| (Some(a), Some(b))) };
        if !all {
            let (Some(left), Some(moved)) = (left, moved) else { return Ok(()) };
            let place = self.v.place();
            let made = self.v.layer_from(&moved, place, new.name.to_string(), canvas)?;
            let rest = self.v.layer_from(&left, place, new.name.to_string(), canvas)?;
            let mut one = new.clone();
            one.id = made.id;
            one.content = made.content;
            new.content = rest.content;
            self.p.undo();
            let id = one.id;
            self.p.edit("Move", |d, active| {
                *d = (*doc).clone();
                if let Some(l) = d.layer_mut(layer) {
                    *l = new;
                }
                if let Some(LayerContent::Group(g)) = d.layer_mut(to).map(|l| &mut l.content) {
                    g.children.push(one);
                }
                *active = Some(id);
                Ok(())
            })?;
            self.follow()?;
            self.choose(id, false)?;
        } else {
            self.p.undo();
            self.p.edit("Move", |d, active| {
                *d = (*doc).clone();
                d.remove(layer);
                if let Some(LayerContent::Group(g)) = d.layer_mut(to).map(|l| &mut l.content) {
                    g.children.push(new);
                }
                *active = Some(layer);
                Ok(())
            })?;
            self.follow()?;
        }
        self.v.pick(&ids);
        self.touch();
        Ok(())
    }

    /// Whole layers were dragged by this much in a document with artboards.
    pub fn drop_layers(&mut self, [dx, dy]: [i64; 2]) -> Result<(), Fail> {
        self.untry();
        let id = self.p.active().and_then(|d| d.active_layer).ok_or("no layer")?;
        let place = |s: &Self| s.p.active().and_then(|d| d.doc.layer(id)).map(extent).filter(|r| !r.is_empty());
        let was = place(self);
        self.run("layer.translate", json!({ "dx": dx, "dy": dy, "nest": true }))?;
        if let (Some(a), Some(b)) = (was, place(self)) {
            self.aside = Some([i64::from(b.x0 - a.x0) - dx, i64::from(b.y0 - a.y0) - dy]);
        }
        Ok(())
    }

    /// The board the pointer is over belongs to the tool: how the pointer looks there.
    pub fn hover_board(&mut self, x: f64, y: f64, tol: f64) {
        self.cursor = match self.board().and_then(|b| near_side(four(&b.1), x, y, tol)) {
            Some((0, _)) => "size-v",
            Some((_, 0)) => "size-h",
            Some((a, b)) if a == b => "size-f",
            Some(_) => "size-b",
            None if self.board_at(x, y).is_some() => "move",
            None => "cross",
        };
    }

    pub fn has_boards(&self) -> bool {
        self.p.active().is_some_and(|d| !d.doc.artboards().is_empty())
    }

    /// A chosen layer that lies in no artboard.
    pub fn loose(&self) -> bool {
        self.p.active().is_some_and(|d| d.selected_layers().iter().any(|id| d.doc.artboard_of(*id).is_none()))
    }
}
