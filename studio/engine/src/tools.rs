//! The tools in hand and what the pointer does with them. One set for pixels and vectors: which
//! engine a tool belongs to is decided here, not by the person drawing.

use std::sync::Arc;

use photocraft_doc::{Document, Layer, LayerContent, LayerId};
use photocraft_engine::brush_cmds::{LiveStroke, LiveStrokeExt};
use photocraft_engine::retouch_cmds::{LiveDab, LiveRetouch, LiveRetouchExt};
use photocraft_geom::Rect;
use photocraft_paint::StrokePoint;
use shade_office_bridge::serde_json::{Map, Value, json};
use shade_office_bridge::{num, text, yes};
use vectorcraft_tools::{Mods, PointerEvent, PointerKind};

use crate::aids::Hold;
use crate::vector::is_vector;
use crate::{Fail, Studio};

/// The tools VectorCraft has, by our names.
pub fn of_vectors(tool: &str) -> Option<&'static str> {
    Some(match tool {
        "node" => "directSelection",
        "pen" => "pen",
        "curve" => "curvature",
        "freehand" => "pencil",
        "rectangle" => "rectangle",
        "ellipse" => "ellipse",
        "polygon" => "polygon",
        "star" => "star",
        "line" => "lineSegment",
        "text" => "type",
        "build" => "shapeBuilder",
        "scissors" => "scissors",
        "knife" => "knife",
        "spiral" => "spiral",
        "arc" => "arc",
        "grid" => "rectangularGrid",
        "web" => "polarGrid",
        "blob" => "blobBrush",
        "stroke" => "paintbrush",
        "rub" => "eraser",
        "even" => "smooth",
        "width" => "width",
        "pathtext" => "typeOnPath",
        "areatext" => "areaType",
        "free" => "freeTransform",
        "slant" => "shear",
        "mirror" => "reflect",
        "puppet" => "puppetWarp",
        "addpoint" => "addAnchor",
        "droppoint" => "deleteAnchor",
        "turnpoint" => "anchorPoint",
        "bend" => "reshape",
        "pickpoints" => "lasso",
        "pickalike" => "magicWand",
        "inner" => "groupSelection",
        "turn" => "rotate",
        "resize" => "scale",
        "joinends" => "join",
        "rubpath" => "pathEraser",
        "push" => "warp",
        "twirl" => "twirl",
        "pinch" => "pucker",
        "swell" => "bloat",
        "scallop" => "scallop",
        "spike" => "crystallize",
        "wrinkle" => "wrinkle",
        "sketch" => "shaper",
        "paintarea" => "livePaintBucket",
        "pickarea" => "livePaintSelection",
        "fillarea" => "fillArea",
        "mesh" => "mesh",
        "sample" => "eyedropper",
        "measure" => "measure",
        "blend" => "blend",
        "along" => "objectsOnPath",
        "dimension" => "dimension",
        "connect" => "smartConnector",
        "spray" => "symbolSprayer",
        "sprayshift" => "symbolShifter",
        "spraysize" => "symbolSizer",
        "sprayspin" => "symbolSpinner",
        "spraygather" => "symbolScruncher",
        "spraytint" => "symbolStainer",
        "sprayfade" => "symbolScreener",
        "columns" => "columnGraph",
        "stacked" => "stackedColumnGraph",
        "bars" => "barGraph",
        "lines" => "lineGraph",
        "areas" => "areaGraph",
        "scattered" => "scatterGraph",
        "pie" => "pieGraph",
        "radar" => "radarGraph",
        "uptext" => "verticalType",
        "letter" => "touchType",
        "cutmirror" => "mirrorCut",
        "cutline" => "lineCut",
        "cutbox" => "rectCut",
        "flare" => "flare",
        "ground" => "perspectiveGrid",
        "onground" => "perspectiveSelection",
        _ => return None,
    })
}

/// The command a brush-like tool runs, and whether its hardness, opacity and flow count to 1 (the
/// others count to 100).
fn painter(tool: &str) -> Option<(&'static str, bool)> {
    Some(match tool {
        "brush" | "eraser" => ("paint.stroke", true),
        "pencil" => ("paint.pencil", true),
        "clone" => ("paint.cloneStamp", false),
        "heal" => ("paint.spotHealing", false),
        "remove" => ("paint.remove", false),
        "dodge" => ("paint.dodge", false),
        "burn" => ("paint.burn", false),
        "sponge" => ("paint.sponge", false),
        "blur" => ("paint.blur", false),
        "sharpen" => ("paint.sharpen", false),
        "smudge" => ("paint.smudge", false),
        "mend" => ("paint.healingBrush", false),
        "past" => ("paint.historyBrush", false),
        "tint" => ("paint.colorReplacement", false),
        "mixer" => ("paint.mixerBrush", false),
        "pattern" => ("paint.patternStamp", false),
        "backrub" => ("paint.backgroundEraser", false),
        "oldart" => ("paint.artHistoryBrush", false),
        _ => return None,
    })
}

/// What a new tool starts with.
fn first_options(tool: &str) -> Value {
    match tool {
        "brush" => json!({ "size": 40, "hardness": 70, "opacity": 100, "flow": 100, "smoothing": 10, "mode": "normal", "symmetry": "none", "spacing": 10, "roundness": 100, "angle": 0, "scatter": 0, "grain": false, "wetEdges": false, "pressureSize": true, "pressureOpacity": false, "tiltSize": false, "tiltAngle": false }),
        "pencil" => json!({ "size": 3, "opacity": 100 }),
        "eraser" => json!({ "size": 60, "hardness": 70, "opacity": 100, "flow": 100 }),
        "clone" | "mend" | "past" | "pattern" => json!({ "size": 60, "hardness": 30, "opacity": 100, "flow": 100 }),
        "tint" => json!({ "size": 60, "mode": "color", "tolerance": 30 }),
        "mixer" => json!({ "size": 60, "wet": 50, "load": 50, "mix": 50, "flow": 100 }),
        "liquify" => json!({ "tool": "forwardWarp", "size": 200, "pressure": 60, "density": 50 }),
        "backrub" => json!({ "size": 80, "hardness": 100, "tolerance": 50, "limits": "contiguous", "sampling": "continuous", "protectForegroundColor": false }),
        "oldart" => json!({ "size": 20, "opacity": 100, "style": "tightShort", "area": 50, "tolerance": 0 }),
        "magnet" => json!({ "feather": 0, "width": 10, "contrast": 10 }),
        "selbrush" => json!({ "size": 80, "hardness": 100, "opacity": 100 }),
        "magic" => json!({ "tolerance": 32, "contiguous": true, "opacity": 100 }),
        "patch" => json!({ "mode": "source" }),
        "carry" => json!({ "mode": "move", "structure": 4, "color": 0 }),
        "poly" => json!({ "feather": 0 }),
        "blob" | "rub" => json!({ "size": 20, "roundness": 100, "angle": 0 }),
        "push" | "twirl" | "pinch" | "swell" | "scallop" | "spike" | "wrinkle" => json!({ "size": 100, "intensity": 50, "detail": 2, "simplify": 50 }),
        "spray" | "sprayshift" | "spraysize" | "sprayspin" | "spraygather" | "spraytint" | "sprayfade" => json!({ "size": 80, "intensity": 5, "density": 5 }),
        "fillarea" => json!({ "gapDetection": false, "gapLength": 3 }),
        "paintarea" => json!({ "paintFills": true, "paintStrokes": false }),
        "along" => json!({ "rotate": 0 }),
        "cutmirror" => json!({ "axis": "free", "keep": "left" }),
        "even" => json!({ "smoothness": 50 }),
        "spiral" => json!({ "decay": 80, "segments": 10, "clockwise": true }),
        "grid" => json!({ "rows": 5, "columns": 5 }),
        "web" => json!({ "concentric": 5, "radial": 8 }),
        "heal" | "remove" => json!({ "size": 40, "hardness": 60 }),
        "dodge" | "burn" => json!({ "size": 120, "hardness": 0, "exposure": 30, "range": "midtones" }),
        "sponge" => json!({ "size": 120, "hardness": 0, "flow": 40, "mode": "desaturate" }),
        "blur" | "sharpen" | "smudge" => json!({ "size": 80, "hardness": 0, "strength": 50 }),
        "wand" => json!({ "tolerance": 32, "contiguous": true, "all": false }),
        "bucket" => json!({ "tolerance": 32, "contiguous": true, "opacity": 100 }),
        "quick" => json!({ "size": 30 }),
        "rect" | "oval" | "lasso" => json!({ "feather": 0 }),
        "redeye" => json!({ "pupilSize": 50, "darken": 50 }),
        "gradient" => json!({ "style": "linear", "opacity": 100, "reverse": false }),
        "polygon" => json!({ "sides": 6 }),
        "star" => json!({ "points": 5 }),
        "rectangle" => json!({ "radius": 0 }),
        _ => json!({}),
    }
}

