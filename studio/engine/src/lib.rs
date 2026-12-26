//! PhotoCraft's and VectorCraft's engines on one document, for shade-studio.
//!
//! The document is PhotoCraft's: one stack of layers, one history, one file. Vector layers are
//! smart objects in it that VectorCraft edits (vector.rs). What the pointer does is in tools.rs, the
//! picture in view.rs.
//!
//! asks: run {id, params, again} (a command of PhotoCraft's; `again`: in place of the one before) ·
//! vec {id, params, again} (of VectorCraft's, on the active vector layer) · tool {name} · opt {key, value} ·
//! view {scale} · press/release {x, y, shift, ctrl, alt, tol, count} · drag (only the last counts) ·
//! aids {smart, guides, grid, pixel, corners} (what things snap to and which handles show) ·
//! align {axis, way, to} · space {axis, gap} · keylayer {id} (the chosen layers, together) · ink {at: [[x, y, pressure]]} (every place counts) · hover · drop · key {key, …} · type {text} ·
//! color {which, value, again} · every (all that can be asked of both, to be found) · fx {id, params, again} (an effect of VectorCraft's) · pick {x, y} · choose {id, more} · object {id, more} · mask {on} ·
//! effect {index, params, remove, again} (one of the active layer's) · delete · nudge {dx, dy} · copy {cut} · paste · place {path | data} · untry · still · fold {id} (a group in the list) · rasterize · trace · export {path, …} · fonts · offers
//! pictures: canvas {x, y, scale, w, h} · ants (the same) · thumb {id, size, mask} ·
//! glimpse {id, params, size}: the picture small, as this command would leave it · tip {name, w, h}: a stroke of this brush, white

mod aids;
mod boards;
mod lens;
mod every;
mod tint;
mod looks;
mod more;
mod tools;
mod vector;
mod view;

use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;

use photocraft_doc::{BlendMode, Document, Layer, LayerContent, LayerId, SmartObject, SmartSource};
use photocraft_engine::Session;
use photocraft_format::{PcraftWriter, SaveOptions};
use photocraft_geom::Rect;
use shade_office_bridge::serde_json::{Map, Value, json};
use shade_office_bridge::{App, Picture, Want, hash, num, office, text, yes};
use tools::{Drag, text_of};
use vector::{Vectors, is_vector};
use view::{Canvas, View};

pub struct Fail(pub String);

impl<E: std::fmt::Display> From<E> for Fail {
    fn from(e: E) -> Self {
        Fail(e.to_string())
    }
}

type Done = Result<Value, Fail>;

/// Files VectorCraft opens; they become a document with a vector layer.
const DRAWINGS: [&str; 9] = ["svg", "svgz", "ai", "eps", "pdf", "vectorcraft", "cdr", "dxf", "emf"];

pub struct Studio {
    p: Session,
    v: Vectors,
    canvas: Canvas,
    writer: PcraftWriter,
    path: Option<String>,
    title: String,
    /// It came from a crash copy, or has no file of its own yet that could be saved to.
    adopted: bool,
    tool: String,
    opts: HashMap<String, Value>,
    drag: Option<Drag>,
    /// The revision a trial left: the next one takes its place.
    /// The command it was.
    trying: String,
    trial: Option<u64>,
    /// What is tried on shapes is only in VectorCraft yet: the document gets it once it is kept.
    light: bool,
    /// Only the vector layers are shown.
    solo: bool,
    /// The shapes it was tried on.
    tried: Vec<vectorcraft_doc::NodeId>,
    source: Option<[f64; 2]>,
    offset: Option<[f64; 2]>,
    /// The lines what is being moved stopped at.
    snapped: [Option<f64>; 2],
    /// The frames of the layers that stay, while one is moved.
    near: Vec<[f64; 4]>,
    /// What things snap to, and the marks where they did.
    aids: aids::Aids,
    snaps: Vec<Value>,
    /// What a drag does, in numbers beside the pointer.
    note: Option<Value>,
    hold: aids::Hold,
    /// The one of several layers the others align to; what a press on them was on, until it is a drag.
    key: Option<LayerId>,
    tap: Option<Option<LayerId>>,
    /// The tool a double click on text was made with: Escape goes back to it.
    before: Option<String>,
    /// The shapes as they were before a text was begun in one of them.
    unwritten: Option<std::sync::Arc<vectorcraft_doc::Document>>,
    /// Where the press began, and what was measured last.
    began: [f64; 2],
    ruler: Option<[f64; 4]>,
    cursor: &'static str,
    says: Option<String>,
    /// Counts everything that can change the picture.
    shown: u64,
    /// The revision the picture shows, and what else of it is out of date.
    drawn: u64,
    hurt: Option<Rect>,
    all: bool,
    slow: Option<(u64, Map<String, Value>)>,
    fonts: Option<Value>,
    copied_art: bool,
    small: looks::Small,
    pub(crate) looking: more::Looking,
    /// How far the document moved to make room on its left and at its top, all together; what it
    /// was in every state the history still has.
    corner: [i64; 2],
    corners: Vec<(std::sync::Weak<Document>, [i64; 2])>,
    stood: Option<Arc<Document>>,
    /// By how much the last command moved it, where that is known.
    aside: Option<[i64; 2]>,
    /// The way layers were dragged so far.
    moved: Option<[i64; 2]>,
}

office!(Studio);

pub fn hex(c: [f32; 4]) -> String {
    let b = |v: f32| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
    format!("#{:02x}{:02x}{:02x}", b(c[0]), b(c[1]), b(c[2]))
}

/// A choice as the commands take it: "HueClockwise" is kept in documents, "hue-clockwise" is asked for.
fn word(v: &Value) -> Value {
    let Some(s) = v.as_str() else { return Value::Null };
    let mut out = String::new();
    for c in s.chars() {
        if c.is_uppercase() && !out.is_empty() && !out.ends_with('-') {
            out.push('-');
        }
        out.extend(c.to_lowercase());
    }
    json!(out)
}

/// What a shape is painted with: a colour, nothing, or the name of what isn't one colour.
fn ink(p: Option<&Value>) -> Value {
    use vectorcraft_color::Paint;
    let Some(p) = p.filter(|p| !p.is_null()) else { return Value::Null };
    match shade_office_bridge::serde_json::from_value::<Paint>(p.clone()) {
        Ok(Paint::None) => Value::Null,
        Ok(Paint::Solid { color, .. }) => json!(color.to_hex()),
        Ok(Paint::Gradient(_)) => json!("gradient"),
        Ok(_) => json!("pattern"),
        Err(_) => json!("mixed"),
    }
}

/// Hide what has no shapes in it.
fn only_shapes(l: &mut Layer) {
    fn any(l: &Layer) -> bool {
        match &l.content {
            LayerContent::Group(g) => g.children.iter().any(any),
            _ => is_vector(l),
        }
    }
    l.visible &= any(l);
    if let LayerContent::Group(g) = &mut l.content {
        g.children.iter_mut().for_each(only_shapes);
    }
}

fn ending(path: &str) -> String {
    Path::new(path).extension().map_or(String::new(), |e| e.to_string_lossy().to_lowercase())
}

fn file_name(path: &str) -> String {
    Path::new(path).file_name().map_or(String::new(), |n| n.to_string_lossy().into_owned())
}

/// What a layer is to the person looking at the list.
/// Where what a layer holds comes from.
fn source(l: &Layer) -> Value {
    match &l.content {
        LayerContent::Smart(s) => match &s.source {
            photocraft_doc::SmartSource::Embedded { file_name, .. } => json!({ "linked": false, "name": file_name }),
            photocraft_doc::SmartSource::Linked { path } => json!({ "linked": true, "name": path, "missing": !Path::new(path).exists() }),
        },
        _ => Value::Null,
    }
}

fn kind(l: &Layer) -> &'static str {
    match &l.content {
        LayerContent::Raster(_) => "pixels",
        LayerContent::Group(_) => "group",
        LayerContent::Adjustment(_) => "adjustment",
        LayerContent::Fill(_) => "fill",
        LayerContent::Text(_) => "text",
        LayerContent::Shape(_) => "shape",
        LayerContent::Smart(_) if is_vector(l) => "vector",
        LayerContent::Smart(_) => "smart",
        LayerContent::Filter(_) => "filter",
    }
}

/// The color a layer is marked with in the list.
fn more_label(l: &Layer) -> Value {
    photocraft_engine::inspect::layer(l).get("labelColor").cloned().filter(|c| c != "none").unwrap_or(Value::Null)
}

/// What a fill layer is filled with.
fn filled(l: &Layer) -> Value {
    match &l.content {
        LayerContent::Fill(f) => looks::fill(f),
        _ => Value::Null,
    }
}

fn layers_deep<'a>(l: &'a [Layer], deep: usize, f: &mut dyn FnMut(&'a Layer, usize)) {
    for l in l.iter().rev() {
        f(l, deep);
        if let LayerContent::Group(g) = &l.content {
            layers_deep(&g.children, deep + 1, f);
        }
    }
}

impl Studio {
    fn touch(&mut self) {
        self.shown = self.shown.wrapping_add(1);
    }

