//! Vector layers. In the document (PhotoCraft's) such a layer is a smart object holding an SVG file
//! with VectorCraft's own document inside: any program can draw it, and here it opens again as it
//! was. VectorCraft's session holds the art of one layer at a time, and every finished edit goes back
//! into the document as one step of its history, so there is a single undo for pixels and vectors.

use std::collections::HashMap;
use std::sync::Arc;

use craft_geom::{Affine, BezPath, Point, Rect as Box2, Shape};
use photocraft_color::PixelFormat;
use photocraft_doc::{BlendMode, Document, Layer, LayerContent, LayerId, SmartObject, SmartSource};
use photocraft_geom::{Affine as Place, Rect};
use photocraft_raster::Surface;
use shade_office_bridge::serde_json::{Value, json};
use vectorcraft_doc::{Document as Art, Node, NodeId};
use vectorcraft_engine::{Session, ViewInfo};
use vectorcraft_render::{RenderOptions, Renderer};
use vectorcraft_tools::{Cursor, Mods, Overlay, PointerEvent, ToolContext};

use crate::Fail;
use crate::tint::Tint;
use crate::view::View;

/// A layer's drawing is kept at most this far beyond the canvas, in canvas sizes.
const BEYOND: f64 = 1.0;

/// What the file in a smart object holds, once read.
struct Known {
    /// Kept, so that no other file can come to lie at its address.
    file: Arc<Vec<u8>>,
    art: Arc<Art>,
    /// Where the file's top left corner lies in the art.
    corner: Point,
}

/// The layer VectorCraft's session holds now.
struct Held {
    /// `None`: a layer still to be made, by the first thing drawn.
    layer: Option<LayerId>,
    file: Option<Arc<Vec<u8>>>,
    /// From the art to the canvas.
    place: Affine,
    /// The art as it is in the document.
    art: Arc<Art>,
    /// VectorCraft's undo steps then, and the document's revision our step left.
    steps: u64,
    left: u64,
    /// That step also made the layer.
    made: bool,
}

pub struct Vectors {
    pub s: Session,
    /// Shapes are shown as their outlines alone.
    pub outline: bool,
    known: HashMap<usize, Known>,
    held: Option<Held>,
    pen: Renderer,
    pub view: ViewInfo,
    blank: Option<((u32, u32), Arc<Art>)>,
}

pub fn kurbo(p: &Place) -> Affine {
    Affine::new(p.m)
}

fn boxed(r: Box2) -> Rect {
    Rect::new(r.x0.floor() as i32, r.y0.floor() as i32, r.x1.ceil() as i32, r.y1.ceil() as i32)
}

pub fn smart(l: &Layer) -> Option<&SmartObject> {
    match &l.content {
        LayerContent::Smart(s) => Some(s),
        _ => None,
    }
}

fn file_of(s: &SmartObject) -> Option<&Arc<Vec<u8>>> {
    match &s.source {
        SmartSource::Embedded { bytes, .. } => Some(bytes),
        SmartSource::Linked { .. } => None,
    }
}

/// A layer whose contents VectorCraft edits: an SVG file.
pub fn is_vector(l: &Layer) -> bool {
    smart(l).is_some_and(|s| s.perspective.is_none() && s.warp.is_none() && s.stack_mode.is_none() && file_of(s).is_some_and(|b| photocraft_io::svg::is_svg(b)))
}

/// A `.psd` keeps the files of its smart objects apart from the layers: give the drawings back to theirs.
pub fn unlink<'a>(layers: impl Iterator<Item = &'a mut Layer>, meta: &photocraft_doc::Metadata) {
    for l in layers {
        match &mut l.content {
            LayerContent::Group(g) => unlink(g.children.iter_mut(), meta),
            LayerContent::Smart(s) => {
                if let SmartSource::Linked { path } = &s.source
                    && let Some((file_name, bytes)) = photocraft_io::linked::embedded_payload(meta, path)
                    && photocraft_io::svg::is_svg(bytes)
                {
                    s.source = SmartSource::Embedded { file_name, bytes: Arc::new(bytes.to_vec()) };
                }
            }
            _ => {}
        }
    }
}

/// Everything the art draws, strokes and shadows included.
fn reach(art: &Art) -> Option<Box2> {
    art.layers.iter().filter_map(|l| vectorcraft_render::drawn_bounds(art, l)).reduce(|a, b| a.union(b)).filter(|r| r.is_finite())
}

/// The art as a file, and where that file's top left corner lies in it.
fn pack(art: &Art) -> Result<(Vec<u8>, Point), Fail> {
    let r = reach(art).unwrap_or(Box2::new(0.0, 0.0, 1.0, 1.0));
    let r = Box2::new(r.x0.floor(), r.y0.floor(), r.x1.ceil().max(r.x0.floor() + 1.0), r.y1.ceil().max(r.y0.floor() + 1.0));
    let mut own = art.clone();
    own.artboards.truncate(1);
    if let Some(a) = own.artboards.first_mut() {
        a.rect = r;
    }
    let native = vectorcraft_format::save_file(&own);
    let opts = vectorcraft_svg::ExportOptions { preserve_editing: true, outline_text: true, ..Default::default() };
    let out = vectorcraft_svg::export_full(&own, &opts, Some(&native));
    Ok((out.svg.into_bytes(), r.origin()))
}

/// The document inside a file of ours, else the drawing any SVG file describes.
fn unpack(file: &[u8]) -> Result<Art, Fail> {
    let text = std::str::from_utf8(file).map_err(|_| "The vector layer's contents can't be read")?;
    if let Some(e) = vectorcraft_svg::editing(text).filter(|e| e.intact) {
        use base64::Engine as _;
        let raw = base64::engine::general_purpose::STANDARD.decode(&e.data)?;
        return Ok(vectorcraft_format::load(&raw)?);
    }
    Ok(vectorcraft_svg::import(text)?)
}

/// A session of its own around `art`, to try something on.
pub fn holding(art: Arc<Art>) -> Session {
    let mut s = Session::new();
    s.add_document((*art).clone(), None);
    s
}

