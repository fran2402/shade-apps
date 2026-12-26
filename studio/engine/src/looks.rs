//! What an effect is set to, and what an adjustment or a filter would do to this very picture.

use std::sync::Arc;

use photocraft_doc::effects::{BevelStyle, Effect, FxPaint, StrokePosition};
use photocraft_doc::{Document, Layer, LayerContent};
use photocraft_engine::Session;
use photocraft_geom::{Rect, Size};
use photocraft_color::PixelFormat;
use photocraft_raster::Surface;
use shade_office_bridge::serde_json::{Value, json, to_value};
use shade_office_bridge::{Picture, Want, num, text};

use crate::{Fail, Studio, hex};

fn ink(c: &photocraft_color::Color) -> String {
    let [r, g, b] = c.to_rgb();
    hex([r, g, b, 1.0])
}

fn paint(p: &FxPaint) -> Value {
    match p {
        FxPaint::Color(c) => json!(ink(c)),
        _ => Value::Null,
    }
}

/// Blending Options: what `layer.layerStyle.blendingOptions` sets, as it is now.
pub fn advanced(l: &Layer) -> Value {
    let a = &l.advanced;
    let blends: Vec<Value> = (0..4).map(|i| json!(l.blend_if.get(i).map(|r| r.to_bytes()))).collect();
    json!({
        "knockout": a.knockout.name(), "blendInteriorEffectsAsGroup": a.blend_interior, "blendClippedLayersAsGroup": a.blend_clipped,
        "transparencyShapesLayer": a.transparency_shapes, "layerMaskHidesEffects": a.layer_mask_hides_effects, "vectorMaskHidesEffects": a.vector_mask_hides_effects,
        "blendIf": blends,
    })
}

/// The values of an effect that have a control, as `layer.layerStyle.*` takes them.
pub fn effect(e: &Effect) -> Value {
    let whole = |v: f32| (v * 100.0).round();
    match e {
        Effect::DropShadow(s) => json!({ "color": ink(&s.color), "opacity": whole(s.common.opacity), "angle": s.angle, "distance": s.distance, "spread": whole(s.spread), "size": s.size }),
        Effect::InnerShadow(s) => json!({ "color": ink(&s.color), "opacity": whole(s.common.opacity), "angle": s.angle, "distance": s.distance, "choke": whole(s.spread), "size": s.size }),
        Effect::OuterGlow(g) => json!({ "color": paint(&g.paint), "opacity": whole(g.common.opacity), "spread": whole(g.spread), "size": g.size }),
        Effect::InnerGlow(g) => json!({ "color": paint(&g.paint), "opacity": whole(g.common.opacity), "choke": whole(g.spread), "size": g.size }),
        Effect::Stroke(s) => {
            let side = match s.position {
                StrokePosition::Outside => "outside",
                StrokePosition::Inside => "inside",
                StrokePosition::Center => "center",
            };
            json!({ "color": paint(&s.paint), "opacity": whole(s.common.opacity), "size": s.size, "position": side })
        }
        Effect::ColorOverlay { common, color } => json!({ "color": ink(color), "opacity": whole(common.opacity) }),
        Effect::GradientOverlay { common, gradient: g, .. } => json!({
            "opacity": whole(common.opacity), "from": g.stops.first().map(|s| ink(&s.1)), "to": g.stops.last().map(|s| ink(&s.1)), "style": format!("{:?}", g.style).to_lowercase(),
            "angle": g.angle, "scale": whole(g.scale), "reverse": g.reverse,
        }),
        Effect::Satin(s) => json!({ "color": ink(&s.color), "opacity": whole(s.common.opacity), "angle": s.angle, "distance": s.distance, "size": s.size }),
        Effect::BevelEmboss(b) => {
            let style = match b.style {
                BevelStyle::OuterBevel => "outer",
                BevelStyle::Emboss => "emboss",
                BevelStyle::PillowEmboss => "pillow",
                _ => "inner",
            };
            json!({ "style": style, "depth": whole(b.depth), "size": b.size, "soften": b.soften, "angle": b.angle, "altitude": b.altitude })
        }
        Effect::PatternOverlay { common, name, id, scale, angle, .. } => json!({ "opacity": whole(common.opacity), "pattern": if id.is_empty() { name } else { id }, "scale": whole(*scale), "angle": angle }),
    }
}