    /// This part of the picture is out of date.
    fn hurt(&mut self, r: Rect) {
        self.hurt = Some(self.hurt.map_or(r, |h| if h.is_empty() { r } else { h.union(&r) }));
        self.touch();
    }

    fn revision(&self) -> u64 {
        self.p.active().map_or(0, |d| d.revision)
    }

    /// VectorCraft holds the layer the document says is active.
    fn follow(&mut self) -> Result<(), Fail> {
        if let Some(d) = self.p.active() {
            let (doc, active) = (d.doc.clone(), d.active_layer);
            self.v.follow(&doc, active)?;
            self.arm()?;
        }
        Ok(())
    }

    /// Finished vector edits go into the document.
    fn settle(&mut self) -> Result<(), Fail> {
        self.light = false;
        if self.apart() {
            self.touch();
            return Ok(());
        }
        if self.v.s.tool_wants_text() && self.begun() {
            // nothing is written yet: no step for that
            self.touch();
            return Ok(());
        }
        self.unwrite();
        let above = self.p.active().and_then(|d| d.active_layer);
        if self.v.settle(&mut self.p, above)? {
            self.follow()?;
        }
        self.touch();
        Ok(())
    }

    fn run(&mut self, id: &str, params: Value) -> Done {
        let r = self.p.execute(id, params)?;
        self.follow()?;
        self.touch();
        Ok(r)
    }

    /// Take back what a trial did, if nothing came after it.
    fn untry(&mut self) {
        if std::mem::take(&mut self.light) {
            self.trial = None;
            let _ = self.v.s.execute("edit.undo", &json!({}));
            if self.tried.is_empty() {
                let _ = self.v.s.execute("select.none", &json!({}));
            }
            self.v.pick(&self.tried);
            return;
        }
        if self.trial.take().is_some_and(|t| t == self.revision()) && self.p.undo() {
            self.unrecord();
            let _ = self.follow();
            // (what it was tried on is chosen again, though the trial may have put something else in its place)
            self.v.pick(&self.tried);
        }
    }

    /// What was tried and taken back is no step of a recording either (those are read from the journal).
    fn unrecord(&mut self) {
        let from = self.p.recording.target.map_or(0, |(start, _)| start);
        if self.p.journal.len() > from && self.p.journal.last().is_some_and(|(id, _)| *id == self.trying) {
            self.p.journal.pop();
        }
    }

    fn again(&mut self, id: &str, params: Value) -> Done {
        self.untry();
        self.trying = id.to_string();
        let was = self.revision();
        let r = self.run(id, params)?;
        self.trial = (self.revision() != was).then(|| self.revision());
        Ok(r)
    }

    fn vec(&mut self, id: &str, params: Value) -> Done {
        // (the grid is kept in a layer)
        if id.starts_with("perspective.") && self.v.layer().is_none() {
            self.ask("fresh", &json!({}))?;
        }
        // the next text looks like the one before it
        if id == "text.setStyle" {
            let o = self.opts.entry("text".into()).or_insert_with(|| json!({}));
            for k in ["font", "style", "size", "justify"] {
                if let Some(v) = params.get(k) {
                    o[k] = v.clone();
                }
            }
            if !self.picked_art() {
                self.touch();
                return Ok(Value::Null);
            }
        }
        let r = self.vec_only(id, &params)?;
        self.settle()?;
        Ok(r)
    }

    /// Done to the shapes, not yet to the document.
    fn vec_only(&mut self, id: &str, params: &Value) -> Done {
        // (it wants something chosen; without a choice all of the layer is meant)
        let whole = id == "recolor.apply" && !self.picked_art();
        if whole {
            self.v.s.execute("select.all", &json!({}))?;
        }
        let aimed = self.aimed(id, params);
        let r = self.v.s.execute(id, aimed.as_ref().unwrap_or(params));
        if whole {
            self.v.s.execute("select.none", &json!({}))?;
        }
        Ok(r?)
    }

    /// Letters that are marked while writing are the ones meant, and the paragraph the cursor is in.
    fn aimed(&self, id: &str, params: &Value) -> Option<Value> {
        const LINES: [&str; 28] = [
            "justify", "leftIndent", "rightIndent", "firstLineIndent", "spaceBefore", "spaceAfter", "list", "bullet", "number", "listAlign", "listLevel", "startNumber", "restartNumbering", "hyphenate", "wordsLongerThan",
            "afterFirst", "beforeLast", "hyphenLimit", "hyphenationZone", "hyphenateCapitalized", "wordSpacing", "letterSpacing", "glyphScaling", "autoLeading", "singleWordJustification", "romanHangingPunctuation", "composer", "direction",
        ];
        let lines = match id {
            "text.setStyle" | "text.setFormat" => params.as_object()?.keys().all(|k| LINES.contains(&k.as_str())),
            "paraStyle.apply" | "paraStyle.new" | "paraStyle.redefine" | "text.tabs.set" | "text.tabs.clear" | "text.convertListToText" => true,
            "charStyle.apply" | "charStyle.new" | "charStyle.redefine" => false,
            _ => return None,
        };
        let (node, from, to) = self.v.marked()?;
        if params.get("start").is_some() || (from == to && !lines) {
            return None;
        }
        let mut p = params.clone();
        (p["id"], p["start"], p["end"]) = (json!(node), json!(from), json!(to));
        Some(p)
    }

    /// Make a layer the one worked on; `more`: with those chosen already.
    fn choose(&mut self, id: LayerId, more: bool) -> Result<(), Fail> {
        self.p.tools.mask_targeted = false;
        self.run("layer.select", json!({ "layer": id.0, "mode": if more { "toggle" } else { "replace" } })).map(|_| ())
    }

    fn deselect(&mut self) -> Result<(), Fail> {
        if self.p.active().is_some_and(|d| d.doc.selection.is_some()) {
            self.run("select.deselect", json!({}))?;
        }
        Ok(())
    }

    fn picked_art(&self) -> bool {
        !self.together() && self.v.s.active().is_some_and(|d| !d.selection.is_empty())
    }

    /// Start with this document in place of the one there is.
    fn take(&mut self, doc: Document, path: Option<String>, title: String) -> Result<(), Fail> {
        while !self.p.documents().is_empty() {
            self.p.close(0);
        }
        self.p.add_document(doc, path.clone());
        self.v.reset();
        self.canvas.clear();
        self.writer = PcraftWriter::new();
        (self.path, self.title, self.adopted) = (path, title, false);
        (self.drag, self.trial, self.source, self.offset, self.says) = (None, None, None, None, None);
        self.p.tools.mask_targeted = false;
        self.all = true;
        self.follow()?;
        self.arm()?;
        self.touch();
        Ok(())
    }

    /// A drawing's art as a vector layer, in the middle of a canvas this size (its own if none is given).
    fn drawing(&mut self, path: &str, canvas: Option<(u32, u32)>) -> Result<(Layer, (u32, u32)), Fail> {
        let mut s = vectorcraft_engine::Session::new();
        s.execute("document.open", &json!({ "path": path }))?;
        let art = s.active().ok_or("The file contains no vector artwork")?.doc.clone();
        let page = art.artboards.first().map(|a| a.rect).ok_or("The file has no pages")?;
        let own = (page.width().ceil().clamp(1.0, 30000.0) as u32, page.height().ceil().clamp(1.0, 30000.0) as u32);
        let (w, h) = canvas.unwrap_or(own);
        // to fit, never enlarged
        let k = (f64::from(w) / page.width()).min(f64::from(h) / page.height()).min(1.0);
        let at = ((f64::from(w) - page.width() * k) / 2.0, (f64::from(h) - page.height() * k) / 2.0);
        let place = craft_geom::Affine::translate(at) * craft_geom::Affine::scale(k) * craft_geom::Affine::translate(-page.origin().to_vec2());
        let name = Path::new(path).file_stem().map_or("Vector".into(), |n| n.to_string_lossy().into_owned());
        Ok((self.v.layer_from(&art, place, name, (w, h))?, (w, h)))
    }

    fn read(&mut self, path: &str) -> Result<Vec<String>, Fail> {
        let p = Path::new(path);
        let (end, name) = (ending(path), file_name(path));
        if end == "pcraft" || p.is_dir() {
            let doc = photocraft_format::load_path(p)?;
            self.take(doc, Some(path.into()), name)?;
            return Ok(vec![]);
        }
        let bare = Path::new(&name).file_stem().map_or(name.clone(), |n| n.to_string_lossy().into_owned());
        if DRAWINGS.contains(&end.as_str()) {
            let (layer, (w, h)) = self.drawing(path, None)?;
            let mut s = Session::new();
            s.execute("file.new", json!({ "width": w, "height": h, "name": bare, "background": "white" }))?;
            let mut doc = (*s.active().ok_or("no document")?.doc).clone();
            doc.insert_above(None, layer);
            self.take(doc, None, bare)?;
            return Ok(vec![]);
        }
        let mut got = photocraft_io::import_file(&name, p, &photocraft_io::ImportOptions::default(), &photocraft_raster::Interrupt::NONE)?;
        let Document { layers, metadata, .. } = &mut got.document;
        vector::unlink(layers.iter_mut(), metadata);
        // only a layered file can take everything back
        let own = matches!(end.as_str(), "psd" | "psb") && !got.source_read_only;
        self.take(got.document, own.then(|| path.into()), if own { name } else { bare })?;
        Ok(got.warnings)
    }