impl Vectors {
    pub fn new() -> Self {
        let view = ViewInfo { snap_to_glyph: false, ..ViewInfo::default() };
        let mut s = Session::new();
        s.prefs.placeholder_text = false;
        Vectors { s, outline: false, known: HashMap::new(), held: None, pen: Renderer::new(), view, blank: None }
    }

    /// Forget the document: another one was opened.
    pub fn reset(&mut self) {
        self.known.clear();
        self.held = None;
        self.blank = None;
    }

    pub fn layer(&self) -> Option<LayerId> {
        self.held.as_ref().and_then(|h| h.layer)
    }

    pub fn art(&self) -> Option<&Arc<Art>> {
        self.s.active().map(|d| &d.doc)
    }

    /// The art differs from what the document has: a drag is under way.
    pub fn ahead(&self) -> bool {
        self.held.as_ref().zip(self.art()).is_some_and(|(h, now)| !Arc::ptr_eq(&h.art, now))
    }

    pub fn place(&self) -> Affine {
        self.held.as_ref().map_or(Affine::IDENTITY, |h| h.place)
    }

    /// Canvas to art.
    pub fn inside(&self, x: f64, y: f64) -> Point {
        let a = self.place();
        if a.determinant().abs() < 1e-12 { Point::new(x, y) } else { a.inverse() * Point::new(x, y) }
    }

    pub fn zoom(&mut self, scale: f64) {
        self.view.zoom = (scale * self.place().determinant().abs().sqrt()).clamp(1e-4, 1e4);
    }

    fn read(&mut self, s: &SmartObject) -> Result<(Arc<Art>, Point, Arc<Vec<u8>>), Fail> {
        let file = file_of(s).ok_or("The embedded vector data is missing")?;
        let key = Arc::as_ptr(file) as usize;
        if !self.known.contains_key(&key) {
            let art = unpack(file)?;
            let corner = art.artboards.first().map_or(Point::ZERO, |a| a.rect.origin());
            self.known.insert(key, Known { file: file.clone(), art: Arc::new(art), corner });
        }
        let k = &self.known[&key];
        Ok((k.art.clone(), k.corner, file.clone()))
    }

    fn blank(&mut self, w: u32, h: u32) -> Result<Arc<Art>, Fail> {
        if let Some((size, art)) = &self.blank
            && *size == (w, h)
        {
            return Ok(art.clone());
        }
        let mut s = Session::new();
        s.execute("file.new", &json!({ "name": "Vector", "width": w, "height": h, "units": "Pixels" }))?;
        let art = s.active().ok_or("no vector document")?.doc.clone();
        self.blank = Some(((w, h), art.clone()));
        Ok(art)
    }

    fn load(&mut self, art: Arc<Art>) {
        if self.s.active().is_none() {
            self.s.add_document((*art).clone(), None);
            // what the first shape looks like: seen on white and on black, without an outline
            let _ = self.s.execute("paint.setFill", &json!({ "color": "#8a93a3" }));
            let _ = self.s.execute("paint.setStroke", &json!({ "none": true }));
        } else {
            self.s.replace_document(0, (*art).clone());
        }
    }

    /// Hold what the document says: `active` if that is a vector layer, else a new one to be.
    pub fn follow(&mut self, doc: &Document, active: Option<LayerId>) -> Result<(), Fail> {
        let of = active.and_then(|id| doc.layer(id)).filter(|l| is_vector(l));
        let Some((l, s)) = of.and_then(|l| Some((l, smart(l)?))) else {
            let stale = self.held.as_ref().is_none_or(|h| h.layer.is_some()) || self.s.active().is_none() || self.ahead();
            if stale {
                let art = self.blank(doc.size.width, doc.size.height)?;
                self.load(art);
                let art = self.art().ok_or("no vector document")?.clone();
                self.held = Some(Held { layer: None, file: None, place: Affine::IDENTITY, art, steps: 0, left: 0, made: false });
            }
            return Ok(());
        };
        let (art, corner, file) = self.read(s)?;
        let place = kurbo(&s.transform) * Affine::translate(-corner.to_vec2());
        if let Some(h) = &mut self.held
            && h.layer == Some(l.id)
            && h.file.as_ref().is_some_and(|f| Arc::ptr_eq(f, &file))
        {
            h.place = place;
            return Ok(());
        }
        // the same layer, but undone or redone: what was selected stays so
        let again = self.layer() == Some(l.id);
        let picked: Vec<NodeId> = if again { self.s.active().map_or(vec![], |d| d.selection.objects.clone()) } else { vec![] };
        // the art's own page is the canvas while it is worked on
        let mut own = (*art).clone();
        if let Some(a) = own.artboards.first_mut()
            && place.determinant().abs() > 1e-12
        {
            // (or its artboard)
            let r = doc.artboard_of(l.id).and_then(|b| doc.layer(b)?.artboard().map(|b| b.rect)).unwrap_or(doc.bounds());
            let canvas = Box2::new(f64::from(r.x0), f64::from(r.y0), f64::from(r.x1), f64::from(r.y1));
            a.rect = place.inverse().transform_rect_bbox(canvas);
        }
        self.load(Arc::new(own));
        let art = self.art().ok_or("no vector document")?.clone();
        self.held = Some(Held { layer: Some(l.id), file: Some(file), place, art, steps: 0, left: 0, made: false });
        if !picked.is_empty() {
            let _ = self.s.select(|d, sel| sel.set(picked.into_iter().filter(|id| d.node(*id).is_some())));
        }
        Ok(())
    }

