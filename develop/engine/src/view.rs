//! Places on the drawn picture ↔ places in the photo. The window only ever speaks of the picture it shows (0 … 1
//! across and down it, cropped, turned and flipped as it is); masks, spots and pickers are kept in the photo's own.

use lightcraft_develop::{DevelopSettings, MaskShape};
use lightcraft_pipeline::geometry::Frame;
use lightcraft_geom::Point;
use serde_json::{Map, Value, json};

/// The picture is mapped as if it were this many pixels each way: only ratios come out.
const N: usize = 1 << 16;

pub struct View {
    frame: Frame,
}

fn pair(v: &Value) -> Option<Point> {
    let p = Point::new(v.get(0)?.as_f64()?, v.get(1)?.as_f64()?);
    (p.x.is_finite() && p.y.is_finite()).then_some(p)
}
fn list(p: Point) -> Value {
    json!([p.x, p.y])
}

impl View {
    pub fn new(frame: Frame) -> View {
        View { frame }
    }

    /// The photo's long edge, in widths of the picture: what brush and spot sizes are measured by.
    pub fn per_long(&self) -> f64 {
        self.frame.px_per_long(N) / N as f64
    }

    /// Spots and red eyes: on the corrected photo.
    fn norm(&self, p: Point) -> Point {
        self.frame.out_to_norm(N, N).apply(Point::new(p.x * N as f64, p.y * N as f64))
    }
    fn from_norm(&self, p: Point) -> Point {
        let q = self.frame.norm_to_out(N, N).apply(p);
        Point::new(q.x / N as f64, q.y / N as f64)
    }
    /// Masks and pickers: on the photo as shot, before the lens and perspective corrections.
    fn photo(&self, p: Point, on_photo: bool) -> Point {
        self.frame.for_mask(on_photo).norm_to_mask(self.norm(p))
    }
    fn from_photo(&self, p: Point, on_photo: bool) -> Point {
        self.from_norm(self.frame.for_mask(on_photo).mask_to_norm(p))
    }

    /// An ellipse's long axis from its centre and the axis' tip on the picture: its length (of the long edge), its angle.
    fn axis(&self, center: Point, tip: Point) -> (f64, f64) {
        let (c, t) = (self.frame.norm_to_long(center), self.frame.norm_to_long(tip));
        let (dx, dy) = (t.x - c.x, t.y - c.y);
        (dx.hypot(dy).max(0.004), dy.atan2(dx).to_degrees())
    }

    /// A command's parameters, its places on the picture turned into the photo's.
    pub fn to_photo(&self, command: &str, params: &mut Value, s: &DevelopSettings) {
        let Some(p) = params.as_object_mut() else { return };
        if command.starts_with("spot.") || command.starts_with("redeye.") {
            self.spot_params(p, s);
        } else if command.starts_with("crop.") {
            self.crop_params(p, s);
        } else if command.starts_with("mask.") || matches!(command, "develop.wbPick" | "develop.targeted" | "develop.mixerNeutralPick" | "develop.negativePick" | "pointColor.pick") {
            let on_photo = |p: &Map<String, Value>| {
                p.get("id").and_then(Value::as_u64).and_then(|id| s.masks.iter().find(|m| u64::from(m.id) == id)).is_none_or(|m| m.on_photo)
            };
            let on = on_photo(p);
            if let (Some(x), Some(y)) = (p.get("x").and_then(Value::as_f64), p.get("y").and_then(Value::as_f64)) {
                let q = self.photo(Point::new(x, y), on);
                p.insert("x".into(), json!(q.x));
                p.insert("y".into(), json!(q.y));
            }
            for k in ["start", "end", "center", "tip"] {
                if let Some(q) = p.get(k).and_then(pair) {
                    p.insert(k.into(), list(self.photo(q, on)));
                }
            }
            if let (Some(c), Some(t)) = (p.get("center").and_then(pair), p.remove("tip").as_ref().and_then(pair)) {
                let (rx, angle) = self.axis(c, t);
                p.insert("rx".into(), json!(rx));
                p.insert("angle".into(), json!(angle));
            }
            if let Some(a) = p.get("points").and_then(Value::as_array) {
                let turned: Vec<Value> = a.iter().filter_map(pair).map(|q| list(self.photo(q, on))).collect();
                p.insert("points".into(), json!(turned));
            }
        }
    }

    fn spot_params(&self, p: &mut Map<String, Value>, s: &DevelopSettings) {
        if let Some(a) = p.get("points").and_then(Value::as_array) {
            let turned: Vec<Value> = a.iter().filter_map(pair).map(|q| list(self.norm(q))).collect();
            p.insert("points".into(), json!(turned));
        }
        if let Some(q) = p.get("center").and_then(pair) {
            p.insert("center".into(), list(self.norm(q)));
        }
        // where the spot, or what it copies, is to be: the engine wants how far that is
        let at = p.get("index").and_then(Value::as_u64).and_then(|i| s.spots.get(i as usize)).and_then(|s| s.points.first().copied());
        if let Some(at) = at {
            for (from, to) in [("moveTo", "move"), ("sourceTo", "source")] {
                if let Some(q) = p.remove(from).as_ref().and_then(pair) {
                    let q = self.norm(q);
                    p.insert(to.into(), json!([q.x - at.x, q.y - at.y]));
                }
            }
        }
    }