    fn write_native(&mut self, path: &Path) -> Result<(), Fail> {
        let mut doc = (*self.outer().ok_or("No document is open")?).clone();
        doc.scratch_health()?;
        if let Some(n) = path.file_name() {
            doc.name = n.to_string_lossy().into_owned();
        }
        let look = SaveOptions {
            thumbnail: Some(photocraft_compose::thumbnail(&doc, 256)),
            composite: Some(photocraft_compose::thumbnail(&doc, 1024)),
            preview_icc: Some(Arc::new(photocraft_io::pcraft_full_composite_icc(&doc))),
            ..Default::default()
        };
        self.writer.save_path(&doc, path, &look)?;
        Ok(())
    }

    /// Finish what is under way, so that what is saved is what is seen.
    fn finish(&mut self) -> Result<(), Fail> {
        if self.apart() {
            self.come_out(true)?;
        }
        if matches!(self.drag, Some(Drag::Vector)) || self.v.s.in_interaction() {
            self.v.s.commit_interaction()?;
            self.drag = None;
        }
        self.settle()
    }

    fn export(&mut self, a: &Value) -> Done {
        self.finish()?;
        let path = text_of(a, "path")?.to_string();
        let end = ending(&path);
        let doc = self.outer().ok_or("No document is open")?;
        let scale = a.get("scale").and_then(Value::as_f64).unwrap_or(1.0);
        Ok(json!({ "warnings": self.write(&doc, Path::new(&path), &end, scale, a)? }))
    }

    /// The colour in a well: `front` and `back` are what brushes and gradients use, `fill` and `stroke`
    /// what shapes have.
    fn color(&mut self, a: &Value) -> Done {
        let which = text_of(a, "which")?;
        let value = text(a, "value");
        match which {
            "front" | "back" => {
                let key = if which == "front" { "foreground" } else { "background" };
                self.p.execute("tools.setColors", json!({ key: value.ok_or("A brush needs a color")? }))?;
                self.touch();
                Ok(Value::Null)
            }
            _ => {
                if let Some((node, from, to)) = self.v.marked().filter(|m| m.2 > m.1) {
                    let p = json!({ "id": node, "start": from, "end": to, which: value.unwrap_or("none") });
                    return if yes(a, "again") { self.vec_again("text.setRangeStyle", p) } else { self.vec("text.setRangeStyle", p) };
                }
                let id = if which == "fill" { "paint.setFill" } else { "paint.setStroke" };
                let p = value.map_or(json!({ "none": true }), |c| json!({ "color": c }));
                if yes(a, "again") { self.vec_again(id, p) } else { self.vec(id, p) }
            }
        }
    }

    /// As `again`, for VectorCraft: a slider being dragged leaves one step.
    fn vec_again(&mut self, id: &str, p: Value) -> Done {
        self.untry();
        self.tried = self.v.picked();
        // while a slider is dragged only the shapes change: writing them into the document each time
        // costs far more than drawing them
        if self.v.layer().is_some() && !self.v.ahead() && !self.v.s.in_interaction() && !self.v.s.tool_wants_text() {
            let r = self.vec_only(id, &p)?;
            self.light = self.v.ahead();
            self.touch();
            return Ok(r);
        }
        let was = self.revision();
        let r = self.vec(id, p)?;
        self.trial = (self.revision() != was).then(|| self.revision());
        Ok(r)
    }

    fn copy(&mut self, cut: bool) -> Done {
        self.finish()?;
        self.copied_art = self.picked_art();
        if self.copied_art {
            return self.vec(if cut { "edit.cut" } else { "edit.copy" }, json!({}));
        }
        if self.p.active().is_some_and(|d| d.doc.selection.is_none()) {
            self.p.execute("select.all", json!({}))?;
            let r = self.run(if cut { "edit.cut" } else { "edit.copy" }, json!({}));
            self.deselect()?;
            return r;
        }
        self.run(if cut { "edit.cut" } else { "edit.copy" }, json!({}))
    }

    fn delete(&mut self) -> Done {
        if self.picked_art() {
            return self.vec("edit.clear", json!({}));
        }
        if self.p.active().is_some_and(|d| d.doc.selection.is_some()) && !self.v.layer().is_some() {
            return self.run("edit.clear", json!({}));
        }
        self.run("layer.delete", json!({}))
    }

    /// The active pixel layer as a drawing, on a vector layer of its own above it.
    fn trace(&mut self, a: &Value) -> Done {
        use base64::Engine as _;
        let d = self.p.active().ok_or("No document is open")?;
        let (doc, id) = (d.doc.clone(), d.active_layer.ok_or("Select a layer to trace")?);
        let l = doc.layer(id).ok_or("Select a layer to trace")?;
        let r = tools::extent(l).intersect(&doc.bounds());
        if r.is_empty() || is_vector(l) {
            return Err("Select a pixel layer to trace".into());
        }
        let mut one = Document::new("trace", photocraft_geom::Size { width: r.width(), height: r.height() }, doc.mode, doc.depth);
        let mut own = l.clone();
        own.visible = true;
        (own.opacity, own.blend, own.clipped) = (1.0, BlendMode::Normal, false);
        one.layers.push(own);
        let mut s = Session::new();
        s.add_document(one, None);
        s.execute("layer.translate", json!({ "dx": -r.x0, "dy": -r.y0 }))?;
        let flat = s.active().ok_or("no document")?.doc.clone();
        let png = photocraft_io::export(&flat, "png", &photocraft_io::ExportOptions::default())?;
        let mut v = vectorcraft_engine::Session::new();
        v.execute("file.new", &json!({ "width": doc.size.width, "height": doc.size.height, "units": "Pixels" }))?;
        v.execute("file.place", &json!({ "name": "trace.png", "dataBase64": base64::engine::general_purpose::STANDARD.encode(&png.bytes), "link": false }))?;
        v.execute("object.setBounds", &json!({ "x": r.x0, "y": r.y0, "width": r.width(), "height": r.height(), "reference": 0 }))?;
        v.execute("imageTrace.makeAndExpand", &json!({ "preset": text(a, "preset"), "params": a.get("params").cloned().unwrap_or_else(|| json!({ "mode": "color", "colors": a.get("colors").and_then(Value::as_u64).unwrap_or(8) })) }))?;
        let art = v.active().ok_or("no drawing")?.doc.clone();
        let layer = self.v.layer_from(&art, craft_geom::Affine::IDENTITY, format!("{} Traced", l.name), (doc.size.width, doc.size.height))?;
        self.p.edit("Trace", |doc, active| {
            *active = Some(doc.insert_above(Some(id), layer));
            if let Some(l) = doc.layer_mut(id).filter(|_| yes(a, "hide")) {
                l.visible = false;
            }
            Ok(())
        })?;
        self.follow()?;
        self.touch();
        Ok(Value::Null)
    }

    fn place(&mut self, path: &str) -> Done {
        let (above, size) = self.p.active().map(|d| (d.active_layer, (d.doc.size.width, d.doc.size.height))).ok_or("No document is open")?;
        if DRAWINGS.contains(&ending(path).as_str()) {
            let (layer, _) = self.drawing(path, Some(size))?;
            self.p.edit("Place", |doc, active| {
                *active = Some(vector::into(doc, above, layer));
                Ok(())
            })?;
            self.follow()?;
            self.touch();
            return Ok(Value::Null);
        }
        self.run("file.placeEmbedded", json!({ "path": path }))
    }

    fn key(&mut self, a: &Value) -> Done {
        use vectorcraft_tools::ToolKey as K;
        let key = match text(a, "key").unwrap_or("").to_lowercase().as_str() {
            "return" => K::Enter,
            "escape" => K::Escape,
            "backspace" => K::Backspace,
            "delete" => K::Delete,
            "up" => K::Up,
            "down" => K::Down,
            "left" => K::Left,
            "right" => K::Right,
            "home" => K::Home,
            "end" => K::End,
            "tab" => K::Tab,
            _ => return Ok(json!(false)),
        };
        if key == K::Escape && self.drag.is_some() {
            self.drop_press();
            return Ok(json!(true));
        }
        if key == K::Enter && self.clicking() {
            self.close_poly()?;
            return Ok(json!(true));
        }
        if self.theirs().is_none() {
            return Ok(json!(false));
        }
        let m = vectorcraft_tools::Mods { shift: yes(a, "shift"), alt: yes(a, "alt"), cmd: yes(a, "ctrl"), ctrl: yes(a, "ctrl"), space: false };
        self.v.s.tool_key(key, m, self.v.view)?;
        self.v.s.finish_tool_edit()?;
        self.settle()?;
        if key == K::Escape
            && let Some(t) = self.before.take()
        {
            self.pick_tool(&t)?;
        }
        Ok(json!(true))
    }