    /// Put the art into the document if an edit is finished. Whether it did.
    pub fn settle(&mut self, p: &mut photocraft_engine::Session, above: Option<LayerId>) -> Result<bool, Fail> {
        if self.s.in_interaction() || !self.ahead() {
            return Ok(false);
        }
        let Some(st) = self.s.active() else { return Ok(false) };
        let (art, label) = (st.doc.clone(), st.history.undo.last().map_or("Vector Edit".to_string(), |e| e.label.clone()));
        let steps = st.history.undo.last().map_or(0, |e| e.serial());
        let Some(h) = &mut self.held else { return Ok(false) };
        if h.layer.is_none() && count(&art) == 0 {
            // begun and given up: no layer for it
            let was = h.art.clone();
            self.load(was);
            return Ok(false);
        }
        // Typing goes on in one step of VectorCraft's: it stays one here as well.
        let at = p.active().ok_or("No document is open")?.revision;
        if steps != 0 && h.steps == steps && h.left == at && p.undo() && h.made {
            h.layer = None;
        }
        let (file, corner) = pack(&art)?;
        let file = Arc::new(file);
        let place = h.place;
        let transform = Place { m: (place * Affine::translate(corner.to_vec2())).as_coeffs() };
        let size = p.active().ok_or("No document is open")?.doc.size;
        let format = p.active().ok_or("No document is open")?.doc.pixel_format();
        let cache = raster(&mut self.pen, &art, place, beyond(size.width, size.height), format);
        let source = SmartSource::Embedded { file_name: "Vector.svg".into(), bytes: file.clone() };
        let made = h.layer.is_none();
        let layer = h.layer;
        let name = first_name(&art);
        // named after its only object, a layer goes on being so
        let old = (count(&h.art) == 1 && count(&art) == 1).then(|| first_name(&h.art));
        let id = p.edit(&label, |doc, active| {
            let id = match layer.filter(|id| doc.layer(*id).is_some()) {
                Some(id) => id,
                None => {
                    let new = Layer::new(name.clone(), LayerContent::Smart(SmartObject::new(source.clone(), transform, None)));
                    let id = into(doc, above, new);
                    *active = Some(id);
                    id
                }
            };
            if let Some(l) = doc.layer_mut(id) {
                if old.as_deref() == Some(&*l.name) {
                    l.name = name.into();
                }
                if let LayerContent::Smart(s) = &mut l.content {
                    s.source = source;
                    s.source_size = None;
                    s.vector_preview = None;
                    s.transform = transform;
                    s.cache = Some(cache);
                    s.psd_raw = None;
                }
            }
            // filters on the layer run again over what is drawn now
            if let Some(mut l) = doc.layer(id).filter(|l| smart(l).is_some_and(|s| s.filters_enabled && !s.smart_filters.is_empty())).cloned()
                && photocraft_engine::smart_cmds::refresh_layer(doc, &mut l)?
                && let Some(old) = doc.layer_mut(id)
            {
                *old = l;
            }
            Ok(id)
        })?;
        self.known.insert(Arc::as_ptr(&file) as usize, Known { file: file.clone(), art: art.clone(), corner });
        let left = p.active().map_or(0, |d| d.revision);
        *h = Held { layer: Some(id), file: Some(file), place, art, steps, left, made: made || (h.made && h.steps == steps) };
        self.known.retain(|_, k| Arc::strong_count(&k.file) > 1);
        Ok(true)
    }

    /// The vector layers at the top of the stack that can be drawn straight onto the picture, sharp at
    /// any zoom: nothing below them or in them needs their pixels. Lowest first.
    pub fn on_top(&mut self, doc: &Document) -> Vec<LayerId> {
        let mut out = vec![];
        self.from_top(&doc.layers, &mut out);
        out.reverse();
        out
    }

    /// Whether what lies under these is still free to be drawn over by what is found next.
    fn from_top(&mut self, layers: &[Layer], out: &mut Vec<LayerId>) -> bool {
        for l in layers.iter().rev().filter(|l| l.visible) {
            if let LayerContent::Group(g) = &l.content {
                // (a clipped layer needs the pixels of the one it is clipped to)
                if !(open(l) && l.opacity * l.fill_opacity >= 1.0) {
                    return false;
                }
                // boards lie side by side: each has its own top
                if !self.from_top(&g.children, out) && g.artboard.is_none() {
                    return false;
                }
                continue;
            }
            if !self.sharp(l) {
                return false;
            }
            out.push(l.id);
        }
        true
    }

    /// Layer `l` drawn anew through `look`, as far as it lies in `part`, and all the room it takes.
    pub fn drawn(&mut self, l: &Layer, now: bool, look: Affine, part: Rect, format: PixelFormat) -> Option<(Surface, Rect)> {
        let (art, place) = if now && self.layer() == Some(l.id) {
            (self.art()?.clone(), self.place())
        } else {
            let s = smart(l)?;
            let (art, corner, _) = self.read(s).ok()?;
            (art, kurbo(&s.transform) * Affine::translate(-corner.to_vec2()))
        };
        let all = reach(&art).map_or(Rect::EMPTY, |b| boxed((look * place).transform_rect_bbox(b)));
        Some((raster(&mut self.pen, &art, look * place, part, format), all))
    }

    fn sharp(&mut self, l: &Layer) -> bool {
        smart(l).filter(|s| plain(l) && s.smart_filters.is_empty() && is_vector(l)).is_some_and(|s| self.read(s).is_ok())
    }

    /// Every vector layer that is seen, wherever it is, lowest first.
    pub fn all_seen(&mut self, doc: &Document) -> Vec<LayerId> {
        fn go(layers: &[Layer], out: &mut Vec<LayerId>) {
            for l in layers.iter().filter(|l| l.visible) {
                match &l.content {
                    LayerContent::Group(g) => go(&g.children, out),
                    _ if is_vector(l) => out.push(l.id),
                    _ => {}
                }
            }
        }
        let mut out = vec![];
        go(&doc.layers, &mut out);
        out
    }

    /// A vector layer's art, and how much larger it is on the canvas.
    pub fn art_of(&mut self, l: &Layer) -> Result<(Arc<Art>, f64), Fail> {
        if self.layer() == Some(l.id)
            && let Some(art) = self.art()
        {
            return Ok((art.clone(), self.place().determinant().abs().sqrt()));
        }
        let s = smart(l).ok_or("no shapes")?;
        let k = kurbo(&s.transform).determinant().abs().sqrt();
        Ok((self.read(s)?.0, k))
    }