/// A stroke shown while it is drawn.
pub enum Live {
    Stroke(Box<LiveStroke>),
    Retouch(Box<LiveRetouch>),
    Dab(Box<LiveDab>),
}

impl Live {
    fn push(&mut self, p: &[StrokePoint]) -> Result<Rect, Fail> {
        Ok(match self {
            Live::Stroke(l) => l.push(p)?,
            Live::Retouch(l) => l.push(p)?,
            Live::Dab(l) => l.push(p)?,
        })
    }
    fn bounds(&self) -> Rect {
        match self {
            Live::Stroke(l) => l.bounds().union(&l.initial_damage()),
            Live::Retouch(l) => l.bounds(),
            Live::Dab(l) => l.bounds(),
        }
    }
    pub fn doc(&self) -> &Arc<Document> {
        match self {
            Live::Stroke(l) => &l.doc,
            Live::Retouch(l) => &l.doc,
            Live::Dab(l) => &l.doc,
        }
    }
}

/// What the pressed button is doing.
pub enum Drag {
    /// VectorCraft's tool has it.
    Vector,
    Paint { live: Box<Live>, cmd: &'static str, params: Value, points: Vec<Value> },
    /// Drawn now, done on release.
    Trail { points: Vec<Value> },
    Marquee { from: [f64; 2], to: [f64; 2], mode: &'static str },
    Lasso { points: Vec<Value>, mode: &'static str },
    Gradient { from: [f64; 2], to: [f64; 2] },
    /// Corner after corner, a click each; `next` is where the pointer is.
    Poly { points: Vec<[f64; 2]>, next: [f64; 2], mode: &'static str },
    /// What is selected of the pixels goes along.
    Carry { from: [f64; 2], to: [f64; 2], frame: [f64; 4] },
    /// Pushing pixels about: shown as it goes.
    Warp { points: Vec<Value> },
    /// Moving, sizing (by the handle) or turning whole layers.
    Shift { from: [f64; 2], grip: Grip, frame: [f64; 4] },
    /// An artboard: as it was, as it will be; `copy`: a copy of it is moved.
    Board { id: LayerId, grip: Grip, from: [f64; 2], was: [f64; 4], now: [f64; 4], copy: bool },
}

/// The side or corner of a frame that a place is on.
pub fn near_side([x0, y0, x1, y1]: [f64; 4], x: f64, y: f64, tol: f64) -> Option<(i8, i8)> {
    let near = |a: f64, b: f64| (a - b).abs() <= tol;
    let sx = if near(x, x0) { -1 } else if near(x, x1) { 1 } else { 0 };
    let sy = if near(y, y0) { -1 } else if near(y, y1) { 1 } else { 0 };
    let on = x >= x0 - tol && x <= x1 + tol && y >= y0 - tol && y <= y1 + tol;
    (on && (sx, sy) != (0, 0)).then_some((sx, sy))
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Grip {
    Body,
    Side(i8, i8),
    Turn,
}

pub fn mods(a: &Value) -> Mods {
    Mods { shift: yes(a, "shift"), alt: yes(a, "alt"), cmd: yes(a, "ctrl"), ctrl: yes(a, "ctrl"), space: false }
}

fn point(v: &Value) -> Value {
    // a mouse has no pressure to speak of
    let p: Vec<f64> = v.as_array().into_iter().flatten().take(5).filter_map(Value::as_f64).collect();
    json!(p)
}

fn strokes(points: &[Value]) -> Result<Vec<StrokePoint>, Fail> {
    points
        .iter()
        .map(|p| {
            let at = |i: usize| p.get(i).and_then(Value::as_f64);
            let (x, y) = (at(0).ok_or("a point without a place")?, at(1).ok_or("a point without a place")?);
            Ok(match at(2) {
                Some(f) => {
                    let mut p = StrokePoint::new(x, y, f as f32);
                    // (a pen that leans)
                    if let (Some(tx), Some(ty)) = (at(3), at(4)) {
                        (p.tilt_x, p.tilt_y) = (tx as f32, ty as f32);
                    }
                    p
                }
                None => StrokePoint::without_pressure(x, y),
            })
        })
        .collect()
}

fn picking(a: &Value) -> &'static str {
    match (yes(a, "shift"), yes(a, "alt")) {
        (true, true) => "intersect",
        (true, false) => "add",
        (false, true) => "subtract",
        // (no key held: what the options bar says)
        _ => ["add", "subtract", "intersect"].into_iter().find(|m| text(a, "pick") == Some(*m)).unwrap_or("replace"),
    }
}

/// Where a layer has pixels; a group, where its layers have.
/// Four corners as they were clicked, from the top left on clockwise.
fn corners(mut p: Vec<[f64; 2]>) -> Vec<[f64; 2]> {
    let mid = [0, 1].map(|i| p.iter().map(|q| q[i]).sum::<f64>() / p.len() as f64);
    p.sort_by(|a, b| (a[1] - mid[1]).atan2(a[0] - mid[0]).total_cmp(&(b[1] - mid[1]).atan2(b[0] - mid[0])));
    // (they go round clockwise from the left; the first is the one nearest the top left)
    let first = (0..p.len()).min_by(|a, b| (p[*a][0] + p[*a][1]).total_cmp(&(p[*b][0] + p[*b][1]))).unwrap_or(0);
    p.rotate_left(first);
    p
}

pub fn extent(l: &Layer) -> Rect {
    match &l.content {
        LayerContent::Group(g) if g.artboard.is_some() => g.artboard.as_ref().map_or(Rect::EMPTY, |b| b.rect),
        LayerContent::Group(g) => g.children.iter().filter(|c| c.visible).map(extent).filter(|r| !r.is_empty()).reduce(|a, b| a.union(&b)).unwrap_or(Rect::EMPTY),
        _ => l.surface().map_or(Rect::EMPTY, |s| s.content_bounds()),
    }
}

fn there(l: &Layer, x: i32, y: i32) -> Option<LayerId> {
    if !l.visible || l.locks.all || l.locks.position {
        return None;
    }
    if let LayerContent::Group(g) = &l.content {
        return g.children.iter().rev().find_map(|c| there(c, x, y));
    }
    l.surface().filter(|s| s.rgba(x, y)[3] > 0.05).map(|_| l.id)
}

/// Tools that make something new.
pub fn draws(tool: &str) -> bool {
    writes(tool) || matches!(tool, "pen" | "curve" | "freehand" | "sketch" | "stroke" | "blob" | "rectangle" | "ellipse" | "polygon" | "star" | "flare" | "line" | "arc" | "spiral" | "grid" | "web" | "spray" | "columns" | "stacked" | "bars" | "lines" | "areas" | "scattered" | "pie" | "radar")
}

fn works_on_shapes(tool: &str) -> bool {
    !draws(tool) && !matches!(tool, "measure" | "dimension" | "connect" | "ground" | "onground" | "fillarea" | "gradient")
}

pub fn writes(tool: &str) -> bool {
    matches!(tool, "text" | "areatext" | "pathtext" | "uptext")
}

impl Studio {
    pub fn options(&mut self) -> &mut Map<String, Value> {
        // (all that writes shares its letters)
        let tool = if writes(&self.tool) { "text".to_string() } else { self.tool.clone() };
        let high = self.p.active().map_or(0, |d| d.doc.size.height);
        let o = self.opts.entry(tool.clone()).or_insert_with(|| first_options(&tool));
        if !o.is_object() {
            *o = json!({});
        }
        // letters one can read on this canvas
        if tool == "text" && o.get("size").is_none() {
            o["size"] = json!((high / 14).clamp(8, 1200));
        }
        o.as_object_mut().expect("just made one")
    }

    pub fn pick_tool(&mut self, name: &str) -> Result<Value, Fail> {
        self.drop_press();
        self.before = None;
        // an unfinished path or text is finished
        if of_vectors(&self.tool).is_some() && self.v.s.active().is_some() {
            let _ = self.v.s.tool_key(vectorcraft_tools::ToolKey::Escape, Mods::default(), self.v.view);
            self.settle()?;
        }
        self.tool = name.to_string();
        self.options();
        self.arm()?;
        self.touch();
        Ok(Value::Null)
    }

    /// VectorCraft's name for the tool in hand, if it is one of its: a gradient is, on chosen shapes.
    pub fn theirs(&self) -> Option<&'static str> {
        if self.tool == "gradient" && self.vector_active() && self.picked_art() { Some("gradient") } else { of_vectors(&self.tool) }
    }

    /// Hand VectorCraft the tool, with its options.
    pub fn arm(&mut self) -> Result<(), Fail> {
        if self.v.s.active().is_none() {
            return Ok(());
        }
        let theirs = self.theirs().unwrap_or("selection");
        if self.v.s.tool_id() != theirs {
            self.v.s.select_tool(theirs, self.v.view)?;
        }
        let o = self.options().clone();
        if !matches!(self.tool.as_str(), "rectangle" | "gradient") && !writes(&self.tool) && self.theirs().is_some() {
            for (k, v) in &o {
                let keys: &[&str] = match (theirs, k.as_str()) {
                    ("warp" | "twirl" | "pucker" | "bloat" | "scallop" | "crystallize" | "wrinkle", "size") => &["width", "height"],
                    ("warp" | "twirl" | "pucker" | "bloat" | "scallop" | "crystallize" | "wrinkle", "intensity") => {
                        self.v.s.set_tool_option(k, &json!(v.as_f64().unwrap_or(50.0) / 100.0));
                        continue;
                    }
                    (t, "size") if t.starts_with("symbol") => &["diameter"],
                    _ => &[k.as_str()],
                };
                for k in keys {
                    self.v.s.set_tool_option(k, v);
                }
            }
        }
        Ok(())
    }

    pub fn hit(&self, x: f64, y: f64) -> Option<LayerId> {
        let d = self.p.active()?;
        let on = self.board_at(x, y);
        // (what reaches over from another artboard lies on top)
        let other = |l: &&Layer| on.is_some() && l.artboard().is_some() && Some(l.id) != on;
        let all = || d.doc.layers.iter().rev();
        all().filter(other).chain(all().filter(|l| !other(l))).find_map(|l| there(l, x.floor() as i32, y.floor() as i32))
    }

    /// A text without a letter in it is selected.
    pub fn begun(&self) -> bool {
        self.v.s.active().is_some_and(|d| {
            matches!(&d.selection.objects[..], [id] if d.doc.node(*id).is_some_and(|n| matches!(&n.kind, vectorcraft_doc::NodeKind::Text(t) if t.runs.iter().all(|r| r.text.is_empty()))))
        })
    }

    /// A shape that was clicked to be written in, and then wasn't, is that shape again.
    pub fn unwrite(&mut self) {
        let Some(was) = self.unwritten.take() else { return };
        if !self.begun() {
            return;
        }
        for n in 1..=6 {
            if self.v.s.execute("edit.undo", &json!({})).is_err() {
                break;
            }
            if self.v.s.active().is_some_and(|d| std::sync::Arc::ptr_eq(&d.doc, &was)) {
                return;
            }
            if n == 6 {
                (0..n).for_each(|_| drop(self.v.s.execute("edit.redo", &json!({}))));
            }
        }
    }

    /// Text that was just begun gets the size, the font and the fill that are set.
    fn dress(&mut self, inks: &Value, o: Map<String, Value>) -> Result<(), Fail> {
        if self.begun() {
            self.v.s.execute("text.setStyle", &Value::Object(o))?;
            if let Some(c) = crate::ink(inks.get("fill")).as_str().filter(|c| c.starts_with('#')) {
                self.v.s.execute("paint.setFill", &json!({ "color": c }))?;
            }
        }
        Ok(())
    }

    fn vector_event(&mut self, kind: PointerKind, a: &Value) -> Result<(), Fail> {
        let pos = self.v.inside(num(a, "x"), num(a, "y"));
        let pressure = a.get("p").and_then(Value::as_f64).unwrap_or(1.0) as f32;
        let ev = PointerEvent { kind, pos, mods: mods(a), backquote: false, pressure, pen: None };
        for r in self.v.pointer(&ev)? {
            if let vectorcraft_engine::UiRequest::Status(s) = r {
                self.says = Some(s);
            }
        }
        Ok(())
    }

    /// The frame of the layers in hand, when the Move tool works on pixels.
    pub fn frame(&self) -> Option<[f64; 4]> {
        let d = self.p.active().filter(|_| self.tool == "move")?;
        let r = d
            .selected_layers()
            .iter()
            .filter_map(|id| d.doc.layer(*id))
            .filter(|l| !l.locks.all && !l.locks.position && l.artboard().is_none())
            .map(extent)
            .filter(|r| !r.is_empty())
            .reduce(|a, b| a.union(&b))?;
        // what is selected of a layer moves by itself
        let r = match &d.doc.selection {
            Some(s) => r.intersect(&s.content_bounds()),
            None => r,
        };
        (!r.is_empty()).then(|| [r.x0, r.y0, r.x1, r.y1].map(f64::from))
    }

    /// Of several layers only the active one stays chosen.
    fn let_go(&mut self) -> Result<(), Fail> {
        match self.p.active().and_then(|d| d.active_layer) {
            Some(id) => self.choose(id, false),
            None => Ok(()),
        }
    }

    fn vector_active(&self) -> bool {
        self.v.layer().is_some()
    }

    fn grip(&self, x: f64, y: f64, tol: f64) -> Option<(Grip, [f64; 4])> {
        let f @ [x0, y0, x1, y1] = self.frame()?;
        let near = |a: f64, b: f64, by: f64| (a - b).abs() <= by;
        let (mx, my) = ((x0 + x1) / 2.0, (y0 + y1) / 2.0);
        for (sx, hx) in [(-1, x0), (0, mx), (1, x1)] {
            for (sy, hy) in [(-1, y0), (0, my), (1, y1)] {
                if (sx, sy) != (0, 0) && near(x, hx, tol) && near(y, hy, tol) {
                    return Some((Grip::Side(sx, sy), f));
                }
            }
        }
        if x >= x0 && x <= x1 && y >= y0 && y <= y1 {
            return Some((Grip::Body, f));
        }
        let corner = [x0, x1].iter().any(|h| near(x, *h, tol * 3.0)) && [y0, y1].iter().any(|h| near(y, *h, tol * 3.0));
        corner.then_some((Grip::Turn, f))
    }

    pub fn press(&mut self, a: &Value) -> Result<Value, Fail> {
        if let Some(Drag::Poly { points, next, .. }) = &mut self.drag {
            let at = [num(a, "x"), num(a, "y")];
            let near = (at[0] - points[0][0]).hypot(at[1] - points[0][1]) <= num(a, "tol");
            if near && points.len() > 2 {
                return self.close_poly();
            }
            points.push(at);
            *next = at;
            // (a perspective crop has four corners)
            if self.tool == "leancrop" && points.len() == 4 {
                return self.close_poly();
            }
            self.touch();
            return Ok(Value::Null);
        }
        self.drop_press();
        self.says = None;
        let (x, y) = (num(a, "x"), num(a, "y"));
        let d = self.p.active().ok_or("No document is open")?;
        let tool = self.tool.clone();
        self.trial = None;
        if self.theirs().is_some() {
            // the node tool works on what it is pointed at
            if tool == "node" && !self.v.grabs(x, y) {
                let to = self.hit(x, y).filter(|id| Some(*id) != d.active_layer && d.doc.layer(*id).is_some_and(is_vector));
                if let Some(id) = to {
                    self.choose(id, false)?;
                }
            }
            // whatever layer is chosen, what works on shapes finds them: under it, else the only layer there is
            if works_on_shapes(&tool) && !self.vector_active() {
                let under = self.hit(x, y);
                let layers = &self.p.active().ok_or("No document is open")?.doc;
                let found = under.filter(|id| layers.layer(*id).is_some_and(is_vector)).or_else(|| crate::vector::only(&layers.layers));
                let Some(id) = found else {
                    self.says = Some("This tool works on vector objects. Click one, or select its layer".into());
                    return Ok(Value::Null);
                };
                self.choose(id, false)?;
            }
            if draws(&tool) && !(matches!(tool.as_str(), "pen" | "curve") && self.picked_art()) {
                self.go_to_board(x, y, is_vector)?;
            }
            self.arm()?;
            if writes(&tool) && !self.begun() {
                self.unwritten = self.v.s.active().map(|d| d.doc.clone());
            }
            self.began = [x, y];
            self.drag = Some(Drag::Vector);
            self.take_hold(x, y, a);
            let to = self.attract(a);
            self.snaps.clear();
            let r = self.vector_event(PointerKind::Down, to.as_ref().unwrap_or(a));
            self.touch();
            return r.map(|_| Value::Null);
        }
        if matches!(tool.as_str(), "brush" | "pencil" | "mixer" | "pattern" | "gradient" | "bucket") && !self.p.tools.mask_targeted && !self.masking() {
            self.go_to_board(x, y, |l| matches!(l.content, LayerContent::Raster(_)))?;
        }
        if tool == "board" {
            return self.press_board(x, y, a);
        }
        if painter(&tool).is_some() {
            return self.press_brush(&tool, a);
        }
        self.drag = match tool.as_str() {
            "move" => return self.press_move(x, y, a),
            "rect" | "oval" => Some(Drag::Marquee { from: [x, y], to: [x, y], mode: picking(a) }),
            "lasso" | "magnet" => Some(Drag::Lasso { points: vec![json!([x, y])], mode: picking(a) }),
            "object" => Some(Drag::Marquee { from: [x, y], to: [x, y], mode: picking(a) }),
            "row" | "column" => {
                let size = self.p.active().map_or((1, 1), |d| (d.doc.size.width, d.doc.size.height));
                let r = if tool == "row" { [0.0, y.floor(), f64::from(size.0), 1.0] } else { [x.floor(), 0.0, 1.0, f64::from(size.1)] };
                self.run("select.rect", json!({ "x": r[0], "y": r[1], "width": r[2], "height": r[3], "mode": picking(a) }))?;
                None
            }
            "sampler" | "count" => {
                self.pin(x, y, num(a, "tol"), yes(a, "alt"))?;
                None
            }
            "poly" | "leancrop" => Some(Drag::Poly { points: vec![[x, y]], next: [x, y], mode: picking(a) }),
            // first around what it is about, then along with it
            "patch" | "carry" => match self.p.active().and_then(|d| d.doc.selection.as_ref()) {
                Some(s) if s.rgba(x.floor() as i32, y.floor() as i32)[0] > 0.05 => {
                    let r = s.content_bounds();
                    self.paintable(false)?;
                    Some(Drag::Carry { from: [x, y], to: [x, y], frame: [r.x0, r.y0, r.x1, r.y1].map(f64::from) })
                }
                _ => Some(Drag::Lasso { points: vec![json!([x, y])], mode: picking(a) }),
            },
            "liquify" => {
                self.paintable(false)?;
                Some(Drag::Warp { points: vec![json!([x, y])] })
            }
            "magic" => {
                self.paintable(false)?;
                let o = self.options().clone();
                self.run("paint.magicEraser", json!({ "x": x.floor(), "y": y.floor(), "tolerance": o["tolerance"], "contiguous": o["contiguous"], "opacity": o["opacity"] }))?;
                None
            }
            "redeye" => {
                self.paintable(false)?;
                let o = self.options().clone();
                self.run("paint.redEye", json!({ "x": x, "y": y, "pupilSize": o["pupilSize"], "darken": o["darken"] }))?;
                None
            }
            "slice" => Some(Drag::Marquee { from: [x, y], to: [x, y], mode: "replace" }),
            "quick" | "selbrush" => Some(Drag::Trail { points: vec![json!([x, y])] }),
            "gradient" => Some(Drag::Gradient { from: [x, y], to: [x, y] }),
            "wand" => {
                let o = self.options().clone();
                let p = json!({ "x": x.floor(), "y": y.floor(), "tolerance": o["tolerance"], "contiguous": o["contiguous"], "sampleAllLayers": o["all"], "mode": picking(a) });
                self.run("select.magicWand", p)?;
                None
            }
            "bucket" => {
                self.pour(x, y, a)?;
                None
            }
            _ => None,
        };
        self.touch();
        Ok(Value::Null)
    }

    /// The bucket colours the shape under it on a vector layer, and an area of pixels elsewhere.
    fn pour(&mut self, x: f64, y: f64, a: &Value) -> Result<(), Fail> {
        let front = crate::hex(self.p.tools.foreground);
        let over = self.hit(x, y).filter(|id| self.p.active().and_then(|d| d.doc.layer(*id)).is_some_and(is_vector));
        if let Some(id) = over {
            self.choose(id, false)?;
            self.v.s.select_tool("selection", self.v.view)?;
            self.vector_event(PointerKind::Down, a)?;
            self.vector_event(PointerKind::Up, a)?;
            if self.v.s.active().is_some_and(|d| !d.selection.is_empty()) {
                self.vec("paint.setFill", json!({ "color": front }))?;
            }
            return Ok(());
        }
        self.paintable(true)?;
        let o = self.options().clone();
        let mut p = json!({ "x": x.floor(), "y": y.floor(), "tolerance": o["tolerance"], "contiguous": o["contiguous"], "opacity": o["opacity"], "color": front });
        self.aim(&mut p);
        self.run("paint.bucket", p).map(|_| ())
    }

    fn press_move(&mut self, x: f64, y: f64, a: &Value) -> Result<Value, Fail> {
        let tol = num(a, "tol").max(1e-6);
        self.arm()?;
        let own = self.vector_active() && !self.together();
        let mut on = None;
        if !(own && self.v.grabs(x, y)) {
            let grip = if own { None } else { self.grip(x, y, tol) };
            let keep = matches!(grip, Some((Grip::Side(..) | Grip::Turn, _))) || (grip.is_some() && self.p.active().is_some_and(|d| d.doc.selection.is_some()));
            if !keep {
                if let Some(id) = self.words_at(x, y).or_else(|| self.hit(x, y)) {
                    let known = self.p.active().is_some_and(|d| d.is_layer_selected(id));
                    // (more shapes of the same layer are VectorCraft's to choose)
                    if (yes(a, "shift") && !(own && known)) || !known {
                        self.choose(id, yes(a, "shift"))?;
                    } else {
                        on = Some(id);
                    }
                } else if grip.is_none() && self.together() {
                    self.let_go()?;
                }
            }
        }
        if self.vector_active() && !self.together() {
            self.arm()?;
            self.drag = Some(Drag::Vector);
            self.vector_event(PointerKind::Down, a)?;
            self.take_hold(x, y, a);
        } else if let Some((grip, frame)) = self.grip(x, y, tol) {
            self.near = if grip == Grip::Turn { vec![] } else { self.neighbors() };
            // (a layer that was only just added is not the key one by that)
            self.tap = (self.together() && grip == Grip::Body && !yes(a, "shift") && (on.is_some() || self.hit(x, y).is_none())).then_some(on);
            self.drag = Some(Drag::Shift { from: [x, y], grip, frame });
        }
        self.touch();
        Ok(Value::Null)
    }

    /// Paint needs a layer of pixels: where the active one is something else, a new one goes above it.
    fn paintable(&mut self, adds: bool) -> Result<(), Fail> {
        let d = self.p.active().ok_or("No document is open")?;
        let l = d.active_layer.and_then(|id| d.doc.layer(id));
        if d.doc.quick_mask.is_some() {
            return Ok(());
        }
        if self.p.tools.mask_targeted && l.is_some_and(|l| l.mask.is_some()) {
            return Ok(());
        }
        if l.is_some_and(|l| matches!(l.content, LayerContent::Raster(_))) {
            return Ok(());
        }
        if !adds {
            return Err("This tool requires a pixel layer. Select one, or rasterize this layer.".into());
        }
        self.run("layer.new.layer", json!({}))?;
        Ok(())
    }

    fn aim(&self, p: &mut Value) {
        if self.masking() {
            p["target"] = json!("quickMask");
        } else if self.p.tools.mask_targeted {
            p["target"] = json!("mask");
        }
    }

    /// The tip's own settings, as the engine nests them. (Its preset says the rest.)
    pub fn bristles(&self, p: &mut Value) {
        let part = |k: &str, by: f64| p.get(k).and_then(Value::as_f64).map(|v| v / by);
        let mut b = json!({ "wetEdges": p["wetEdges"], "noise": p["grain"], "pressureSize": p["pressureSize"], "pressureOpacity": p["pressureOpacity"] });
        if let Some(v) = part("angle", 1.0) {
            b["angle"] = json!(v);
        }
        if let Some(v) = part("roundness", 100.0) {
            b["roundness"] = json!(v.max(0.01));
        }
        // (over what the preset says of size and angle)
        let tilt = |k: &str| yes(p, k).then(|| json!({ "control": "penTilt" }));
        let (large, round) = (tilt("tiltSize"), tilt("tiltAngle"));
        if large.is_some() || round.is_some() {
            let mut d = json!({ "enabled": true });
            for (k, v) in [("size", large), ("angle", round)] {
                if let Some(v) = v {
                    d[k] = v;
                }
            }
            b["shapeDynamics"] = d;
        }
        if let Some(v) = part("scatter", 100.0).filter(|v| *v > 0.0) {
            b["scattering"] = json!({ "enabled": true, "bothAxes": true, "scatter": { "jitter": v } });
        }
        if let Some(v) = part("spacing", 100.0) {
            p["spacing"] = json!(v.max(0.01));
        }
        for k in ["wetEdges", "grain", "pressureSize", "pressureOpacity", "tiltSize", "tiltAngle", "angle", "roundness", "scatter", "symmetry"] {
            p.as_object_mut().map(|o| o.remove(k));
        }
        p["brush"] = b;
    }

    /// The corners clicked so far become the selection.
    pub fn close_poly(&mut self) -> Result<Value, Fail> {
        if let Some(Drag::Poly { points, mode, .. }) = self.drag.take()
            && points.len() > 2
        {
            if self.tool == "leancrop" {
                self.touch();
                if points.len() != 4 {
                    return Err("Click the four corners of the plane to straighten".into());
                }
                return self.run("image.perspectiveCrop", json!({ "corners": corners(points) }));
            }
            let soft = self.options().get("feather").cloned();
            self.run("select.lasso", json!({ "points": points, "mode": mode, "feather": soft }))?;
        }
        self.touch();
        Ok(Value::Null)
    }

    pub fn clicking(&self) -> bool {
        matches!(self.drag, Some(Drag::Poly { .. }))
    }

    /// The selection is painted: Quick Mask.
    pub fn masking(&self) -> bool {
        self.p.active().is_some_and(|d| d.doc.quick_mask.is_some())
    }

    /// A click sets a color sampler or counts something; with Alt the one there goes.
    fn pin(&mut self, x: f64, y: f64, tol: f64, off: bool) -> Result<(), Fail> {
        let near = |p: &[f64; 2]| (p[0] - x).hypot(p[1] - y) <= tol * 2.0;
        let d = self.p.active().ok_or("No document is open")?;
        if self.tool == "count" {
            if off {
                self.run("count.remove", json!({ "x": x, "y": y, "radius": (tol * 2.0).max(1.0) }))?;
            } else {
                self.run("count.add", json!({ "x": x, "y": y }))?;
            }
        } else if off {
            let i = d.color_samplers.iter().position(near).ok_or("Alt-click a color sampler to delete it")?;
            self.run("view.colorSamplers.delete", json!({ "index": i }))?;
        } else {
            self.run("view.colorSamplers.add", json!({ "x": x.floor(), "y": y.floor() }))?;
        }
        self.touch();
        Ok(())
    }

    /// What is pushed about so far, in place of what was a moment ago.
    fn warp(&mut self) -> Result<(), Fail> {
        let Some(Drag::Warp { points }) = &self.drag else { return Ok(()) };
        let points = points.clone();
        let mut stroke = Value::Object(self.options().clone());
        stroke["points"] = json!(points);
        self.again("filter.liquify", json!({ "strokes": [stroke] })).map(|_| ())
    }

    fn press_brush(&mut self, tool: &str, a: &Value) -> Result<Value, Fail> {
        let (x, y) = (num(a, "x"), num(a, "y"));
        if matches!(tool, "clone" | "mend") && yes(a, "alt") {
            self.source = Some([x, y]);
            self.offset = None;
            self.touch();
            return Ok(Value::Null);
        }
        self.paintable(matches!(tool, "brush" | "pencil" | "mixer" | "pattern"))?;
        let first = point(&a.get("at").cloned().unwrap_or_else(|| json!([x, y])));
        let (cmd, to_one) = painter(tool).ok_or("no such brush")?;
        let mut p = Value::Object(self.options().clone());
        if to_one {
            for k in ["hardness", "opacity", "flow", "smoothing"] {
                if let Some(v) = p.get(k).and_then(Value::as_f64) {
                    p[k] = json!(v / 100.0);
                }
            }
            p["color"] = json!(crate::hex(self.p.tools.foreground));
        }
        if tool == "eraser" {
            p["erase"] = json!(true);
        }
        if tool == "brush" {
            self.bristles(&mut p);
        }
        if matches!(tool, "tint" | "mixer") {
            p["color"] = json!(crate::hex(self.p.tools.foreground));
        }
        if tool == "mend" {
            let from = self.source.ok_or("Alt-click to define a source point for the texture")?;
            let by = *self.offset.get_or_insert([from[0] - x, from[1] - y]);
            p["source"] = json!([x + by[0], y + by[1]]);
        }
        if tool == "clone" {
            let from = self.source.ok_or("Alt-click to define a clone source")?;
            let by = *self.offset.get_or_insert([from[0] - x, from[1] - y]);
            p["offset"] = json!(by);
        }
        self.aim(&mut p);
        let mut begin = p.clone();
        begin["points"] = json!([first]);
        self.drag = Some(match tool {
            "heal" | "remove" | "tint" | "mixer" | "backrub" | "oldart" => Drag::Trail { points: vec![first] },
            _ => {
                let live = match cmd {
                    "paint.stroke" | "paint.pencil" => Live::Stroke(Box::new(LiveStroke::begin_with(&self.p, cmd, &begin)?)),
                    "paint.cloneStamp" | "paint.healingBrush" | "paint.historyBrush" | "paint.patternStamp" => Live::Retouch(Box::new(LiveRetouch::begin(&self.p, cmd, &begin)?)),
                    _ => Live::Dab(Box::new(LiveDab::begin(&self.p, cmd, &begin)?)),
                };
                self.hurt(live.bounds());
                Drag::Paint { live: Box::new(live), cmd, params: p, points: vec![first] }
            }
        });
        self.touch();
        Ok(Value::Null)
    }

    /// The pointer moved on: `at` holds every place it went through, for tools that draw a line.
    pub fn go_on(&mut self, a: &Value) -> Result<Value, Fail> {
        let to = [num(a, "x"), num(a, "y")];
        let seen: Vec<Value> = a.get("at").and_then(Value::as_array).map_or_else(|| vec![json!(to)], |l| l.iter().map(point).collect());
        let mut trial = None;
        match &mut self.drag {
            None => return Ok(Value::Null),
            Some(Drag::Vector) => {
                let to = self.attract(a);
                self.vector_event(PointerKind::Drag, to.as_ref().unwrap_or(a))?;
            }
            Some(Drag::Paint { live, points, .. }) => {
                let r = live.push(&strokes(&seen)?)?;
                points.extend(seen);
                self.hurt(r);
            }
            Some(Drag::Trail { points } | Drag::Lasso { points, .. }) => points.extend(seen),
            Some(Drag::Marquee { from, to: end, .. }) => {
                *end = to;
                if yes(a, "shift") {
                    let side = (to[0] - from[0]).abs().max((to[1] - from[1]).abs());
                    *end = [from[0] + side.copysign(to[0] - from[0]), from[1] + side.copysign(to[1] - from[1])];
                }
            }
            Some(Drag::Gradient { to: end, .. } | Drag::Carry { to: end, .. } | Drag::Poly { next: end, .. }) => *end = to,
            Some(Drag::Warp { points }) => {
                points.extend(seen);
                self.warp()?;
            }
            Some(Drag::Board { .. }) => self.pull_board(to, a),
            Some(Drag::Shift { from, grip, frame }) => {
                let (from, grip, frame) = (*from, *grip, *frame);
                self.snaps.clear();
                let to = match grip {
                    Grip::Side(sx, sy) if !yes(a, "ctrl") && !yes(a, "shift") => self.snap_side(from, to, [sx, sy], frame, num(a, "tol")),
                    _ => to,
                };
                trial = shifted(from, to, grip, frame, a);
                if grip == Grip::Body && !yes(a, "ctrl")
                    && let Some((_, p)) = &mut trial
                {
                    self.snap(p, frame, num(a, "tol"));
                }
                self.note = trial.as_ref().and_then(|(_, p)| told(p, grip, frame)).map(|t| json!({ "at": to, "text": t }));
            }
        }
        if let Some((id, p)) = trial {
            // selected pixels move by themselves, a whole layer without being resampled
            let part = self.p.active().is_some_and(|d| d.doc.selection.is_some());
            let (id, p) = if id == "layer.translate" && part { ("edit.transform", json!({ "dx": p["dx"], "dy": p["dy"] })) } else { (id, p) };
            // with artboards the whole way is only gone when it is let go: which one it lands on counts
            self.moved = (id == "layer.translate" && self.has_boards()).then(|| [p["dx"].as_i64().unwrap_or(0), p["dy"].as_i64().unwrap_or(0)]);
            if self.moved.is_none() || !self.loose() || self.again("edit.transform", p.clone()).is_err() {
                self.again(id, p)?;
            }
        }
        self.touch();
        Ok(Value::Null)
    }

    /// Where the layers that stay are, those in the way of a moved one: the frames its edges go to.
    pub fn neighbors(&self) -> Vec<[f64; 4]> {
        fn go(layers: &[Layer], own: &dyn Fn(LayerId) -> bool, all: Rect, out: &mut Vec<[f64; 4]>) {
            for l in layers.iter().filter(|l| l.visible && !own(l.id)) {
                if let LayerContent::Group(g) = &l.content {
                    if let Some(b) = &g.artboard {
                        out.push([b.rect.x0, b.rect.y0, b.rect.x1, b.rect.y1].map(f64::from));
                    }
                    go(&g.children, own, all, out);
                    continue;
                }
                let r = extent(l).intersect(&all);
                // (what covers everything is the canvas again)
                if !r.is_empty() && r != all {
                    out.push([r.x0, r.y0, r.x1, r.y1].map(f64::from));
                }
            }
        }
        let mut out = vec![];
        if let Some(d) = self.p.active() {
            go(&d.doc.layers, &|id| d.is_layer_selected(id) || d.active_layer == Some(id), d.doc.bounds(), &mut out);
            out.truncate(200);
        }
        out
    }

    /// The button is let go. A second click on text with a tool that chooses objects goes on writing there.
    pub fn release(&mut self, a: &Value) -> Result<Value, Fail> {
        let (x, y) = (num(a, "x"), num(a, "y"));
        let twice = matches!(self.tool.as_str(), "move" | "node" | "inner") && a.get("count").and_then(Value::as_u64) == Some(2);
        let words = if twice { self.words_at(x, y) } else { None };
        let mut once = a.clone();
        if words.is_some() {
            once["count"] = json!(1);
        }
        let r = self.let_go_of(&once)?;
        if let Some(id) = words {
            if self.v.layer() != Some(id) || self.together() {
                self.choose(id, false)?;
            }
            let before = self.tool.clone();
            self.pick_tool("text")?;
            // (where the cursor goes; the text is there already, so nothing is drawn or lined up)
            self.vector_event(PointerKind::Down, &once)?;
            self.vector_event(PointerKind::Up, &once)?;
            self.settle()?;
            self.before = Some(before);
            self.touch();
        }
        Ok(r)
    }

    /// The vector layer whose text is the topmost thing here, its lines counted whole: between the
    /// letters what is under them shows, but the text is what is meant.
    fn words_at(&mut self, x: f64, y: f64) -> Option<LayerId> {
        fn above(layers: &[Layer], end: Option<LayerId>, out: &mut Vec<Layer>) -> bool {
            for l in layers.iter().rev().filter(|l| l.visible && !l.locks.all && !l.locks.position) {
                match &l.content {
                    LayerContent::Group(g) if above(&g.children, end, out) => return true,
                    _ if is_vector(l) => out.push(l.clone()),
                    _ => {}
                }
                if Some(l.id) == end {
                    return true;
                }
            }
            false
        }
        let mut found = vec![];
        above(&self.p.active()?.doc.layers, self.hit(x, y), &mut found);
        found.iter().find(|l| self.v.writes_at(l, x, y)).map(|l| l.id)
    }

    fn let_go_of(&mut self, a: &Value) -> Result<Value, Fail> {
        (self.snapped, self.note) = ([None, None], None);
        if self.clicking() {
            // (a second click in one place ends it)
            return if a.get("count").and_then(Value::as_u64) == Some(2) { self.close_poly() } else { Ok(Value::Null) };
        }
        let tap = self.tap.take();
        let Some(drag) = self.drag.take() else { return Ok(Value::Null) };
        self.snaps.clear();
        if let (Drag::Shift { from, .. }, Some(on)) = (&drag, tap)
            && (num(a, "x") - from[0]).hypot(num(a, "y") - from[1]) <= num(a, "tol") * 0.25
        {
            // a click on one of several makes it the key one, a second click takes that back; one beside them lets go
            self.untry();
            match on {
                Some(id) => self.key = (self.key_layer() != Some(id)).then_some(id),
                None => self.let_go()?,
            }
            self.moved = None;
            self.touch();
            return Ok(Value::Null);
        }
        let moved = self.moved.take();
        let o = self.options().clone();
        self.touch();
        match drag {
            Drag::Vector => {
                if self.tool == "measure" && self.began != [num(a, "x"), num(a, "y")] {
                    self.ruler = Some([self.began[0], self.began[1], num(a, "x"), num(a, "y")]);
                }
                let inks = self.v.s.execute("paint.proxies", &json!({}))?;
                let to = self.attract(a);
                self.snaps.clear();
                self.vector_event(PointerKind::Up, to.as_ref().unwrap_or(a))?;
                self.hold = Hold::Free;
                if writes(&self.tool) {
                    self.dress(&inks, o)?;
                }
                match a.get("count").and_then(Value::as_u64) {
                    Some(2) => self.vector_event(PointerKind::DoubleClick, a)?,
                    Some(3) => self.vector_event(PointerKind::TripleClick, a)?,
                    _ => {}
                }
                self.round_new()?;
                let steps = self.p.active().map_or(0, |d| d.history.past_len());
                self.settle()?;
                if (self.tool == "move" || draws(&self.tool) && !writes(&self.tool) && !matches!(self.tool.as_str(), "pen" | "curve")) && self.has_boards() {
                    self.rehome(steps)?;
                }
            }
            Drag::Board { id, grip, was, now, copy, .. } => {
                if was != now {
                    let r = [now[0], now[1], now[2] - now[0], now[3] - now[1]];
                    self.boarding(&json!({ "op": if copy { "copy" } else { "set" }, "id": id.0, "box": r, "stay": grip != Grip::Body }))?;
                }
            }
            Drag::Paint { live, cmd, mut params, points } => {
                self.hurt(live.bounds());
                params["points"] = json!(points);
                match *live {
                    Live::Stroke(l) => {
                        params["seed"] = json!(l.seed);
                        self.p.offer_live_stroke(*l)?;
                    }
                    Live::Retouch(l) if matches!(cmd, "paint.cloneStamp" | "paint.historyBrush") => self.p.offer_live_retouch(*l)?,
                    // (these are worked out again from the whole stroke)
                    Live::Retouch(_) => {}
                    Live::Dab(l) => self.p.offer_live_dab(*l)?,
                }
                self.run(cmd, params)?;
            }
            Drag::Trail { points } => {
                let mut p = Value::Object(o);
                p["points"] = json!(points);
                if self.tool == "selbrush" {
                    p["mode"] = json!(if yes(a, "alt") { "subtract" } else { "add" });
                    self.run("select.brush", p)?;
                } else if self.tool == "quick" {
                    p["mode"] = json!(if yes(a, "alt") { "subtract" } else { "add" });
                    self.run("select.quick", p)?;
                } else {
                    self.aim(&mut p);
                    let (cmd, _) = painter(&self.tool).ok_or("no such brush")?;
                    self.run(cmd, p)?;
                }
            }
            Drag::Marquee { from, to, mode } => {
                let still = (to[0] - from[0]).abs() < 2.0 && (to[1] - from[1]).abs() < 2.0;
                if self.tool == "object" {
                    let p = if still { json!({ "point": from, "mode": mode }) } else { json!({ "rect": [from[0].min(to[0]), from[1].min(to[1]), (to[0] - from[0]).abs(), (to[1] - from[1]).abs()], "mode": mode }) };
                    self.run("select.object", p)?;
                    return Ok(Value::Null);
                }
                if matches!(self.tool.as_str(), "board" | "slice") {
                    if !still {
                        let r = [from[0].min(to[0]).round(), from[1].min(to[1]).round(), (to[0] - from[0]).abs().round().max(1.0), (to[1] - from[1]).abs().round().max(1.0)];
                        if self.tool == "board" {
                            self.draw_board(r)?;
                        } else {
                            self.run("slice.new", json!({ "rect": r }))?;
                        }
                    }
                    return Ok(Value::Null);
                }
                let r = [from[0].min(to[0]).round(), from[1].min(to[1]).round(), from[0].max(to[0]).round(), from[1].max(to[1]).round()];
                if r[2] - r[0] < 1.0 || r[3] - r[1] < 1.0 {
                    // a click beside it all lets go of the selection
                    if mode == "replace" {
                        self.deselect()?;
                    }
                } else {
                    let p = json!({ "x": r[0], "y": r[1], "width": r[2] - r[0], "height": r[3] - r[1], "ellipse": self.tool == "oval", "feather": o["feather"], "mode": mode });
                    self.run("select.rect", p)?;
                }
            }
            Drag::Lasso { points, mode } => {
                if points.len() < 3 {
                    self.deselect()?;
                } else if self.tool == "magnet" {
                    // (fastened every so often: between those it finds the edge)
                    let far = (o["width"].as_f64().unwrap_or(10.0) * 3.0).clamp(12.0, 80.0);
                    let mut kept: Vec<Value> = vec![points[0].clone()];
                    for p in &points[1..] {
                        let l = kept.last().expect("one is kept");
                        let d = |i: usize| p[i].as_f64().unwrap_or(0.0) - l[i].as_f64().unwrap_or(0.0);
                        if d(0).hypot(d(1)) >= far {
                            kept.push(p.clone());
                        }
                    }
                    if kept.len() < 3 {
                        kept = [0, points.len() / 3, points.len() * 2 / 3].map(|i| points[i].clone()).to_vec();
                    }
                    self.run("select.magneticLasso", json!({ "points": kept, "width": o["width"], "contrast": o["contrast"], "mode": mode, "feather": o["feather"] }))?;
                } else {
                    self.run("select.lasso", json!({ "points": points, "mode": mode, "feather": num(&json!(o), "feather") }))?;
                }
            }
            Drag::Gradient { from, to } => {
                if from != to {
                    self.paintable(true)?;
                    let ends = [self.p.tools.foreground, self.p.tools.background].map(crate::hex);
                    let mut p = json!({ "from": from, "to": to, "style": o["style"], "opacity": o["opacity"], "reverse": o["reverse"] });
                    match o.get("stops").and_then(Value::as_array).filter(|s| s.len() > 1) {
                        Some(s) => p["stops"] = json!(s),
                        None => p["colors"] = json!(ends),
                    }
                    self.aim(&mut p);
                    self.run("paint.gradient", p)?;
                }
            }
            Drag::Shift { .. } if moved.is_some_and(|m| m != [0, 0]) => self.drop_layers(moved.unwrap_or_default())?,
            Drag::Shift { .. } | Drag::Warp { .. } => self.trial = None,
            Drag::Poly { .. } => {}
            Drag::Carry { from, to, .. } => {
                let by = [(to[0] - from[0]).round(), (to[1] - from[1]).round()];
                if by != [0.0, 0.0] {
                    let mut p = Value::Object(o);
                    p["offset"] = json!(by.map(|v| v as i64));
                    self.run(if self.tool == "patch" { "paint.patch" } else { "paint.contentAwareMove" }, p)?;
                }
            }
        }
        Ok(Value::Null)
    }

    /// The corners a rectangle is drawn with.
    fn round_new(&mut self) -> Result<(), Fail> {
        let r = if self.tool == "rectangle" { self.options().get("radius").and_then(Value::as_f64).unwrap_or(0.0) } else { 0.0 };
        if r > 0.0 && self.v.ahead() && !self.v.s.in_interaction() {
            self.v.s.execute("object.setLiveShape", &json!({ "radius": r }))?;
        }
        Ok(())
    }

    /// The press ends without having done anything.
    pub fn drop_press(&mut self) {
        match self.drag.take() {
            Some(Drag::Vector) => {
                let _ = self.v.s.cancel_interaction();
            }
            Some(Drag::Paint { live, .. }) => self.hurt(live.bounds()),
            Some(Drag::Shift { .. } | Drag::Warp { .. }) => self.untry(),
            _ => {}
        }
        self.snaps.clear();
        (self.note, self.tap, self.hold) = (None, None, Hold::Free);
        self.touch();
    }

    pub fn hover(&mut self, a: &Value) -> Result<Value, Fail> {
        let (x, y) = (num(a, "x"), num(a, "y"));
        if let Some(Drag::Poly { next, .. }) = &mut self.drag {
            *next = [x, y];
            self.touch();
            return Ok(Value::Null);
        }
        if self.drag.is_some() || self.p.active().is_none() {
            return Ok(Value::Null);
        }
        let ours = self.theirs().is_some();
        if self.tool == "board" {
            self.hover_board(x, y, num(a, "tol").max(1e-6));
        } else if ours || (self.tool == "move" && self.vector_active() && !self.together()) {
            self.arm()?;
            self.vector_event(PointerKind::Move, a)?;
            let at = self.v.inside(x, y);
            self.cursor = shape(self.v.s.cursor(at, mods(a), self.v.view));
        } else if self.tool == "move" {
            self.cursor = match self.grip(x, y, num(a, "tol").max(1e-6)) {
                Some((Grip::Side(0, _), _)) => "size-v",
                Some((Grip::Side(_, 0), _)) => "size-h",
                Some((Grip::Side(a, b), _)) if a == b => "size-f",
                Some((Grip::Side(..), _)) => "size-b",
                Some((Grip::Turn, _)) => "turn",
                Some((Grip::Body, _)) => "move",
                None => "arrow",
            };
        }
        Ok(Value::Null)
    }

    /// What the drag shows over the picture.
    pub fn sketch(&self) -> Value {
        let mut out = json!({});
        match &self.drag {
            Some(Drag::Marquee { from, to, .. }) => out["marquee"] = json!([from[0].min(to[0]), from[1].min(to[1]), (to[0] - from[0]).abs(), (to[1] - from[1]).abs()]),
            Some(Drag::Lasso { points, .. }) => out["line"] = json!(points),
            Some(Drag::Trail { points }) => out["trail"] = json!(points),
            Some(Drag::Poly { points, next, .. }) => out["line"] = points.iter().chain([next]).map(|p| json!(p)).collect(),
            Some(Drag::Carry { from, to, frame: f }) => out["marquee"] = json!([f[0] + to[0] - from[0], f[1] + to[1] - from[1], f[2] - f[0], f[3] - f[1]]),
            Some(Drag::Gradient { from, to }) => out["span"] = json!([from, to]),
            _ => {}
        }
        if self.tool == "oval" {
            out["round"] = json!(true);
        }
        if let (Some(s), "clone" | "mend") = (self.source, self.tool.as_str()) {
            out["source"] = json!(s);
        }
        if self.snapped != [None, None] {
            out["snap"] = json!(self.snapped);
        }
        out["guides"] = json!(self.snaps);
        if let Some(n) = &self.note {
            out["note"] = n.clone();
        }
        out
    }
}

/// What the drag does so far, in numbers.
fn told(p: &Value, grip: Grip, f: [f64; 4]) -> Option<String> {
    let m = |i: usize| p["matrix"][i].as_f64();
    match grip {
        Grip::Body => Some(format!("dX: {} px\ndY: {} px", p["dx"].as_i64()?, p["dy"].as_i64()?)),
        Grip::Side(..) => Some(format!("W: {} px\nH: {} px", ((f[2] - f[0]) * m(0)?.abs()).round(), ((f[3] - f[1]) * m(3)?.abs()).round())),
        Grip::Turn => Some(format!("{:.1}°", -m(1)?.atan2(m(0)?).to_degrees())),
    }
}

/// The command that carries the layers from where they were pressed to where the pointer is.
fn shifted(from: [f64; 2], to: [f64; 2], grip: Grip, f: [f64; 4], a: &Value) -> Option<(&'static str, Value)> {
    let (dx, dy) = (to[0] - from[0], to[1] - from[1]);
    let (shift, alt) = (yes(a, "shift"), yes(a, "alt"));
    match grip {
        Grip::Body => {
            let (dx, dy) = if !shift {
                (dx, dy)
            } else if dx.abs() > dy.abs() {
                (dx, 0.0)
            } else {
                (0.0, dy)
            };
            Some(("layer.translate", json!({ "dx": dx.round() as i64, "dy": dy.round() as i64 })))
        }
        // with Ctrl a corner goes where it is pulled and the others stay: in perspective
        Grip::Side(sx, sy) if yes(a, "ctrl") && sx != 0 && sy != 0 => {
            let mut quad = [[f[0], f[1]], [f[2], f[1]], [f[2], f[3]], [f[0], f[3]]];
            let i = match (sx, sy) {
                (-1, -1) => 0,
                (1, -1) => 1,
                (1, 1) => 2,
                _ => 3,
            };
            quad[i] = [quad[i][0] + dx, quad[i][1] + dy];
            Some(("edit.transform", json!({ "rect": f, "quad": quad })))
        }
        Grip::Side(sx, sy) => {
            let (w, h) = (f[2] - f[0], f[3] - f[1]);
            let (cx, cy) = ((f[0] + f[2]) / 2.0, (f[1] + f[3]) / 2.0);
            let hold = |s: i8, lo: f64, hi: f64, mid: f64| if alt { mid } else if s > 0 { lo } else { hi };
            let (ax, ay) = (hold(sx, f[0], f[2], cx), hold(sy, f[1], f[3], cy));
            let twice = if alt { 2.0 } else { 1.0 };
            let mut kx = if sx == 0 { 1.0 } else { 1.0 + f64::from(sx) * dx * twice / w.max(1.0) };
            let mut ky = if sy == 0 { 1.0 } else { 1.0 + f64::from(sy) * dy * twice / h.max(1.0) };
            if shift && sx != 0 && sy != 0 {
                let k = if kx.abs() > ky.abs() { kx } else { ky };
                (kx, ky) = (k, k);
            }
            let least = |k: f64, n: f64| if k.abs() * n < 1.0 { (1.0 / n).copysign(k) } else { k };
            let (kx, ky) = (least(kx, w.max(1.0)), least(ky, h.max(1.0)));
            Some(("edit.transform", json!({ "matrix": [kx, 0.0, 0.0, ky, ax * (1.0 - kx), ay * (1.0 - ky)] })))
        }
        Grip::Turn => {
            let (cx, cy) = ((f[0] + f[2]) / 2.0, (f[1] + f[3]) / 2.0);
            let mut by = (to[1] - cy).atan2(to[0] - cx) - (from[1] - cy).atan2(from[0] - cx);
            if shift {
                let step = std::f64::consts::PI / 12.0;
                by = (by / step).round() * step;
            }
            let (s, c) = by.sin_cos();
            Some(("edit.transform", json!({ "matrix": [c, s, -s, c, cx - c * cx + s * cy, cy - s * cx - c * cy] })))
        }
    }
}

fn shape(c: vectorcraft_tools::Cursor) -> &'static str {
    use vectorcraft_tools::Cursor as C;
    match c {
        C::Arrow | C::ArrowHollow => "arrow",
        C::Move | C::SelectionMove | C::SelectionCopy => "move",
        C::ResizeH => "size-h",
        C::ResizeV => "size-v",
        C::ResizeNwSe => "size-f",
        C::ResizeNeSw => "size-b",
        C::Rotate | C::RotateToward(_) => "turn",
        C::DirectAnchor | C::DirectAnchorSelected | C::ReshapeSegment | C::CornerRadius => "point",
        _ if text_cursor(&c) => "text",
        _ => "cross",
    }
}

fn text_cursor(c: &vectorcraft_tools::Cursor) -> bool {
    format!("{c:?}").contains("Text") || format!("{c:?}").contains("Type")
}

pub fn text_of<'a>(a: &'a Value, k: &str) -> Result<&'a str, Fail> {
    text(a, k).ok_or_else(|| Fail(format!("{k} is missing")))
}