    fn put(&mut self, what: &str, a: &Value) -> Done {
        let goes_on = matches!(what, "untry" | "hover" | "view" | "peek" | "every" | "offers" | "fonts") || (matches!(what, "vec" | "fx" | "color") && yes(a, "again"));
        if self.light && !goes_on {
            self.settle()?;
        }
        match what {
            "run" => {
                self.finish()?;
                let (id, p) = (text_of(a, "id")?, a.get("params").cloned().unwrap_or_else(|| json!({})));
                if yes(a, "again") {
                    self.again(id, p)
                } else {
                    self.trial = None;
                    self.run(id, p)
                }
            }
            // one of VectorCraft's effects, on the shapes that are chosen
            "fx" => {
                let p = json!({ "effect": text_of(a, "id")?, "params": a.get("params") });
                if yes(a, "again") {
                    self.vec_again("effect.apply", p)
                } else {
                    self.trial = None;
                    self.vec("effect.apply", p)
                }
            }
            "vec" => {
                let (id, p) = (text_of(a, "id")?.to_string(), a.get("params").cloned().unwrap_or_else(|| json!({})));
                if yes(a, "again") {
                    self.vec_again(&id, p)
                } else {
                    self.trial = None;
                    self.vec(&id, p)
                }
            }
            "untry" => {
                self.untry();
                self.touch();
                Ok(Value::Null)
            }
            "fold" => {
                let id = LayerId(a.get("id").and_then(Value::as_u64).ok_or("no layer")?);
                let d = self.p.active_mut().ok_or("No document is open")?;
                if let Some(LayerContent::Group(g)) = Arc::make_mut(d.doc_mut()).layer_mut(id).map(|l| &mut l.content) {
                    g.expanded = !g.expanded;
                }
                // (how the list looks is not a step to undo)
                self.slow = None;
                Ok(Value::Null)
            }
            "still" => {
                self.trial = None;
                Ok(Value::Null)
            }
            "undo" | "redo" => {
                self.trial = None;
                // inside a mask, a tile or a symbol its own steps count
                if self.apart() {
                    self.drop_press();
                    self.v.s.execute(if what == "undo" { "edit.undo" } else { "edit.redo" }, &json!({}))?;
                    self.touch();
                    return Ok(json!(true));
                }
                self.drop_press();
                self.finish()?;
                let done = if what == "undo" { self.p.undo() } else { self.p.redo() };
                self.follow()?;
                self.touch();
                Ok(json!(done))
            }
            "tool" => {
                // (the grid is kept in a layer)
                if text(a, "name") == Some("ground") && self.v.layer().is_none() && self.p.active().is_some() {
                    self.ask("fresh", &json!({}))?;
                }
                self.pick_tool(text_of(a, "name")?)
            }
            "opt" => {
                let key = text_of(a, "key")?.to_string();
                let value = a.get("value").cloned().unwrap_or(Value::Null);
                // symmetry is the engine's to keep: every stroke is drawn on all sides then
                if key == "symmetry" {
                    match value.as_str().filter(|v| *v != "none") {
                        Some(m) => self.p.execute("paint.setSymmetry", json!({ "mode": m }))?,
                        // (it answers with an error when there is none to turn off)
                        None => self.p.execute("paint.symmetryDisable", json!({})).unwrap_or_default(),
                    };
                }
                // a brush brings its own size and hardness along
                if key == "preset" {
                    let all = self.p.execute("brush.presets.list", json!({}))?;
                    if let Some(b) = all["presets"].as_array().into_iter().flatten().find(|b| b["name"] == value) {
                        let (size, hard) = (b["size"].clone(), json!((num(b, "hardness") * 100.0).round()));
                        self.options().extend([("size".to_string(), size), ("hardness".to_string(), hard)]);
                        // what else it is made of shows under its controls
                        self.p.execute("tools.setBrush", json!({ "preset": value }))?;
                        let now = self.p.execute("brush.get", json!({}))?;
                        for (k, by) in [("spacing", 100.0), ("roundness", 100.0), ("angle", 1.0)] {
                            if let Some(v) = now.get(k).and_then(Value::as_f64) {
                                self.options().insert(k.into(), json!((v * by).round()));
                            }
                        }
                    }
                }
                self.options().insert(key, value);
                self.arm()?;
                self.touch();
                Ok(Value::Null)
            }
            "view" => {
                self.v.zoom(num(a, "scale").max(1e-4));
                self.touch();
                Ok(Value::Null)
            }
            "aids" => {
                self.set_aids(a);
                Ok(Value::Null)
            }
            // the line that was measured, made level
            "level" => {
                let [x0, y0, x1, y1] = self.ruler.ok_or("Drag along an edge that should be level first")?;
                self.finish()?;
                self.as_one("Straighten Layer", |s| {
                    s.run("image.analysis.rulerTool", json!({ "start": [x0, y0], "end": [x1, y1] }))?;
                    let v = s.run("image.analysis.straightenLayer", json!({}))?;
                    s.run("image.analysis.rulerTool", json!({ "clear": true }))?;
                    Ok(v)
                })?;
                self.ruler = None;
                Ok(Value::Null)
            }
            "unmeasure" => {
                self.ruler = None;
                self.v.s.cancel_interaction()?;
                self.touch();
                Ok(Value::Null)
            }
            "align" => self.align_layers(a),
            "space" => self.space_layers(a),
            "keylayer" => {
                self.key = a.get("id").and_then(Value::as_u64).map(LayerId);
                self.touch();
                Ok(Value::Null)
            }
            "board" => self.boarding(a),
            "press" => self.press(a),
            "drag" | "ink" => self.go_on(a),
            "release" => self.release(a),
            "hover" => self.hover(a),
            "drop" => {
                self.drop_press();
                Ok(Value::Null)
            }
            "key" => self.key(a),
            "type" => {
                self.v.s.tool_typed_text(text_of(a, "text")?, self.v.view)?;
                self.settle()?;
                Ok(Value::Null)
            }
            "color" => self.color(a),
            "pick" => {
                let d = self.p.active().ok_or("No document is open")?;
                let (x, y) = (num(a, "x").floor() as i32, num(a, "y").floor() as i32);
                if !d.doc.bounds().contains(x, y) {
                    return Ok(Value::Null);
                }
                let c = photocraft_compose::render(&d.doc, Rect::from_xywh(x, y, 1, 1)).px[0];
                Ok(if c[3] < 0.02 { Value::Null } else { json!(hex(c)) })
            }
            "choose" => {
                self.finish()?;
                self.choose(LayerId(a.get("id").and_then(Value::as_u64).ok_or("no layer")?), yes(a, "more"))?;
                Ok(Value::Null)
            }
            "object" => {
                let id = a.get("id").and_then(Value::as_u64).ok_or("no object")?;
                let id = vectorcraft_doc::NodeId(id);
                let more = yes(a, "more");
                self.v.s.select(|_, sel| if more { sel.toggle(id) } else { sel.set([id]) })?;
                self.touch();
                Ok(Value::Null)
            }
            "mask" => {
                self.p.tools.mask_targeted = yes(a, "on");
                self.touch();
                Ok(Value::Null)
            }
            "effect" => {
                self.finish()?;
                let (id, p) = self.effect(a)?;
                if yes(a, "again") {
                    self.again(id, p)
                } else {
                    self.trial = None;
                    self.run(id, p)
                }
            }
            "delete" => self.delete(),
            "nudge" => {
                let (dx, dy) = (num(a, "dx"), num(a, "dy"));
                if self.picked_art() {
                    return self.vec("object.move", json!({ "dx": dx, "dy": dy }));
                }
                self.run("layer.translate", json!({ "dx": dx as i64, "dy": dy as i64 }))
            }
            "copy" => self.copy(yes(a, "cut")),
            // (what is seen, all layers together: for other programs and for a new layer)
            "copyMerged" => {
                self.finish()?;
                self.trial = None;
                self.run("edit.copyMerged", json!({}))?;
                self.copied_art = false;
                self.clip()
            }
            "paste" => {
                if self.copied_art { self.vec("edit.pasteInFront", json!({})) } else { self.run("edit.paste", json!({})) }
            }
            "all" => {
                if self.v.layer().is_some() && (yes(a, "shapes") || self.tool == "move" || self.tool == "node") {
                    self.vec("select.all", json!({}))
                } else {
                    self.run("select.all", json!({}))
                }
            }
            "none" => {
                self.v.s.select(|_, s| s.clear())?;
                self.deselect()?;
                self.touch();
                Ok(Value::Null)
            }
            "place" => {
                self.finish()?;
                if yes(a, "linked") && !DRAWINGS.contains(&ending(text_of(a, "path")?).as_str()) {
                    return self.run("file.placeLinked", json!({ "path": text(a, "path") }));
                }
                // a drawing or a picture from the clipboard; the layer is called what its file is
                use base64::Engine as _;
                let (end, bytes) = match (text(a, "svg"), text(a, "data")) {
                    (Some(svg), _) => ("svg", svg.as_bytes().to_vec()),
                    (None, Some(data)) => ("png", base64::engine::general_purpose::STANDARD.decode(data)?),
                    _ => return self.place(text_of(a, "path")?),
                };
                let dir = std::env::temp_dir().join(format!("shade-studio-{}-{:p}", std::process::id(), self));
                std::fs::create_dir_all(&dir)?;
                let file = dir.join(format!("Pasted.{end}"));
                let r = std::fs::write(&file, bytes).map_err(Fail::from).and_then(|()| self.place(&file.to_string_lossy()));
                let _ = std::fs::remove_dir_all(&dir);
                r
            }
            "trace" => {
                self.finish()?;
                self.trace(a)
            }
            "export" => self.export(a),
            // what a command of VectorCraft says, without anything being done
            "peek" => {
                let none = json!({});
                Ok(self.v.s.execute(text_of(a, "id")?, a.get("params").unwrap_or(&none))?)
            }
            // a vector layer with nothing on it yet
            "fresh" => {
                self.finish()?;
                let d = self.p.active().ok_or("No document is open")?;
                let (size, above) = (d.doc.size, d.active_layer);
                let l = self.v.empty(size.width, size.height)?;
                self.p.edit("New Vector Layer", move |doc, active| {
                    *active = Some(vector::into(doc, above, l));
                    Ok(())
                })?;
                self.follow()?;
                self.touch();
                Ok(Value::Null)
            }
            // only the vector layers are shown, or everything again; the document stays as it is
            "solo" => {
                self.solo = yes(a, "on");
                self.all = true;
                self.touch();
                Ok(Value::Null)
            }
            "every" => Ok(json!(self.every())),
            // some of them, by their ids, as they can be used now
            // whether commands can be used now: [id, …] → { id: why not }. One both engines have by
            // that name isn't judged.
            "can" => {
                let ids: Vec<&str> = a.get("ids").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).collect();
                let mut out = Map::new();
                let ours = self.p.execute("command.list", json!({})).unwrap_or(Value::Null);
                let ours = ours.as_array().or_else(|| ours.as_object()?.values().find_map(Value::as_array)).cloned().unwrap_or_default();
                let theirs = self.v.s.commands();
                for id in ids {
                    let (bare, vec) = id.strip_prefix("vec:").map_or((id, false), |b| (b, true));
                    let a = if vec { None } else { ours.iter().find(|c| c["id"] == bare) };
                    let b = theirs.iter().find(|c| c.id == bare);
                    let why = match (a, b) {
                        (Some(a), None) if a["enabled"] == json!(false) => a["disabledReason"].as_str().unwrap_or("").to_string(),
                        (None, Some(b)) if !b.enabled => b.disabled_reason.as_deref().unwrap_or("").to_string(),
                        _ => continue,
                    };
                    out.insert(id.into(), json!(why));
                }
                Ok(Value::Object(out))
            }
            "some" => {
                let ids: Vec<&str> = a.get("ids").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).collect();
                Ok(json!(self.every().into_iter().filter(|c| c["id"].as_str().is_some_and(|i| ids.contains(&i))).collect::<Vec<_>>()))
            }
            // something of a library, used: in the theme's colors, with `tint`
            "kit" => {
                self.finish()?;
                self.trial = None;
                self.v.take_from(a)?;
                self.settle()?;
                Ok(Value::Null)
            }
            "offers" => {
                self.remember();
                Ok(shade_office_bridge::serde_json::from_str(include_str!("offers.json"))?)
            }
            "fonts" => {
                if self.fonts.is_none() {
                    self.fonts = Some(self.v.s.execute("text.fontList", &json!({}))?);
                }
                Ok(self.fonts.clone().unwrap_or(Value::Null))
            }
            _ => self.more(what, a),
        }
    }

    /// The document as the picture shows it: with the stroke being drawn, and the art being dragged.
    fn seen(&mut self) -> Option<(Arc<Document>, Vec<LayerId>, bool)> {
        let doc = match &self.drag {
            Some(Drag::Paint { live, .. }) => live.doc().clone(),
            _ => self.p.active()?.doc.clone(),
        };
        if let Some(one) = self.only_frame(&doc) {
            return Some((one, vec![], true));
        }
        let doc = if self.solo || self.looking.outline {
            let mut own = (*doc).clone();
            own.layers.iter_mut().for_each(only_shapes);
            Arc::new(own)
        } else {
            doc
        };
        if self.looking.outline {
            let top = self.v.all_seen(&doc);
            return Some((doc, top, true));
        }
        let top = self.v.on_top(&doc);
        // art that others blend with is drawn as pixels in its place
        let held = self.v.layer();
        if self.v.ahead() && held.is_some_and(|id| !top.contains(&id)) {
            if let Some((id, px)) = self.v.pixels(&doc, vector::beyond(doc.size.width, doc.size.height)) {
                let mut own = (*doc).clone();
                if let Some(LayerContent::Smart(s)) = own.layer_mut(id).map(|l| &mut l.content) {
                    s.cache = Some(px);
                }
                return Some((Arc::new(own), top, true));
            }
        }
        Some((doc, top, false))
    }

    fn draw_canvas(&mut self, v: &View) -> Option<Picture> {
        let (doc, top, mixed) = self.seen()?;
        let changed = self.p.active()?.damage_since(self.drawn);
        let part = match (self.all || mixed, changed, self.hurt) {
            (true, ..) | (_, None, _) => None,
            (_, Some(a), Some(b)) => Some(if a.is_empty() { b } else if b.is_empty() { a } else { a.union(&b) }),
            (_, Some(a), None) => Some(a),
        };
        // pixels that stood in for the art are out of date the next time as well
        (self.all, self.hurt, self.drawn) = (mixed, None, self.revision());
        let mut rgba = self.canvas.draw(&doc, &top, part, v, self.drawn, Some(&mut lens::Pens { v: &mut self.v, now: true }));
        if self.looking.outline {
            rgba.fill(0);
            for [x0, y0, x1, y1] in view::papers(&doc).iter().map(|r| view::spot(v, r)) {
                rgba.chunks_exact_mut(v.w * 4).take(y1).skip(y0).for_each(|l| l[x0 * 4..x1.max(x0) * 4].fill(255));
            }
        }
        self.lay(&doc, top, &mut rgba, v);
        if let Some(px) = self.v.draw_new(v) {
            view::over(&mut rgba, &px, v.w, 1.0);
        }
        self.develop(&mut rgba, v);
        Some(Picture { w: v.w as u32, h: v.h as u32, rgba })
    }

    fn thumb(&self, w: &Want) -> Option<(photocraft_raster::Surface, bool)> {
        let id = LayerId(w.arg.get("id")?.as_u64()?);
        let l = self.p.active()?.doc.layer(id)?;
        if yes(&w.arg, "mask") { Some((l.mask.as_ref()?.surface.clone(), true)) } else { Some((l.surface()?.clone(), false)) }
    }

    /// A fill layer has no pixels of its own: what it would paint is drawn.
    fn thumb_fill(&self, w: &Want) -> Option<&photocraft_doc::Layer> {
        let l = self.p.active()?.doc.layer(LayerId(w.arg.get("id")?.as_u64()?))?;
        (matches!(l.content, LayerContent::Fill(_)) && !yes(&w.arg, "mask")).then_some(l)
    }

    fn draw_thumb(&self, w: &Want) -> Option<Picture> {
        if let Some(l) = self.thumb_fill(w) {
            let size = num(&w.arg, "size").clamp(8.0, 256.0) as u32;
            let mut d = photocraft_doc::Document::new("thumb", photocraft_geom::Size { width: size, height: size }, photocraft_color::ColorMode::Rgb, photocraft_color::SampleType::U8);
            let mut l = l.clone();
            (l.mask, l.visible, l.opacity) = (None, true, 1.0);
            d.layers.push(l);
            let t = photocraft_compose::thumbnail(&d, size);
            return Some(Picture { w: t.width, h: t.height, rgba: t.pixels });
        }
        let (s, mask) = self.thumb(w)?;
        let size = num(&w.arg, "size").clamp(8.0, 256.0) as u32;
        let doc = &self.p.active()?.doc;
        let r = if mask { doc.bounds() } else { s.content_bounds() };
        if r.is_empty() {
            return Some(Picture { w: 1, h: 1, rgba: vec![0; 4] });
        }
        let k = f64::from(size) / f64::from(r.width().max(r.height()));
        let side = |n: u32| ((f64::from(n) * k).round() as u32).clamp(1, size);
        let (tw, th) = (side(r.width()), side(r.height()));
        let mut rgba = Vec::with_capacity((tw * th * 4) as usize);
        const N: u32 = 3;
        for y in 0..th {
            for x in 0..tw {
                let mut sum = [0f32; 4];
                for (sx, sy) in (0..N * N).map(|i| (i % N, i / N)) {
                    let at = |i: u32, s: u32, n: u32, all: u32| ((f64::from(i * N + s) + 0.5) / f64::from(n * N) * f64::from(all)) as i32;
                    let (px, py) = (r.x0 + at(x, sx, tw, r.width()), r.y0 + at(y, sy, th, r.height()));
                    let c = if mask {
                        let v = s.pixel(px, py).first().copied().unwrap_or(0.0);
                        [v, v, v, 1.0]
                    } else {
                        s.rgba(px, py)
                    };
                    for i in 0..3 {
                        sum[i] += c[i].clamp(0.0, 1.0) * c[3];
                    }
                    sum[3] += c[3];
                }
                rgba.extend(sum.map(|v| (v / (N * N) as f32 * 255.0 + 0.5) as u8));
            }
        }
        // always a square, so that the list need not know the shape
        let mut square = vec![0; (size * size * 4) as usize];
        let (left, top) = ((size - tw) / 2, (size - th) / 2);
        for (y, row) in rgba.chunks_exact(tw as usize * 4).enumerate() {
            let at = ((top as usize + y) * size as usize + left as usize) * 4;
            square[at..at + row.len()].copy_from_slice(row);
        }
        Some(Picture { w: size, h: size, rgba: square })
    }

    /// What only an edit changes: made again when one happened.
    fn settled(&mut self) -> Map<String, Value> {
        let vector = self.v.s.active().map_or(0, |d| d.revision);
        let looks = self.p.active().map_or(String::new(), |d| format!("{:?} {:?}", d.channel_view, self.looking.frame));
        // (with nothing chosen, what the next object is drawn with changes without the drawing changing)
        let next = if self.picked_art() { String::new() } else { format!("{:?} {:?}", self.v.s.shown_stroke(), self.v.s.execute("paint.proxies", &json!({})).ok()) };
        let next = format!("{next} {:?}", self.v.s.appearance_item());
        let pins = self.p.active().map_or((String::new(), 0), |d| (format!("{:?}", d.color_samplers), d.snapshots_generation()));
        let next = format!("{next} {pins:?} {:?} {:?} {}", self.ruler, self.v.s.draw_mode, self.v.s.active().is_some_and(|d| d.global_edit.is_some()));
        let stamp = hash((self.revision(), (looks, next), self.within().to_string(), vector, self.v.layer().map(|l| l.0), self.p.tools.mask_targeted, &self.path, &self.title, self.p.tools.foreground.map(f32::to_bits), self.p.tools.background.map(f32::to_bits)));
        if let Some((s, m)) = &self.slow
            && *s == stamp
        {
            return m.clone();
        }
        let mut m = Map::new();
        let Some(d) = self.p.active() else {
            m.insert("doc".into(), json!({ "open": false }));
            m.insert("layers".into(), json!([]));
            return m;
        };
        let (doc, active) = (d.doc.clone(), d.active_layer);
        let chosen = d.selected_layers().to_vec();
        let d_view = json!(d.channel_view);
        m.insert("doc".into(), json!({
            "open": true, "w": doc.size.width, "h": doc.size.height, "dpi": doc.resolution_dpi, "name": self.title, "path": self.path,
            "guides": [doc.guides.vertical, doc.guides.horizontal], "comps": doc.layer_comps.iter().map(|c| json!({ "id": c.id, "name": c.name })).collect::<Vec<_>>(),
            "corner": self.corner, "board": active.and_then(|id| if doc.layer(id).is_some_and(|l| l.artboard().is_some()) { Some(id) } else { doc.artboard_of(id) }).map(|id| id.0),
            "boards": doc.artboards().iter().map(|(id, name, b)| json!({ "id": id.0, "name": name, "box": [b.rect.x0, b.rect.y0, b.rect.width(), b.rect.height()], "paper": format!("{:?}", b.background).to_lowercase() })).collect::<Vec<_>>(),
            "slices": doc.slices.list.iter().map(|s| json!({ "id": s.id, "name": s.name, "box": [s.rect.x0, s.rect.y0, s.rect.width(), s.rect.height()] })).collect::<Vec<_>>(),
            "notes": doc.notes.iter().map(|n| json!({ "at": n.position, "text": n.text })).collect::<Vec<_>>(),
            "masking": doc.quick_mask.is_some(), "samplers": d.color_samplers, "ruler": self.ruler,
            "counts": doc.measurement.count_groups.iter().enumerate().map(|(i, g)| json!({ "name": g.name, "at": g.points, "on": g.visible, "active": i == doc.measurement.active_count_group })).collect::<Vec<_>>(),
            "snaps": d.snapshots().iter().map(|s| json!({ "id": s.id, "name": s.name })).collect::<Vec<_>>(),
            "drawing": format!("{:?}", self.v.s.draw_mode).to_lowercase(), "alike": self.v.s.active().is_some_and(|d| d.global_edit.is_some()),
            "alphas": doc.channels.iter().map(|c| c.name.clone()).collect::<Vec<_>>(), "channels": d_view, "deep": self.deep(), "moving": self.moving(&doc), "profile": doc.icc_profile.is_some(),
            "step": format!("{:?}", self.revision()), "dirty": self.dirty(), "bits": doc.depth.bits(), "mode": format!("{:?}", doc.mode),
        }));
        let mut layers = vec![];
        let mut shut: Option<usize> = None;
        layers_deep(&doc.layers, 0, &mut |l, deep| {
            if shut.is_some_and(|s| deep > s) {
                return;
            }
            shut = None;
            let group = match &l.content {
                LayerContent::Group(g) => Some(g.expanded),
                _ => None,
            };
            if group == Some(false) {
                shut = Some(deep);
            }
            let kind = kind(l);
            let adjusts = match &l.content {
                LayerContent::Adjustment(a) => Some(photocraft_engine::commands::adjustment_kind(a)),
                _ => None,
            };
            layers.push(json!({
                "id": l.id.0, "deep": deep, "name": l.name, "kind": kind, "adjusts": adjusts, "open": group, "visible": l.visible,
                "locked": l.locks.all || l.locks.position, "clipped": l.clipped, "mask": l.mask.is_some(), "effects": l.effects.items.len(),
                "linked": matches!(&l.content, LayerContent::Smart(s) if matches!(s.source, photocraft_doc::SmartSource::Linked { .. })),
                "label": more_label(l), "active": Some(l.id) == active, "on": chosen.contains(&l.id),
            }));
        });
        m.insert("layers".into(), json!(layers));
        m.insert("layer".into(), active.and_then(|id| doc.layer(id)).map_or(Value::Null, |l| self.about(l)));
        m.insert("objects".into(), json!(self.v.objects()));
        m.insert("art".into(), self.about_art());
        m.insert("colors".into(), json!({ "front": hex(self.p.tools.foreground), "back": hex(self.p.tools.background) }));
        let h = &self.p.active().expect("one is open").history;
        m.insert("history".into(), json!({
            "undo": h.can_undo().then(|| h.current_label()), "redo": h.redo_label(),
            "steps": h.entries().into_iter().chain(h.redo_labels().map(str::to_string)).collect::<Vec<_>>(), "at": h.past_len(),
        }));
        m.insert("picked".into(), doc.selection.as_ref().map_or(Value::Null, |s| {
            let r = s.content_bounds();
            json!([r.x0, r.y0, r.width(), r.height()])
        }));
        self.slow = Some((stamp, m.clone()));
        m
    }

    /// The active layer in full.
    fn about(&self, l: &Layer) -> Value {
        let r = tools::extent(l);
        let more = photocraft_engine::inspect::layer(l);
        let effects: Vec<Value> = l
            .effects
            .items
            .iter()
            .map(|e| json!({ "kind": e.label(), "key": photocraft_engine::layer_style::kind_of(e), "on": e.enabled(), "params": looks::effect(e) }))
            .collect();
        json!({
            "id": l.id.0, "kind": kind(l), "name": l.name, "opacity": (l.opacity * 100.0).round(), "fill": (l.fill_opacity * 100.0).round(), "blend": l.blend.label(),
            "clipped": l.clipped, "locked": l.locks.all, "mask": l.mask.is_some(), "maskOn": l.mask.as_ref().is_some_and(|m| m.enabled),
            "maskAimed": self.p.tools.mask_targeted && l.mask.is_some(), "box": [r.x0, r.y0, r.width(), r.height()],
            "maskDensity": l.mask.as_ref().map(|m| (m.density * 100.0).round()), "maskFeather": l.mask.as_ref().map(|m| m.feather),
            "locks": { "transparency": l.locks.transparency, "pixels": l.locks.pixels, "position": l.locks.position }, "paint": filled(l),
            "adjustment": more.get("adjustment"), "filterLayer": more.get("filterLayer"), "filters": more.get("smartFilters"), "source": source(l), "text": more.get("text"), "effects": effects, "advanced": looks::advanced(l),
        })
    }

    /// What is selected on the active vector layer, else what the next shape will look like.
    fn about_art(&mut self) -> Value {
        let Some(st) = self.v.s.active() else { return Value::Null };
        let (doc, ids, key) = (st.doc.clone(), st.selection.objects.clone(), st.selection.key);
        let points = st.selection.anchors.values().map(|a| a.len()).sum::<usize>();
        let paints = self.v.s.execute("paint.proxies", &json!({})).unwrap_or(Value::Null);
        let first = ids.first().and_then(|id| doc.node(*id));
        let mut out = json!({ "count": ids.len(), "fill": ink(paints.get("fill")), "stroke": ink(paints.get("stroke")) });
        for (key, of) in [("gradient", "fill"), ("lineGradient", "stroke")] {
            out[key] = paints.get(of).filter(|p| p["type"] == "gradient").map_or(Value::Null, |p| {
                let g = &p["gradient"];
                let stops: Vec<Value> = g["stops"].as_array().into_iter().flatten().map(|s| json!([s["offset"], ink(Some(&json!({ "type": "solid", "color": s["color"] }))), s["opacity"]])).collect();
                json!({ "kind": g["kind"].as_str().unwrap_or("").to_lowercase(), "angle": p["angle"], "stops": stops, "method": word(&g["method"]), "spread": word(&g["spread"]), "repeats": g["repeats"], "dither": g["dither"] })
            });
        }
        // (the stroke an edit goes to: a group's is that of what is in it; with nothing chosen, the next object's)
        if let Some(s) = self.v.s.shown_stroke() {
            let mixed = self.v.s.stroke_mixed();
            let lower = |d: &dyn std::fmt::Debug| format!("{d:?}").to_lowercase();
            out["line"] = json!({
                "width": s.width, "cap": lower(&s.cap), "join": lower(&s.join), "miter": s.miter_limit, "align": lower(&s.align),
                "dash": s.dash.is_some(), "dashes": s.dash.as_ref().map(|d| &d.pattern), "dashOffset": s.dash.as_ref().map(|d| d.offset), "dashFit": s.dash.as_ref().is_some_and(|d| d.align_corners),
                "start": s.start_arrow.as_ref().map(|a| format!("{a:?}")), "end": s.end_arrow.as_ref().map(|a| format!("{a:?}")), "arrowScale": [s.arrow_scale.0, s.arrow_scale.1], "tip": lower(&s.arrow_align),
                "brush": s.brush, "overprint": s.overprint, "gradientMode": lower(&s.gradient_mode), "widthPoints": s.profile.is_some(),
                "mixed": { "weight": mixed.weight, "cap": mixed.cap, "join": mixed.join, "miter": mixed.miter_limit, "align": mixed.align, "dash": mixed.dash }, "canAlign": ids.is_empty() || mixed.can_align,
            });
            out["line"]["profile"] = self.v.s.execute("stroke.widthProfile.list", &json!({})).map_or(Value::Null, |v| v["current"].clone());
        }
        out["fillOverprint"] = json!(first.and_then(|n| n.appearance.fill()).is_some_and(|f| f.overprint));
        let Some(n) = first else { return out };
        let place = self.v.place();
        out["kind"] = json!(n.display_name());
        out["group"] = json!(n.children().is_some());
        out["pattern"] = paints.get("fill").filter(|p| p["type"] == "pattern").map_or(Value::Null, |p| json!(p["pattern"].as_str().or(p["pattern"]["name"].as_str()).or(p["name"].as_str())));
        out["opacity"] = json!((n.opacity * 100.0).round());
        if let vectorcraft_doc::NodeKind::Path { live: Some(live), .. } = &n.kind {
            out["live"] = shade_office_bridge::serde_json::to_value(live).unwrap_or(Value::Null);
        }
        if let vectorcraft_doc::NodeKind::Text(t) = &n.kind {
            let to_json = |v: shade_office_bridge::serde_json::Result<Value>| v.unwrap_or(Value::Null);
            let marked = self.v.marked().filter(|m| m.0 == n.id);
            let from = marked.map_or(0, |m| m.1);
            // the letters that are marked, else the first ones, and the paragraph they are in
            let (mut run, mut line, mut past) = (None, 0, 0);
            for r in &t.runs {
                line += r.text.bytes().take(from.saturating_sub(past)).filter(|b| *b == b'\n').count();
                past += r.text.len();
                if run.is_none() && past > from {
                    run = Some(r);
                }
            }
            out["text"] = to_json(shade_office_bridge::serde_json::to_value(run.or(t.runs.last()).map(|r| &r.style)));
            out["para"] = to_json(shade_office_bridge::serde_json::to_value(t.paras.get(line).unwrap_or(&t.para)));
            out["type"] = json!({
                "id": n.id, "vertical": t.vertical, "marked": marked.map(|m| [m.1, m.2]), "length": past, "dynamic": t.dynamic_text, "hangs": t.optical_margin, "fractional": t.fractional_widths, "edges": format!("{:?}", t.anti_alias).to_lowercase(),
                "on": match &t.kind { vectorcraft_doc::TextKind::Point => "point", vectorcraft_doc::TextKind::Area { .. } => "area", vectorcraft_doc::TextKind::OnPath { .. } => "path" },
                "area": t.area, "effect": t.path_effect, "align": t.path_align, "spacing": t.path_spacing,
                "start": if let vectorcraft_doc::TextKind::OnPath { start, .. } = &t.kind { *start } else { 0.0 },
            });
        }
        out["stack"] = n
            .appearance
            .items
            .iter()
            .map(|i| {
                let v = shade_office_bridge::serde_json::to_value(i).unwrap_or(Value::Null);
                let blend = format!("{:?}", i.blend());
                json!({ "kind": i.kind_name(), "color": ink(v.get("paint")), "width": v["width"], "opacity": v["opacity"].as_f64().map(|o| (o * 100.0).round()), "visible": v["visible"], "blend": blend[..1].to_lowercase() + &blend[1..], "fx": i.effects().iter().map(|e| &e.id).collect::<Vec<_>>() })
            })
            .collect();
        // the row that edits go to, and how many are painted under what a group, type or an image holds
        out["row"] = json!(self.v.s.appearance_item());
        let holds = n.children().is_some() || matches!(n.kind, vectorcraft_doc::NodeKind::Text(_) | vectorcraft_doc::NodeKind::Image(_));
        out["contents"] = if holds { json!(n.appearance.contents_at()) } else { Value::Null };
        out["blend"] = json!(n.blend);
        out["mixing"] = json!({ "isolate": n.isolate, "knockout": format!("{:?}", n.knockout).to_lowercase(), "mask": n.extras().mask.as_ref().map(|m| json!({ "clip": m.clip, "invert": m.invert, "disabled": m.disabled, "linked": m.linked })) });
        out["id"] = json!(n.id);
        out["key"] = json!(key);
        out["wrap"] = n.extras().wrap.map_or(Value::Null, |w| json!({ "offset": w.offset, "invert": w.invert }));
        out["points"] = json!(points);
        // (as its appearance keeps them: the first is done first)
        out["fx"] = shade_office_bridge::serde_json::to_value(&n.appearance.effects).unwrap_or(Value::Null);
        if let Some(b) = self.v.s.shown_box(&ids) {
            let at = place * b.corners()[0];
            out["box"] = json!([at.x, at.y, b.rect.width(), b.rect.height()]);
            // (where a freeform gradient's points are said: in the drawing's own numbers)
            for (key, stroke) in [("gradient", false), ("lineGradient", true)] {
                if out[key]["kind"] != "freeform" {
                    continue;
                }
                let mut free = self.v.s.execute("paint.freeform.get", &json!({ "stroke": stroke })).unwrap_or(Value::Null);
                for p in free["points"].as_array_mut().into_iter().flatten() {
                    let c = |i: usize| p["color"][i].as_f64().unwrap_or(0.0) as f32;
                    p["color"] = json!(hex([c(0), c(1), c(2), 1.0]));
                }
                out[key]["frame"] = json!([b.rect.x0, b.rect.y0, b.rect.width(), b.rect.height()]);
                out[key]["free"] = free;
            }
            out["angle"] = json!(b.angle);
        }
        out
    }
}