    /// Draw layer `l` for `view`, premultiplied.
    pub fn draw(&mut self, l: &Layer, view: &View) -> Option<Vec<u8>> {
        let (art, place) = if self.layer() == Some(l.id) {
            (self.art()?.clone(), self.place())
        } else {
            let s = smart(l)?;
            let (art, corner, _) = self.read(s).ok()?;
            (art, kurbo(&s.transform) * Affine::translate(-corner.to_vec2()))
        };
        Some(self.paint(&art, place, view))
    }

    /// A layer of its own for `art`, placed on a canvas of this size.
    pub fn layer_from(&mut self, art: &Art, place: Affine, name: String, canvas: (u32, u32)) -> Result<Layer, Fail> {
        let (file, corner) = pack(art)?;
        let mut s = crate::wrap(file, (place * Affine::translate(corner.to_vec2())).as_coeffs());
        s.cache = Some(raster(&mut self.pen, art, place, beyond(canvas.0, canvas.1), PixelFormat::RGBA8));
        Ok(Layer::new(name, LayerContent::Smart(s)))
    }

    pub fn empty(&mut self, w: u32, h: u32) -> Result<Layer, Fail> {
        let art = self.blank(w, h)?;
        self.layer_from(&art, Affine::IDENTITY, "Shapes".into(), (w, h))
    }

    /// Every vector layer that is seen in one SVG as large as the canvas, and what is left out of it.
    pub fn drawing(&mut self, doc: &Document) -> Result<(String, Vec<String>), Fail> {
        let (mut out, mut parts, mut pixels, mut plain) = (String::new(), 0, 0, true);
        self.drawing_of(&doc.layers, &mut out, &mut parts, &mut pixels, &mut plain)?;
        if parts == 0 {
            return Err("SVG export requires a visible vector layer".into());
        }
        let mut warnings = vec![];
        if pixels > 0 {
            warnings.push(if pixels == 1 { "one layer of pixels is left out".into() } else { format!("{pixels} layers of pixels are left out") });
        }
        if !plain {
            warnings.push("layer masks and layer effects are left out".into());
        }
        let (w, h) = (doc.size.width, doc.size.height);
        Ok((format!("<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"{w}\" height=\"{h}\" viewBox=\"0 0 {w} {h}\">\n{out}</svg>\n"), warnings))
    }

    fn drawing_of(&mut self, layers: &[Layer], out: &mut String, parts: &mut u32, pixels: &mut u32, plain: &mut bool) -> Result<(), Fail> {
        for l in layers.iter().filter(|l| l.visible) {
            let mut inner = String::new();
            let before = *parts;
            if let LayerContent::Group(g) = &l.content {
                self.drawing_of(&g.children, &mut inner, parts, pixels, plain)?;
            } else if let Some(s) = smart(l).filter(|_| is_vector(l)) {
                let (art, corner, _) = self.read(s)?;
                let mut own = (*art).clone();
                let r = reach(&own).unwrap_or(Box2::new(0.0, 0.0, 1.0, 1.0)).expand();
                own.artboards.truncate(1);
                if let Some(a) = own.artboards.first_mut() {
                    a.rect = r;
                }
                let opts = vectorcraft_svg::ExportOptions { outline_text: true, styling: vectorcraft_svg::Styling::PresentationAttributes, ..Default::default() };
                let svg = vectorcraft_svg::export_full(&own, &opts, None).svg;
                *parts += 1;
                let m = (kurbo(&s.transform) * Affine::translate(r.origin() - corner)).as_coeffs().map(|v| (v * 1e6).round() / 1e6);
                let body = svg.find("<svg").map_or("", |i| &svg[i..]);
                inner = format!("<g transform=\"matrix({} {} {} {} {} {})\">{}</g>\n", m[0], m[1], m[2], m[3], m[4], m[5], own_names(body, *parts));
            } else {
                *pixels += u32::from(!matches!(l.content, LayerContent::Adjustment(_)));
                *plain &= !matches!(l.content, LayerContent::Adjustment(_));
                continue;
            }
            if *parts == before {
                continue;
            }
            *plain &= l.mask.is_none() && l.vector_mask.is_none() && l.effects.items.is_empty() && !l.clipped;
            let o = l.opacity * l.fill_opacity;
            // ("ColorDodge" is "color-dodge" there)
            let blend: String = format!("{:?}", l.blend).chars().enumerate().flat_map(|(i, c)| (c.is_uppercase() && i > 0).then_some('-').into_iter().chain(c.to_lowercase())).collect();
            let known = ["multiply", "screen", "overlay", "darken", "lighten", "color-dodge", "color-burn", "hard-light", "soft-light", "difference", "exclusion", "hue", "saturation", "color", "luminosity"];
            let style = if known.contains(&&*blend) { format!(" style=\"mix-blend-mode:{blend}\"") } else { String::new() };
            if o < 0.999 || !style.is_empty() {
                out.push_str(&format!("<g opacity=\"{}\"{style}>\n{inner}</g>\n", (o * 1000.0).round() / 1000.0));
            } else {
                out.push_str(&inner);
            }
        }
        Ok(())
    }