    /// The crop is drawn on the flipped photo but kept on the unflipped one.
    fn crop_params(&self, p: &mut Map<String, Value>, s: &DevelopSettings) {
        let (h, v) = (s.crop.flip_h, s.crop.flip_v);
        for k in ["from", "to"] {
            if let Some(q) = p.get(k).and_then(pair) {
                p.insert(k.into(), json!([if h { 1.0 - q.x } else { q.x }, if v { 1.0 - q.y } else { q.y }]));
            }
        }
        for k in ["start", "rect"] {
            let r: Option<Vec<f64>> = p.get(k).and_then(Value::as_array).map(|a| a.iter().filter_map(Value::as_f64).collect());
            if let Some([x0, y0, x1, y1]) = r.as_deref() {
                p.insert(k.into(), json!(mirrored([*x0, *y0, *x1, *y1], h, v)));
            }
        }
        if h != v && let Some(a) = p.get("angle").and_then(Value::as_f64) {
            p.insert("angle".into(), json!(-a));
        }
        if let Some(name) = p.get("handle").and_then(Value::as_str) {
            let mut name = name.to_string();
            let swap = |n: &str, a: &str, b: &str| if n.contains(a) { n.replace(a, b) } else { n.replace(b, a) };
            if h {
                name = if name == "left" || name == "right" { swap(&name, "left", "right") } else { swap(&name, "Left", "Right") };
            }
            if v {
                name = swap(&name, "top", "bottom");
            }
            p.insert("handle".into(), json!(name));
        }
    }

    pub fn crop(&self, s: &DevelopSettings) -> Value {
        let g = &s.crop.geometry;
        let (h, v) = (s.crop.flip_h, s.crop.flip_v);
        json!({
            "rect": mirrored([g.rect.x0, g.rect.y0, g.rect.x1, g.rect.y1], h, v),
            "angle": if h != v { -g.angle } else { g.angle },
            "locked": s.crop.aspect.is_some(),
            "aspect": s.crop.aspect.map(|(w, h)| [w, h]),
            "touched": !g.is_identity(),
            // of the whole photo, turned as it stands
            "width": self.frame.ow, "height": self.frame.oh,
        })
    }

    pub fn masks(&self, s: &DevelopSettings) -> Value {
        let l = self.frame.ow.max(self.frame.oh);
        let masks = s.masks.iter().map(|m| {
            let place = |p: Point| list(self.from_photo(p, m.on_photo));
            let parts = m.components.iter().map(|c| {
                let mut o = json!({ "kind": kind(&c.shape), "op": c.op, "invert": c.invert, "name": c.name });
                match &c.shape {
                    MaskShape::Linear { start, end } => {
                        o["start"] = place(*start);
                        o["end"] = place(*end);
                    }
                    MaskShape::Radial { center, rx, ry, angle, feather, .. } => {
                        let (sin, cos) = angle.to_radians().sin_cos();
                        let at = |dx: f64, dy: f64| place(Point::new(center.x + dx * l / self.frame.ow, center.y + dy * l / self.frame.oh));
                        o["center"] = place(*center);
                        o["tip"] = at(rx * cos, rx * sin);
                        o["side"] = at(-ry * sin, ry * cos);
                        o["ry"] = json!(ry);
                        o["feather"] = json!(feather);
                    }
                    MaskShape::LuminanceRange { lo, hi, .. } => {
                        o["lo"] = json!(lo);
                        o["hi"] = json!(hi);
                    }
                    MaskShape::ColorRange { samples, .. } => o["samples"] = json!(samples.len()),
                    MaskShape::Brush { strokes } => o["strokes"] = json!(strokes.len()),
                    _ => {}
                }
                o
            });
            json!({ "id": m.id, "name": m.name, "visible": m.visible, "invert": m.invert, "parts": parts.collect::<Vec<_>>(),
                    "neutral": m.adjust == lightcraft_develop::LocalAdjustments::default() })
        });
        Value::Array(masks.collect())
    }

    pub fn spots(&self, s: &DevelopSettings) -> Value {
        let place = |p: Point| list(self.from_norm(p));
        let spots = s.spots.iter().map(|q| {
            let at = q.points.first().copied().unwrap_or_default();
            json!({
                "mode": q.mode,
                "points": q.points.iter().map(|p| place(*p)).collect::<Vec<_>>(),
                "source": q.source_offset.map(|o| place(Point::new(at.x + o.x, at.y + o.y))),
                "size": q.size, "feather": q.feather, "opacity": q.opacity,
            })
        });
        Value::Array(spots.collect())
    }

    pub fn red_eyes(&self, s: &DevelopSettings) -> Value {
        Value::Array(s.red_eye.iter().map(|e| json!({ "center": list(self.from_norm(e.center)), "rx": e.rx, "ry": e.ry, "pet": e.pet })).collect())
    }
}

fn kind(s: &MaskShape) -> &'static str {
    match s {
        MaskShape::Brush { .. } => "brush",
        MaskShape::Linear { .. } => "linear",
        MaskShape::Radial { .. } => "radial",
        MaskShape::ColorRange { .. } => "colorRange",
        MaskShape::LuminanceRange { .. } => "luminanceRange",
        MaskShape::DepthRange { .. } => "depthRange",
        MaskShape::Subject => "subject",
        MaskShape::Sky => "sky",
        MaskShape::Background => "background",
        MaskShape::Object { .. } => "object",
        MaskShape::Prompt { .. } => "prompt",
        MaskShape::People { .. } => "people",
        MaskShape::Landscape { .. } => "landscape",
    }
}

fn mirrored([x0, y0, x1, y1]: [f64; 4], h: bool, v: bool) -> [f64; 4] {
    let (x0, x1) = if h { (1.0 - x1, 1.0 - x0) } else { (x0, x1) };
    let (y0, y1) = if v { (1.0 - y1, 1.0 - y0) } else { (y0, y1) };
    [x0, y0, x1, y1]
}