impl App for Studio {
    const NAME: &'static str = "studio";
    const EXT: &'static str = "pcraft";

    fn new() -> Self {
        let mut s = Studio {
            p: Session::new(),
            v: Vectors::new(),
            canvas: Canvas::default(),
            writer: PcraftWriter::new(),
            path: None,
            title: String::new(),
            adopted: false,
            tool: "move".into(),
            opts: HashMap::new(),
            drag: None,
            trial: None,
            trying: String::new(),
            light: false,
            solo: false,
            tried: vec![],
            source: None,
            began: [0.0; 2],
            ruler: None,
            offset: None,
            snapped: [None, None],
            near: vec![],
            aids: aids::Aids::default(),
            snaps: vec![],
            note: None,
            hold: aids::Hold::Free,
            key: None,
            tap: None,
            before: None,
            unwritten: None,
            cursor: "arrow",
            says: None,
            shown: 0,
            drawn: 0,
            hurt: None,
            all: true,
            slow: None,
            fonts: None,
            copied_art: false,
            small: looks::Small::default(),
            looking: more::Looking::default(),
            corner: [0; 2],
            corners: vec![],
            stood: None,
            aside: None,
            moved: None,
        };
        s.p.tools.background = [1.0; 4];
        s
    }

    fn ask(&mut self, what: &str, a: &Value) -> Result<Value, String> {
        let r = match self.here(a) {
            Some(a) => self.put(what, &a),
            None => self.put(what, a),
        };
        self.placed();
        r.map_err(|e| e.0)
    }