    /// One thing of the libraries, small: a style on a square, a brush along a wave, a symbol, a pattern,
    /// an effect on a star. `lib`: which library it is in; without one it is the drawing's own.
    pub fn sample(&mut self, a: &Value) -> Option<shade_office_bridge::Picture> {
        let str = |k: &str| a.get(k).and_then(Value::as_str);
        let (kind, name) = (str("kind")?, str("name")?);
        let size = |k: &str| a.get(k).and_then(Value::as_f64).unwrap_or(64.0).clamp(16.0, 400.0).round();
        let (w, h) = (size("w"), size("h"));
        let mut s = Session::new();
        s.prefs.placeholder_text = false;
        match (str("lib"), self.art()) {
            (None, Some(own)) if kind != "fx" => {
                let mut own = (**own).clone();
                let tops: Vec<NodeId> = own.layers.iter().map(|l| l.id).collect();
                for id in tops {
                    if let Ok(c) = own.children_mut(Some(id)) {
                        c.clear();
                    }
                }
                s.add_document(own, None);
            }
            _ => {
                s.execute("file.new", &json!({ "name": "Sample", "width": 200, "height": 200, "units": "Pixels" })).ok()?;
            }
        }
        let _ = s.execute("select.none", &json!({}));
        if let Some(lib) = str("lib") {
            let add = match kind {
                "style" => "graphicStyle.addFromLibrary",
                "brush" => "brush.addFromLibrary",
                "symbol" => "symbol.addFromLibrary",
                _ => "swatch.library.add",
            };
            s.execute(add, &json!({ "library": lib, "name": name, "names": [name] })).ok()?;
            tinted(&mut s, kind, a, name, name);
        }
        let ink = json!({ "color": str("ink").unwrap_or("#d7dae0") });
        match kind {
            "style" => {
                s.execute("shape.rectangle", &json!({ "x": 40, "y": 40, "width": 60, "height": 60, "radius": 8 })).ok()?;
                s.execute("graphicStyle.apply", &json!({ "name": name })).ok()?;
            }
            "brush" => {
                let len = 90.0 * w / h.max(1.0);
                s.execute("path.create", &json!({ "d": format!("M 20 100 C {} 40 {} 160 {} 100", 20.0 + len / 3.0, 20.0 + len * 2.0 / 3.0, 20.0 + len) })).ok()?;
                let _ = s.execute("paint.setFill", &json!({ "none": true }));
                let _ = s.execute("paint.setStroke", &ink);
                s.execute("brush.apply", &json!({ "name": name })).ok()?;
            }
            "symbol" => {
                s.execute("symbol.place", &json!({ "name": name, "x": 100, "y": 100 })).ok()?;
            }
            "pattern" => {
                s.execute("shape.rectangle", &json!({ "x": 20, "y": 20, "width": 120, "height": 120.0 * h / w })).ok()?;
                let _ = s.execute("paint.setStroke", &json!({ "none": true }));
                s.execute("paint.setFill", &json!({ "pattern": name })).or_else(|_| s.execute("paint.setFill", &json!({ "swatch": name }))).ok()?;
            }
            _ => {
                s.execute("shape.star", &json!({ "cx": 100, "cy": 100, "radius1": 40, "radius2": 22 })).ok()?;
                let _ = s.execute("paint.setFill", &json!({ "color": str("accent").unwrap_or("#61afef") }));
                let _ = s.execute("paint.setStroke", &json!({ "none": true }));
                s.execute("effect.apply", &json!({ "effect": name, "params": a.get("params") })).ok()?;
            }
        }
        let art = s.active()?.doc.clone();
        let r = reach(&art)?;
        let k = ((w - 4.0) / r.width().max(1.0)).min((h - 4.0) / r.height().max(1.0));
        let look = Affine::translate((w / 2.0, h / 2.0)) * Affine::scale(k) * Affine::translate(-r.center().to_vec2());
        let got = self.pen.render(&art, w as u32, h as u32, look, &options());
        Some(shade_office_bridge::Picture { w: w as u32, h: h as u32, rgba: got.pixels.clone() })
    }

    /// Something of a library, into the drawing and used there: `{kind, lib, name, tint}`.
    pub fn take_from(&mut self, a: &Value) -> Result<(), Fail> {
        let get = |k: &str| a.get(k).and_then(Value::as_str).ok_or(format!("{k} is missing"));
        let (kind, name) = (get("kind")?, get("name")?);
        let (base, list) = match kind {
            "style" => ("graphicStyle", "styles"),
            "brush" => ("brush", "brushes"),
            "symbol" => ("symbol", "symbols"),
            _ => return Err("Not a library".into()),
        };
        let names = |s: &mut Session| -> Result<Vec<String>, Fail> {
            let l = s.execute(&format!("{base}.list"), &json!({}))?;
            Ok(l[list].as_array().into_iter().flatten().filter_map(|x| x["name"].as_str().map(str::to_string)).collect())
        };
        let had = names(&mut self.s)?;
        // (in the theme's colors it is another thing than the library's own, so it has another name)
        let themed = a.get("tint").and_then(Tint::of).map(|_| format!("{name} (Theme)"));
        let there = themed.clone().filter(|t| had.contains(t));
        if there.is_none() {
            self.s.execute(&format!("{base}.addFromLibrary"), &json!({ "library": get("lib")?, "name": name }))?;
        }
        // (one that was there as the library has it is used; a new one may have got another name)
        let new = names(&mut self.s)?.into_iter().find(|n| !had.contains(n));
        let name = match (there, themed) {
            (Some(there), _) => there,
            (None, None) => new.unwrap_or_else(|| name.to_string()),
            (None, Some(to)) => {
                let own = match new {
                    Some(n) => n,
                    None => self.s.execute(&format!("{base}.duplicate"), &json!({ "name": name }))?["name"].as_str().ok_or("Nothing was copied")?.to_string(),
                };
                tinted(&mut self.s, kind, a, &own, &to);
                to
            }
        };
        let (id, p) = match kind {
            "symbol" if a.get("place").and_then(Value::as_bool) == Some(false) => ("symbol.setCurrent", json!({ "name": name })),
            "symbol" => ("symbol.place", json!({ "name": name })),
            _ => (if kind == "style" { "graphicStyle.apply" } else { "brush.apply" }, json!({ "name": name })),
        };
        self.s.execute(id, &p)?;
        Ok(())
    }

    /// What is being drawn before its layer exists.
    pub fn draw_new(&mut self, view: &View) -> Option<Vec<u8>> {
        let h = self.held.as_ref().filter(|h| h.layer.is_none())?;
        let place = h.place;
        if !self.ahead() {
            return None;
        }
        let art = self.art()?.clone();
        Some(self.paint(&art, place, view))
    }