impl Studio {
    /// The command that changes one effect of the active layer and leaves the others alone.
    pub fn effect(&self, a: &Value) -> Result<(&'static str, Value), Fail> {
        let d = self.p.active().ok_or("No document is open")?;
        let l = d.active_layer.and_then(|id| d.doc.layer(id)).ok_or("Select a layer first")?;
        let at = num(a, "index") as usize;
        if at >= l.effects.items.len() {
            return Err("The effect no longer exists".into());
        }
        let mut list = vec![];
        for (i, e) in l.effects.items.iter().enumerate() {
            let mine = i == at;
            if mine && shade_office_bridge::yes(a, "remove") {
                continue;
            }
            let p = if mine { a.get("params").cloned().unwrap_or_else(|| json!({})) } else { json!({}) };
            list.push(json!({ "kind": photocraft_engine::layer_style::kind_of(e), "params": p, "fx": to_value(e)? }));
        }
        Ok(("layer.layerStyle.replace", json!({ "layer": l.id.0, "effects": list })))
    }
}

/// The whole picture, small and flat, to try things on.
#[derive(Default)]
pub struct Small {
    at: u64,
    kept: Option<(u64, u32, Arc<Document>)>,
}

impl Small {
    pub fn at(&mut self, revision: u64, busy: bool) -> u64 {
        if !busy {
            self.at = revision;
        }
        self.at
    }

    pub fn draw(&mut self, doc: &Document, w: &Want) -> Option<Picture> {
        let size = num(&w.arg, "size").clamp(16.0, 256.0) as u32;
        let flat = match &self.kept {
            Some((at, s, d)) if (*at, *s) == (self.at, size) => d.clone(),
            _ => {
                let t = photocraft_compose::thumbnail(doc, size);
                let r = Rect::from_xywh(0, 0, t.width, t.height);
                let mut l = Layer::new("Small", LayerContent::Raster(Surface::from_interleaved(PixelFormat::RGBA8, r, &t.pixels)));
                l.visible = true;
                let mut d = Document::new("small", Size { width: t.width, height: t.height }, photocraft_color::ColorMode::Rgb, photocraft_color::SampleType::U8);
                d.layers.push(l);
                let d = Arc::new(d);
                self.kept = Some((self.at, size, d.clone()));
                d
            }
        };
        let mut s = Session::new();
        s.add_document((*flat).clone(), None);
        // (what can't be tried is shown as it is)
        if let Some(id) = text(&w.arg, "id") {
            let _ = s.execute(id, w.arg.get("params").cloned().unwrap_or_else(|| json!({})));
        }
        let px = photocraft_compose::render(&s.active()?.doc, flat.bounds());
        let rgba = px.px.iter().flat_map(|c| [c[0] * c[3], c[1] * c[3], c[2] * c[3], c[3]].map(|v| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8)).collect();
        Some(Picture { w: flat.size.width, h: flat.size.height, rgba })
    }
}

/// A fill layer's content, as far as it has controls.
pub fn fill(f: &photocraft_doc::Fill) -> Value {
    use photocraft_doc::Fill as F;
    match f {
        F::Solid(c) => json!({ "kind": "solid", "color": ink(c) }),
        F::Gradient { stops, angle, scale, style, reverse, .. } => json!({
            "kind": "gradient", "angle": angle, "scale": (scale * 100.0).round(), "style": format!("{style:?}").to_lowercase(), "reverse": reverse,
            "stops": stops.iter().map(|(at, c)| json!([at, ink(c)])).collect::<Vec<_>>(),
        }),
        F::Pattern { name, id, scale, angle, .. } => json!({ "kind": "pattern", "pattern": if id.is_empty() { name } else { id }, "name": name, "scale": (scale * 100.0).round(), "angle": angle }),
    }
}

/// A stroke of a brush from the list, white on nothing.
pub fn tip(a: &Value) -> Option<Picture> {
    let (w, h) = (num(a, "w").clamp(16.0, 600.0).round(), num(a, "h").clamp(8.0, 200.0).round());
    let mut s = Session::new();
    s.execute("file.new", json!({ "width": w, "height": h, "background": "transparent" })).ok()?;
    let points: Vec<Value> = (0..=40)
        .map(|i| f64::from(i) / 40.0)
        .map(|t| json!([w * (0.08 + 0.84 * t), h * (0.5 - 0.26 * (t * std::f64::consts::TAU).sin()), (t * std::f64::consts::PI).sin().max(0.1)]))
        .collect();
    s.execute("paint.stroke", json!({ "points": points, "preset": text(a, "name")?, "size": h * 0.34, "color": text(a, "color").unwrap_or("#ffffff"), "seed": 1 })).ok()?;
    let doc = s.active()?.doc.clone();
    let px = photocraft_compose::render(&doc, doc.bounds());
    let rgba = px.px.iter().flat_map(|c| [c[0] * c[3], c[1] * c[3], c[2] * c[3], c[3]].map(|v| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8)).collect();
    Some(Picture { w: doc.size.width, h: doc.size.height, rgba })
}