    fn state(&mut self) -> Map<String, Value> {
        let mut m = self.settled();
        let tool = self.tool.clone();
        let options = self.options().clone();
        m.insert("tool".into(), json!({ "name": tool, "options": options }));
        m.insert("cursor".into(), json!(self.cursor));
        m.insert("inside".into(), if self.p.active().is_some() { self.within() } else { Value::Null });
        m.insert("typing".into(), json!(self.p.active().is_some() && self.v.s.tool_wants_text()));
        m.insert("says".into(), json!(self.says));
        let busy = matches!(tool.as_str(), "move" | "node") || self.theirs().is_some();
        let points = matches!(tool.as_str(), "node" | "addpoint" | "droppoint" | "turnpoint" | "bend" | "pickpoints" | "joinends" | "mesh");
        let together = self.together();
        let marks = if together { self.layer_marks() } else if self.p.active().is_some() && busy { self.v.marks(points) } else { self.board_marks() };
        let frame = if self.tool == "board" { self.board_frame() } else if together || self.v.layer().is_none() { self.frame() } else { None };
        m.insert("together".into(), if together { json!({ "count": self.p.active().map_or(0, |d| d.selected_layers().len()), "key": self.key_layer().map(|k| k.0) }) } else { Value::Null });
        // (all that is drawn over the picture; the UI's C++ reads this part as it is)
        m.insert("window".into(), json!({ "marks": marks, "frame": frame, "sketch": self.sketch() }));
        m
    }