    fn paint(&mut self, art: &Art, place: Affine, v: &View) -> Vec<u8> {
        let look = Affine::scale(v.scale) * Affine::translate((-v.x, -v.y)) * place;
        self.pen.render(art, v.w as u32, v.h as u32, look, &drawn_as(self.outline)).pixels
    }

    /// The held art as the document's pixels, for a layer that others blend with.
    pub fn pixels(&mut self, doc: &Document, part: Rect) -> Option<(LayerId, Surface)> {
        let id = self.layer()?;
        let (art, place) = (self.art()?.clone(), self.place());
        Some((id, raster(&mut self.pen, &art, place, part, doc.pixel_format())))
    }

    /// The text being written, and which of its bytes are marked.
    pub fn marked(&self) -> Option<(NodeId, usize, usize)> {
        if !self.s.tool_has_text_selection() {
            return None;
        }
        let o = self.s.tool_options();
        let at = |k: &str| o.get(k).and_then(Value::as_u64).map(|n| n as usize);
        Some((NodeId(o.get("editing")?.as_u64()?), at("start")?, at("end")?))
    }

    pub fn picked(&self) -> Vec<NodeId> {
        self.s.active().map_or(vec![], |d| d.selection.objects.clone())
    }

    /// Choose these shapes, as far as they are there.
    pub fn pick(&mut self, ids: &[NodeId]) {
        if !ids.is_empty() && ids.iter().any(|id| self.s.active().is_some_and(|d| d.doc.node(*id).is_some())) {
            let _ = self.s.select(|d, sel| sel.set(ids.iter().copied().filter(|id| d.node(*id).is_some())));
        }
    }

    /// Whether text is the topmost thing of layer `l` at a place of the canvas.
    pub fn writes_at(&mut self, l: &Layer, x: f64, y: f64) -> bool {
        let found = if self.layer() == Some(l.id) {
            self.art().cloned().map(|art| (art, self.place()))
        } else {
            smart(l).and_then(|s| self.read(s).ok().map(|(art, corner, _)| (art, kurbo(&s.transform) * Affine::translate(-corner.to_vec2()))))
        };
        let Some((art, place)) = found.filter(|f| f.1.determinant().abs() > 1e-12) else { return false };
        let opt = vectorcraft_doc::hit::HitOptions { tol: 4.0 / self.view.zoom.max(1e-9), area_type_interior: true, ..Default::default() };
        vectorcraft_doc::hit::hit_test(&art, place.inverse() * Point::new(x, y), opt).and_then(|h| art.node(h.leaf)).is_some_and(|n| matches!(n.kind, vectorcraft_doc::NodeKind::Text(_)))
    }

    /// Whether a press here is the tool's to take: a handle, or art it has selected.
    pub fn grabs(&mut self, x: f64, y: f64) -> bool {
        let at = self.inside(x, y);
        self.s.active().is_some_and(|d| !d.selection.is_empty()) && !matches!(self.s.cursor(at, Mods::default(), self.view), Cursor::Arrow | Cursor::ArrowHollow)
    }

    pub fn pointer(&mut self, ev: &PointerEvent) -> Result<Vec<vectorcraft_engine::UiRequest>, Fail> {
        let r = self.s.pointer(ev, self.view)?;
        self.s.finish_tool_edit()?;
        Ok(r)
    }

    /// Everything drawn over the art for the tool in hand, in canvas coordinates.
    pub fn marks(&mut self, points: bool) -> Value {
        let place = self.place();
        let at = |p: Point| {
            let p = place * p;
            json!([p.x, p.y])
        };
        let line = |b: &BezPath| (place * b.clone()).to_svg();
        let mut lines = vec![];
        let mut dots = vec![];
        let mut notes = vec![];
        let mut fills = vec![];
        let mut gaps = vec![];
        let (smart, widgets) = self.widgets(points);
        // (a smart guide's marks have a color of their own)
        let tint = |c: [u8; 3]| if c == smart { "guide" } else { "handle" };
        for o in self.s.overlays(self.view) {
            match o {
                Overlay::GridSnapGuide { a, b, .. } => lines.push(json!({ "d": line(&craft_geom::Line::new(a, b).to_path(0.1)), "kind": "guide" })),
                Overlay::ValueBox { cells, to, .. } => notes.push(json!({ "at": at(to), "text": cells.iter().map(|c| format!("{}: {}", c.name, c.text)).collect::<Vec<_>>().join("\n") })),
                Overlay::Marquee(r) | Overlay::SelectionMarquee { rect: r, .. } => fills.push(json!({ "d": line(&r.to_path(0.1)), "kind": "marquee" })),
                Overlay::Path { path, dashed, color, .. } => lines.push(json!({ "d": line(&path), "dash": dashed, "kind": if color == smart { "guide" } else { "" } })),
                Overlay::SharedPath { path, dash, .. } => lines.push(json!({ "d": line(&path), "dash": dash.is_some() })),
                Overlay::Band { path, width, .. } => lines.push(json!({ "d": line(&path), "wide": width })),
                Overlay::Outlines { paths, .. } => lines.extend(paths.iter().map(|p| json!({ "d": line(p) }))),
                Overlay::Line { a, b, dashed, color } => lines.push(json!({ "d": line(&craft_geom::Line::new(a, b).to_path(0.1)), "dash": dashed, "kind": tint(color) })),
                Overlay::TextCaret { a, b, .. } => lines.push(json!({ "d": line(&craft_geom::Line::new(a, b).to_path(0.1)), "kind": "caret" })),
                Overlay::Anchor { p, filled, .. } | Overlay::CurvePoint { p, filled, .. } => dots.push(json!({ "at": at(p), "on": filled })),
                Overlay::Handle { p, .. } => dots.push(json!({ "at": at(p), "round": true, "on": true })),
                Overlay::GridLine { a, b, color: [r, g, b_, _] } => {
                    lines.push(json!({ "d": line(&craft_geom::Line::new(a, b).to_path(0.1)), "kind": "net", "color": format!("#{r:02x}{g:02x}{b_:02x}") }));
                }
                Overlay::Swatch { p, color: [r, g, b, _], selected } => {
                    dots.push(json!({ "at": at(p), "round": true, "on": selected, "color": format!("#{r:02x}{g:02x}{b:02x}") }));
                }
                Overlay::Label { p, text, color } => notes.push(json!({ "at": at(p), "text": text, "kind": tint(color) })),
                Overlay::Measure { p, text } => notes.push(json!({ "at": at(p), "text": text })),
                Overlay::Distance { a, b, text, .. } => gaps.push(json!({ "a": at(a), "b": at(b), "text": text })),
                Overlay::Highlight { quad, .. } | Overlay::TextSelection { quad } => {
                    let mut b = BezPath::new();
                    b.move_to(quad[0]);
                    quad[1..].iter().for_each(|p| b.line_to(*p));
                    b.close_path();
                    fills.push(json!({ "d": line(&b), "kind": "text" }));
                }
                _ => {}
            }
        }
        let mut frame = Value::Null;
        if let Some(st) = self.s.active() {
            let sel = st.selection.clone();
            let doc = st.doc.clone();
            for id in &sel.objects {
                let Some(n) = doc.node(*id) else { continue };
                leaves(n, &mut |n| {
                    let Some(path) = n.path_data() else { return };
                    lines.push(json!({ "d": line(&path.to_bezpath()), "kind": if sel.key == Some(*id) { "key" } else { "picked" } }));
                    if !points {
                        return;
                    }
                    let some = sel.anchors.get(&n.id);
                    for (si, ai, a) in path.anchors() {
                        let on = some.is_some_and(|s| s.iter().any(|r| (r.0, r.1) == (si, ai)));
                        dots.push(json!({ "at": at(a.p), "on": on }));
                        for h in [a.h_in, a.h_out] {
                            if on && h.distance(a.p) > 1e-6 {
                                lines.push(json!({ "d": line(&craft_geom::Line::new(a.p, h).to_path(0.1)), "kind": "handle" }));
                                dots.push(json!({ "at": at(h), "round": true, "on": true }));
                            }
                        }
                    }
                });
            }
            if !points && !sel.objects.is_empty() {
                let b = self.s.with_tool_context(self.view, |cx: &ToolContext| vectorcraft_tools::select::selection_box(cx));
                if let Some(b) = b {
                    frame = b.corners().iter().map(|p| at(*p)).collect();
                }
            }
        }
        let widgets: Vec<_> = widgets.into_iter().map(|(p, form, on)| json!({ "at": at(p), "form": form, "on": on })).collect();
        json!({ "lines": lines, "dots": dots, "notes": notes, "fills": fills, "frame": frame, "gaps": gaps, "widgets": widgets })
    }