    fn stamp(&mut self, w: &Want) -> Option<u64> {
        self.p.active()?;
        match w.key.split(':').next().unwrap_or("") {
            "canvas" | "whole" | "second" => Some(hash((w.arg.to_string(), self.shown, self.corner))),
            "before" => Some(hash(w.arg.to_string())),
            "veil" => Some(hash((w.arg.to_string(), self.revision(), self.shown, self.corner))),
            "ants" => {
                let s = self.p.active()?.doc.selection.as_ref().map(|s| s.generation());
                Some(hash((w.arg.to_string(), s, self.corner)))
            }
            // (not while something is being drawn or tried: they wait until it is done)
            "tip" => Some(hash(w.arg.to_string())),
            "kit" => Some(hash((w.arg.to_string(), &self.title))),
            "glimpse" => Some(hash((w.arg.to_string(), self.small.at(self.revision(), self.drag.is_some() || self.trial.is_some() || self.light)))),
            "thumb" if self.thumb_fill(w).is_some() => match &self.thumb_fill(w)?.content {
                LayerContent::Fill(f) => Some(hash((w.arg.to_string(), looks::fill(f).to_string()))),
                _ => None,
            },
            "thumb" => {
                let (s, _) = self.thumb(w)?;
                Some(hash((w.arg.to_string(), s.generation())))
            }
            _ => None,
        }
    }