    /// The handles shapes have of their own: for round corners, for a pie's ends, for how many sides
    /// there are, and for what kind of type it is; and the color of smart guides.
    fn widgets(&mut self, points: bool) -> ([u8; 3], Vec<(Point, &'static str, bool)>) {
        use vectorcraft_tools::{corners::CornerWidgets, pie::PieWidget, sidewidget::SideWidget, typewidget::TypeWidget};
        let tool = self.s.tool_id();
        let (move_, shapes) = (tool == "selection", vectorcraft_tools::shape::shows_shape_widgets(tool));
        self.s.with_tool_context(self.view, |cx: &ToolContext| {
            let mut out = vec![];
            if move_ || shapes || (points && tool == "directSelection") {
                out.extend(CornerWidgets::for_tool(cx, points).iter().flat_map(|w| w.visible_on().map(|(_, p, on)| (p, "corner", on)).collect::<Vec<_>>()));
            }
            if move_ || shapes {
                out.extend(PieWidget::for_tool(cx).into_iter().map(|w| (w.at, "pie", false)));
                out.extend(SideWidget::for_tool(cx).map(|(w, _)| (w.at, "sides", false)));
            }
            if move_ {
                out.extend(TypeWidget::for_tool(cx).map(|w| (w.at, "type", w.area)));
            }
            (cx.smart_guide_color, out)
        })
    }

    /// The frame around what is selected, on the canvas.
    pub fn frame(&mut self) -> Option<[f64; 4]> {
        let place = self.place();
        let b = self.s.with_tool_context(self.view, |cx: &ToolContext| vectorcraft_tools::select::selection_box(cx))?;
        let c = b.corners().map(|p| place * p);
        let of = |f: fn(f64, f64) -> f64, v: fn(&Point) -> f64| c.iter().map(v).reduce(f).unwrap_or(0.0);
        Some([of(f64::min, |p| p.x), of(f64::min, |p| p.y), of(f64::max, |p| p.x), of(f64::max, |p| p.y)])
    }

    /// The objects of the held layer, topmost first, for the layers list.
    pub fn objects(&self) -> Vec<Value> {
        let Some(st) = self.s.active().filter(|_| self.layer().is_some()) else { return vec![] };
        let mut out = vec![];
        fn walk(n: &Node, deep: usize, sel: &vectorcraft_doc::Selection, out: &mut Vec<Value>) {
            // a long drawing is not a list to read
            if out.len() >= 200 {
                return;
            }
            let top = n.is_layer();
            if !top {
                let kids = n.children().is_some_and(|c| !c.is_empty());
                out.push(json!({ "id": n.id.0, "name": n.display_name(), "deep": deep, "group": kids, "on": sel.objects.contains(&n.id), "visible": n.visible, "locked": n.locked }));
            }
            for c in n.children().into_iter().flatten().rev() {
                walk(c, if top { deep } else { deep + 1 }, sel, out);
            }
        }
        for l in st.doc.layers.iter().rev() {
            walk(l, 0, &st.selection, &mut out);
        }
        out
    }
}

/// The names inside an SVG made its own, so that several can stand in one file.
fn own_names(svg: &str, n: u32) -> String {
    [" id=\"", "url(#", "href=\"#"].iter().fold(svg.to_string(), |s, k| s.replace(k, &format!("{k}l{n}-")))
}

/// What the renderer leaves out: pages, guides, templates.
fn options() -> RenderOptions {
    drawn_as(false)
}

fn drawn_as(outline: bool) -> RenderOptions {
    RenderOptions { outline, skip_templates: true, hide_guides: true, dim_templates: false, highlight_substituted_fonts: false, ..RenderOptions::default() }
}

pub fn beyond(w: u32, h: u32) -> Rect {
    let (x, y) = ((f64::from(w) * BEYOND) as i32, (f64::from(h) * BEYOND) as i32);
    Rect::new(-x, -y, w as i32 + x, h as i32 + y)
}

/// The art's pixels on the canvas, as far as `part`.
fn raster(pen: &mut Renderer, art: &Art, place: Affine, part: Rect, format: PixelFormat) -> Surface {
    let r = reach(art).map_or(Rect::EMPTY, |b| boxed(place.transform_rect_bbox(b)).inflate(1).intersect(&part));
    if r.is_empty() {
        return Surface::new(format);
    }
    let look = Affine::translate((-f64::from(r.x0), -f64::from(r.y0))) * place;
    let got = pen.render(art, r.width(), r.height(), look, &options());
    let s = Surface::from_interleaved(PixelFormat::RGBA8, r, &got.to_straight());
    if format == PixelFormat::RGBA8 { s } else { s.convert(format) }
}

/// Drawn from its shapes at any size. (A filter on it works on pixels.)
pub fn redrawn(l: &Layer) -> bool {
    is_vector(l) && smart(l).is_some_and(|s| s.smart_filters.is_empty())
}

/// Nothing below it or in it needs its pixels.
fn plain(l: &Layer) -> bool {
    l.blend == BlendMode::Normal && open(l)
}

/// A group like this changes nothing about what is in it.
fn open(l: &Layer) -> bool {
    matches!(l.blend, BlendMode::Normal | BlendMode::PassThrough)
        && !l.clipped
        && l.mask.is_none()
        && l.vector_mask.is_none()
        && l.effects.items.is_empty()
        && l.excluded_channels == 0
        && l.blend_if.is_default()
        && l.advanced.is_default()
}

/// Above the layer in hand; in it, if it is a board.
pub fn into(doc: &mut Document, above: Option<LayerId>, new: Layer) -> LayerId {
    if let Some(LayerContent::Group(g)) = above.and_then(|a| doc.layer_mut(a)).map(|l| &mut l.content)
        && g.artboard.is_some()
    {
        let id = new.id;
        g.children.push(new);
        return id;
    }
    doc.insert_above(above, new)
}

pub fn every(art: &Art, f: &mut dyn FnMut(&Node)) {
    for l in art.layers.iter() {
        l.children().into_iter().flatten().for_each(|n| leaves(n, f));
    }
}

fn leaves<'a>(n: &'a Node, f: &mut dyn FnMut(&'a Node)) {
    match n.children() {
        Some(c) => c.iter().for_each(|c| leaves(c, f)),
        None => f(n),
    }
}

/// The art without these objects, and the art of only them.
pub fn layer_with(art: &Art, ids: &[NodeId]) -> Option<(Art, Art)> {
    let (mut left, mut moved) = (art.clone(), art.clone());
    let layers: Vec<NodeId> = art.layers.iter().map(|l| l.id).collect();
    for l in layers {
        left.children_mut(Some(l)).ok()?.retain(|n| !ids.contains(&n.id));
        moved.children_mut(Some(l)).ok()?.retain(|n| ids.contains(&n.id));
    }
    // (objects inside groups stay with their group)
    (count(&moved) == ids.len()).then_some((left, moved))
}

/// A new layer is called after the first thing drawn on it.
fn count(art: &Art) -> usize {
    art.layers.iter().filter_map(|l| l.children()).map(|c| c.len()).sum()
}

fn first_name(art: &Art) -> String {
    let first = art.layers.iter().rev().find_map(|l| l.children().and_then(|c| c.last()));
    let name = first.map_or(String::new(), |n| n.display_name());
    let name = name.trim_matches(['<', '>']);
    if name.is_empty() { "Vector".into() } else { name.chars().take(40).collect() }
}

/// The one vector layer in sight, if there is just one.
pub fn only(layers: &[Layer]) -> Option<LayerId> {
    fn all(layers: &[Layer], out: &mut Vec<LayerId>) {
        for l in layers.iter().filter(|l| l.visible) {
            if is_vector(l) {
                out.push(l.id);
            }
            all(l.children().unwrap_or_default(), out);
        }
    }
    let mut found = vec![];
    all(layers, &mut found);
    if let [id] = found[..] { Some(id) } else { None }
}

/// The document's thing of this name, in the colors of `a.tint` and called `to`.
fn tinted(s: &mut Session, kind: &str, a: &Value, name: &str, to: &str) {
    let (Some(t), Some(d)) = (a.get("tint").and_then(Tint::of), s.active_mut()) else { return };
    let art = Arc::make_mut(&mut d.doc);
    macro_rules! over {
        ($list:expr) => {
            for x in $list.iter_mut().filter(|x| x.name == name) {
                if let Ok(mut v) = shade_office_bridge::serde_json::to_value(&*x) {
                    t.over(&mut v);
                    if let Ok(new) = shade_office_bridge::serde_json::from_value(v) {
                        *x = new;
                        x.name = to.into();
                    }
                }
            }
        };
    }
    match kind {
        "style" => over!(art.graphic_styles),
        "symbol" => over!(art.symbols),
        // (VectorCraft keeps these as they are written)
        "brush" => art.unknown.get_mut("brushes").and_then(Value::as_array_mut).into_iter().flatten().filter(|b| b["name"] == name).for_each(|b| {
            t.over(b);
            b["name"] = json!(to);
        }),
        _ => {}
    }
}