    fn draw(&mut self, wants: &[&Want]) -> Vec<Option<Picture>> {
        wants
            .iter()
            .map(|w| match w.key.split(':').next().unwrap_or("") {
                "canvas" => {
                    let v = self.view(&w.arg)?;
                    self.v.zoom(v.scale / w.arg.get("ratio").and_then(Value::as_f64).unwrap_or(1.0));
                    self.draw_canvas(&v)
                }
                "ants" => {
                    let v = self.view(&w.arg)?;
                    let px = view::ants(&self.p.active()?.doc, &v);
                    Some(px.map_or(Picture { w: 1, h: 1, rgba: vec![0; 4] }, |rgba| Picture { w: v.w as u32, h: v.h as u32, rgba }))
                }
                "veil" => {
                    let v = self.view(&w.arg)?;
                    let px = view::veil(&self.p.active()?.doc, &v);
                    Some(px.map_or(Picture { w: 1, h: 1, rgba: vec![0; 4] }, |rgba| Picture { w: v.w as u32, h: v.h as u32, rgba }))
                }
                name @ ("whole" | "second" | "before") => self.draw_other(name, &self.view(&w.arg)?),
                "tip" => looks::tip(&w.arg),
                "kit" => self.v.sample(&w.arg),
                "glimpse" => self.small.draw(&self.p.active()?.doc, w),
                _ => self.draw_thumb(w),
            })
            .collect()
    }

    fn create(&mut self, a: &Value) -> Result<Value, String> {
        let name = text(a, "name").map(str::trim).filter(|n| !n.is_empty()).unwrap_or("Untitled").to_string();
        let boards = a.get("artboards").and_then(Value::as_i64).unwrap_or(0).clamp(0, 100);
        let make = || -> Result<Document, Fail> {
            let mut s = Session::new();
            let side = |k: &str| (num(a, k).round() as i64).clamp(1, 30000);
            let paper = text(a, "background").unwrap_or("white");
            s.execute("file.new", json!({ "width": side("width"), "height": side("height"), "resolution": num(a, "dpi").max(1.0), "background": paper, "name": name,
                "mode": text(a, "mode").unwrap_or("rgb"), "depth": a.get("depth").and_then(Value::as_u64).unwrap_or(8), "artboard": boards > 0 }))?;
            // the others in rows, as many across as down
            // (wide enough for their names when all are in view)
            let gap = (side("width").max(side("height")) / 16).max(i64::from(boards::GAP));
            let across = (boards as f64).sqrt().ceil().max(1.0) as i64;
            for i in 1..boards {
                let at = [(i % across) * (side("width") + gap), (i / across) * (side("height") + gap)];
                s.execute("layer.new.artboard", json!({ "exactFit": true, "background": paper, "rect": [at[0], at[1], side("width"), side("height")] }))?;
            }
            if let Some(first) = s.active().and_then(|d| d.doc.artboards().iter().min_by_key(|b| (b.2.rect.y0, b.2.rect.x0)).map(|b| b.0)) {
                s.execute("layer.select", json!({ "layer": first.0 }))?;
            }
            Ok((*s.active().ok_or("no document")?.doc).clone())
        };
        make().and_then(|d| self.take(d, None, name.clone())).map_err(|e| e.0)?;
        Ok(Value::Null)
    }

    fn open(&mut self, path: &str, _: &Value) -> Result<Value, String> {
        let warnings = self.read(path).map_err(|e| e.0)?;
        Ok(json!({ "warnings": warnings }))
    }

    fn save(&mut self, path: Option<&str>, _: &Value) -> Result<Value, String> {
        let to = path.map(str::to_string).or_else(|| self.path.clone()).ok_or("The document has not been saved yet")?;
        let mut go = || -> Result<Vec<String>, Fail> {
            self.finish()?;
            // what was opened of a layer goes back into it first
            while self.deep() {
                self.rise(true)?;
            }
            let mut warnings = vec![];
            match ending(&to).as_str() {
                "pcraft" => self.write_native(Path::new(&to))?,
                end @ ("psd" | "psb") => {
                    let doc = self.outer().ok_or("No document is open")?;
                    let got = photocraft_io::export(&doc, end, &photocraft_io::ExportOptions::default())?;
                    photocraft_format::atomic_write(Path::new(&to), &got.bytes)?;
                    warnings = got.warnings;
                }
                _ => return Err("Only .pcraft and .psd files preserve layers. Use Export for other formats.".into()),
            }
            self.p.saved_to(to.clone());
            (self.title, self.path, self.adopted) = (file_name(&to), Some(to.clone()), false);
            self.slow = None;
            Ok(warnings)
        };
        go().map(|w| json!({ "warnings": w })).map_err(|e| e.0)
    }

    fn copy_to(&mut self, path: &Path) -> Result<(), String> {
        let doc = self.outer().ok_or("No document is open")?;
        let bytes = photocraft_format::save_to_bytes(&doc, &SaveOptions::default()).map_err(|e| e.to_string())?;
        std::fs::write(path, bytes).map_err(|e| e.to_string())
    }

    fn copier(&mut self) -> Option<shade_office_bridge::Copier> {
        let doc = self.outer()?;
        Some(Box::new(move |path| {
            let bytes = photocraft_format::save_to_bytes(&doc, &SaveOptions::default()).map_err(|e| e.to_string())?;
            std::fs::write(path, bytes).map_err(|e| e.to_string())
        }))
    }

    fn urgent(&self, key: &str) -> bool {
        key.starts_with("canvas") || key.starts_with("veil") || key.starts_with("ants")
    }

    fn adopt(&mut self, path: Option<&str>, title: &str) {
        (self.path, self.title, self.adopted) = (path.map(str::to_string), title.to_string(), true);
        self.slow = None;
    }

    fn path(&self) -> Option<String> {
        self.path.clone()
    }

    fn title(&self) -> String {
        self.title.clone()
    }

    fn dirty(&self) -> bool {
        self.light || (self.adopted && !self.p.documents().is_empty()) || self.p.documents().iter().any(|d| d.is_dirty())
    }

    fn rev(&self) -> u64 {
        self.revision()
    }
}

/// A smart object around `file`, placed so that its corner lies at `at`.
pub(crate) fn wrap(file: Vec<u8>, m: [f64; 6]) -> SmartObject {
    SmartObject::new(SmartSource::Embedded { file_name: "Vector.svg".into(), bytes: Arc::new(file) }, photocraft_geom::Affine { m }, None)
}

#[cfg(test)]
mod tests;
