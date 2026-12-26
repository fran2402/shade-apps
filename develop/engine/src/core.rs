//! One photo open in LightCraft's engine, and the worker thread that keeps its picture up to date.

use std::collections::{BTreeMap, HashMap, VecDeque};
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, TryRecvError, channel};
use std::time::{Duration, Instant};

use lightcraft_develop::{DevelopSettings, MaskComponent, MaskOp, MaskShape, SettingsGroup, WbMode, controls, extract_groups};
use lightcraft_engine::Session;
use lightcraft_engine::export::{self, ExportOptions};
use lightcraft_geom::Point;
use lightcraft_pipeline::geometry::Frame;
use lightcraft_pipeline::{MaskView, Overlay, PixelWindow, Quality, StageCache};
use serde_json::{Value, json};

use crate::view::View;

/// What the window asks for.
pub enum Ask {
    /// Open the file; `edits` is where its settings are kept.
    Open { path: String, edits: PathBuf },
    /// The size, in pixels, the picture is drawn at; zoomed in, only this part of it: x, y, w, h, each 0 … 1.
    View { w: usize, h: usize, part: Option<[f64; 4]> },
    /// A control's new value. Many arrive during a drag: only the newest of each is applied.
    Set { control: String, value: f64 },
    /// A drag starts: its changes are one undo step.
    Begin { label: String },
    End,
    /// Any other engine command.
    Run { command: String, params: Value },
    /// Show the photo as it was before the edits.
    Before(bool),
    /// How the photo is shown, none of it an edit: `{ crop: the whole photo, for the crop tool; overlay; mask: which one
    /// to tint; compare: the photo before its edits besides; try: { preset, amount } or { profile } it would have }`.
    Look(Value),
    /// Small pictures of what these presets would make of the photo, drawn while there is nothing else to do. The ones
    /// asked for before are forgotten, and one that would look as it did is not sent again.
    Glimpses { presets: Vec<String>, amount: f64, edge: usize },
    /// For each of these controls a strip of the photo, `w` × `h` pixels, that shows along its length what the control
    /// makes of it from one end of its range to the other. Drawn like the glimpses, before them.
    Tracks { controls: Vec<String>, w: usize, h: usize },
    /// Keep this photo's settings, to paste on another.
    Copy,
    Paste { groups: Vec<SettingsGroup> },
    /// Each job a photo, where its edits are kept, and the file to make. Runs beside the editing.
    Export { jobs: Vec<Job>, params: Value },
    StopExport,
    Quit,
}

#[derive(Clone)]
pub struct Job {
    pub path: String,
    pub edits: PathBuf,
    pub to: String,
}

/// What the worker answers.
pub enum Tell {
    /// RGBA, 8 bits, and `{ draft, ms }`, with `histogram` for the whole photo or `part` for a part of it.
    Picture { w: usize, h: usize, rgba: Vec<[u8; 4]>, facts: Value },
    /// A preset's small picture, as asked for with [`Ask::Glimpses`]; or, as `track:<control>`, a strip for
    /// [`Ask::Tracks`].
    Glimpse { preset: String, w: usize, h: usize, rgba: Vec<[u8; 4]> },
    /// `{ values, edited, canUndo, canRedo, raw, camera … }` after every change.
    State(Value),
    Exported(Value),
    /// `{ presets, profiles, curves, controls }`: what there is to choose from. After opening, and when it changes.
    Lists(Value),
    Failed(String),
}

struct Open {
    session: Session,
    id: lightcraft_engine::catalog::PhotoId,
    edits: PathBuf,
    raw: bool,
    stages: Arc<StageCache>,
    // drafts have their own size, and so their own stages
    draft_stages: Arc<StageCache>,
    scale: f64,
    /// The look the last pictures were drawn with (see [`Ask::Look`]).
    look: Look,
    /// What the picture before the edits was last drawn for.
    compared: Option<(usize, usize, String)>,
    /// The engine's preset import turns some away; what it holds is then not all there is, and is not written back.
    presets_whole: bool,
    /// The photo without any edits.
    untouched: DevelopSettings,
    /// What each step of the history changed, with the settings it was worked out from.
    changes: Vec<(Arc<DevelopSettings>, String)>,
    /// The settings each preset's small picture was last drawn with.
    glimpsed: HashMap<String, u64>,
    glimpse_stages: Arc<StageCache>,
    near_stages: Arc<StageCache>,
    strip: Option<Strip>,
    /// Where on the photo each strip is taken from, in the photo of that size: x, y, of w, h. Kept, so that it stays.
    places: HashMap<String, [usize; 4]>,
    area: Option<Arc<Area>>,
}

/// What a mask covers, small, and where its sliders' strips are taken from.
struct Area {
    key: u64,
    w: usize,
    h: usize,
    alpha: Vec<u8>,
    /// A small mask is looked at from closer: so many times.
    closer: usize,
    /// The part of the photo, at that size, that is drawn for a strip: all of it when not closer.
    part: PixelWindow,
}
impl Area {
    /// How much of a box of the photo is under the mask, 0 … 1; the photo is `size` wide, this much larger than the area.
    fn under(&self, size: f64, [x, y, w, h]: [usize; 4]) -> f64 {
        let k = self.w as f64 / size;
        let at = |v: usize, most: usize| ((v as f64 * k) as usize).min(most - 1);
        let (mut n, mut sum) = (0.0, 0.0);
        for i in at(y, self.h)..=at(y + h - 1, self.h) {
            for j in at(x, self.w)..=at(x + w - 1, self.w) {
                sum += f64::from(self.alpha[i * self.w + j]) / 255.0;
                n += 1.0;
            }
        }
        sum / n
    }
}

/// A control's strip being drawn: the photo at a few values from end to end.
struct Strip {
    control: String,
    key: u64,
    stops: Vec<lightcraft_raster::Rgba8>,
}
/// What is seen only one to one: its strip is the photo's own pixels, at edges (true) or where it is smooth.
fn near(control: &str) -> Option<bool> {
    match control {
        "effects.texture" | "mask.texture" | "mask.sharpness" => Some(true),
        "mask.noise" => Some(false),
        c if c.starts_with("detail.sharpen") => Some(true),
        c if c.starts_with("detail.") || c.starts_with("grain.") => Some(false),
        _ => None,
    }
}
/// A control's range, and where it rests.
fn span(control: &str) -> Option<(f64, f64, f64)> {
    match control.strip_prefix("mask.") {
        None => controls::find(control).map(|c| (c.min, c.max, c.default)),
        Some("exposure") => Some((-4.0, 4.0, 0.0)),
        Some("amount") => Some((0.0, 200.0, 100.0)),
        Some("lens_blur") => Some((0.0, 100.0, 0.0)),
        Some(_) => Some((-100.0, 100.0, 0.0)),
    }
}
/// How many values a strip is drawn at; between them it is blended.
const STOPS: usize = 7;
/// The same for one drawn from the photo's own pixels, which takes longer.
const NEAR_STOPS: usize = 5;
/// The photo is drawn this many times as wide as a strip, which then shows a part of it.
const CLOSER: usize = 3;
/// A strip that differs less than this from the photo with the control at rest, of 255 on average, hardly shows what
/// the control does: any other place on the photo is better.
const VISIBLE: f64 = 6.0;

#[derive(Clone, Default)]
struct Look {
    crop: bool,
    overlay: Option<Overlay>,
    compare: bool,
    trying: Value,
}

impl Look {
    fn read(v: &Value) -> Look {
        let overlay = match v["overlay"].as_str() {
            Some("clip") => Some(Overlay::ClipWarnings),
            Some("clipShadows") => Some(Overlay::ClipShadows),
            Some("clipHighlights") => Some(Overlay::ClipHighlights),
            Some("sharpenMask") => Some(Overlay::SharpenMask),
            Some("sharpenDetail") => Some(Overlay::SharpenDetail),
            Some("gray") => Some(Overlay::Grayscale),
            Some("spots") => Some(Overlay::Spots(v["amount"].as_u64().unwrap_or(50).min(100) as u8)),
            Some("mask") => v["mask"].as_u64().and_then(|id| u16::try_from(id).ok()).map(|id| {
                let c = |i: usize, d: u64| v["color"][i].as_u64().unwrap_or(d).min(255) as u8;
                let view = v["view"].as_str().and_then(MaskView::parse).unwrap_or_default();
                Overlay::Mask { id, view, color: [c(0, 230), c(1, 60), c(2, 60)], opacity: 50 }
            }),
            _ => None,
        };
        Look { crop: v["crop"] == true, overlay, compare: v["compare"] == true, trying: v["try"].clone() }
    }
}

/// Rendered files (JPEG …) have no Kelvin: their temperature is a shift, -100 … 100, in mireds from 6500 K.
fn shift_to_kelvin(shift: f64) -> f64 {
    1e6 / (1e6 / 6500.0 - shift * 0.8)
}
fn kelvin_to_shift(kelvin: f64) -> f64 {
    ((1e6 / 6500.0 - 1e6 / kelvin) / 0.8).clamp(-100.0, 100.0)
}

/// The app's own folder: `edits` is `<folder>/edits/<photo>.json`.
fn home(edits: &Path) -> Option<&Path> {
    edits.parent()?.parent()
}
fn presets_file(edits: &Path) -> Option<PathBuf> {
    Some(home(edits)?.join("presets.lcpreset"))
}
fn versions_file(edits: &Path) -> Option<PathBuf> {
    Some(home(edits)?.join("versions").join(edits.file_name()?))
}

/// Whole or not at all: a crash while writing must not lose what was kept before.
fn write_whole(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let part = path.with_extension("part");
    std::fs::write(&part, bytes)?;
    std::fs::rename(&part, path)
}
fn read_json(path: &Path) -> Option<Value> {
    serde_json::from_slice(&std::fs::read(path).ok()?).ok()
}

/// The photo open in an engine of its own, as its edits left it.
/// With it, how it was before them: a raw starts with some noise reduction, say.
fn load(path: &str, edits: &Path, versions: bool) -> Result<(Session, lightcraft_engine::catalog::PhotoId, DevelopSettings), String> {
    let mut session = Session::new().with_fs().with_system_clock();
    let r = session.execute("library.import", &json!({ "paths": [path] })).map_err(|e| e.to_string())?;
    let id = r["imported"][0].as_u64().ok_or("unsupported or damaged file")?;
    session.execute("library.select", &json!({ "ids": [id], "active": id })).map_err(|e| e.to_string())?;
    let id = session.active().ok_or("unsupported or damaged file")?;
    let untouched = session.develop_of(id).map(|d| (*d).clone()).unwrap_or_default();
    if versions && let Some(Value::Array(kept)) = versions_file(edits).as_deref().and_then(read_json) {
        for v in kept {
            let _ = session.execute("develop.merge", &json!({ "settings": v["settings"] }));
            // (made when it was made, not now)
            let made = v["created"].as_str().unwrap_or_default().to_string();
            let clock = std::mem::replace(&mut session.clock, Box::new(move || made.clone()));
            let _ = session.execute("version.create", &json!({ "name": v["name"] }));
            session.clock = clock;
            let _ = session.execute("develop.reset", &json!({}));
        }
    }
    if let Some(kept) = read_json(edits) {
        // (edits an older version kept and this one can't read: the photo opens as it is, the file stays)
        let _ = session.execute("develop.merge", &json!({ "settings": kept, "label": "As it was left" }));
    }
    // undo starts at the photo as it was left
    let _ = session.execute("history.clear", &json!({}));
    session.undo.clear();
    session.redo.clear();
    Ok((session, id, untouched))
}

impl Open {
    fn new(path: &str, edits: PathBuf) -> Result<Self, String> {
        let (mut session, id, untouched) = load(path, &edits, true)?;
        let mut presets_whole = true;
        if let Some(file) = presets_file(&edits).filter(|f| f.exists()) {
            let r = session.execute("preset.import", &json!({ "paths": [file.to_string_lossy()] }));
            presets_whole = r.is_ok_and(|r| r["failed"].as_array().is_none_or(Vec::is_empty) && r["skipped"].as_array().is_none_or(Vec::is_empty));
        }
        let raw = session.catalog.photo(id).is_some_and(|p| p.develops_raw() && !p.relative_wb());
        Ok(Open {
            session, id, edits, raw, stages: Arc::default(), draft_stages: Arc::default(), scale: 0.7,
            look: Look::default(), compared: None, presets_whole, untouched,
            changes: Vec::new(), glimpsed: HashMap::new(), glimpse_stages: Arc::default(), near_stages: Arc::default(),
            strip: None, places: HashMap::new(), area: None,
        })
    }

    /// The picture as it is shown now: cropped, or whole in the crop tool.
    fn view(&self) -> View {
        let photo = self.session.catalog.photo(self.id);
        let (w, h) = photo.map_or((1, 1), |p| (p.width.max(1) as usize, p.height.max(1) as usize));
        View::new(Frame::with_lens(w, h, &self.settings(), !self.look.crop, photo.and_then(|p| p.embedded_lens.as_deref())))
    }

    fn lists(&mut self) -> Value {
        let mut of = |command: &str| self.session.execute(command, &json!({})).unwrap_or_default();
        let (presets, profiles, curves) = (of("presets.list"), of("profiles.list"), of("curve.presets"));
        let mut specs = serde_json::Map::new();
        for c in controls::CONTROLS {
            specs.insert(c.id.into(), json!([c.min, c.max, c.default, c.step, c.decimals]));
        }
        json!({ "presets": presets, "profiles": profiles, "curves": curves["presets"], "controls": specs })
    }

    fn settings(&self) -> Arc<DevelopSettings> {
        self.session.develop_of(self.id).unwrap_or_default()
    }

    fn set(&mut self, control: &str, value: f64) -> Result<(), String> {
        // what belongs to the chosen mask, spot or colour sample is set through its own command
        if let Some(field) = control.strip_prefix("mask.") {
            return self.run(if field == "refine" { "mask.refine" } else { "mask.adjust" },
                            if field == "refine" { json!({ "value": value }) } else { json!({ "values": { field: value } }) }).map(|_| ());
        }
        if let Some(field) = control.strip_prefix("shape.") {
            return self.shape(&json!({ field: value }));
        }
        if let Some(field) = control.strip_prefix("spot.") {
            return self.run("spot.update", json!({ field: value })).map(|_| ());
        }
        let value = if control == "wb.temp" && !self.raw { shift_to_kelvin(value) } else { value };
        self.run("develop.set", json!({ "control": control, "value": value })).map(|_| ())
    }

    /// A command of the engine's, its places on the picture; a few of our own besides.
    fn run(&mut self, command: &str, mut params: Value) -> Result<Value, String> {
        self.view().to_photo(command, &mut params, &self.settings());
        if command == "mask.shape" {
            return self.shape(&params).map(|()| Value::Null);
        }
        let r = self.session.execute(command, &params).map_err(|e| e.to_string())?;
        if command.starts_with("version.") {
            self.keep_versions()?;
        } else if command.starts_with("preset.") && command != "preset.apply" {
            self.keep_presets()?;
        }
        Ok(r)
    }

    /// Change what is given of the chosen mask's shape (its `part`th; the first): the engine only takes whole ones.
    fn shape(&mut self, p: &Value) -> Result<(), String> {
        let settings = self.settings();
        let id = p["id"].as_u64().or(self.session.active_mask.map(u64::from));
        let mask = settings.masks.iter().find(|m| Some(u64::from(m.id)) == id).ok_or("no mask selected")?;
        let n = |k: &str| p[k].as_f64();
        // (a slider names no part: the first that has what it sets)
        let has = |s: &MaskShape| match s {
            MaskShape::Radial { .. } => n("feather").is_some() || !p["center"].is_null(),
            MaskShape::LuminanceRange { .. } => n("lo").or(n("hi")).is_some(),
            MaskShape::ColorRange { .. } => n("range").is_some(),
            _ => false,
        };
        let part = p["part"].as_u64().map(|i| i as usize).or_else(|| mask.components.iter().position(|c| has(&c.shape))).unwrap_or(0);
        let mut shape = mask.components.get(part).ok_or("no such part")?.shape.clone();
        let point = |k: &str| Some(lightcraft_geom::Point::new(p[k][0].as_f64()?, p[k][1].as_f64()?));
        match &mut shape {
            MaskShape::Linear { start, end } => {
                *start = point("start").unwrap_or(*start);
                *end = point("end").unwrap_or(*end);
            }
            MaskShape::Radial { center, rx, ry, angle, feather, .. } => {
                *center = point("center").unwrap_or(*center);
                *rx = n("rx").unwrap_or(*rx);
                *ry = n("ry").unwrap_or(*ry).max(0.004);
                *angle = n("angle").unwrap_or(*angle);
                *feather = n("feather").unwrap_or(*feather);
            }
            MaskShape::LuminanceRange { lo, hi, .. } => {
                *lo = n("lo").map_or(*lo, |v| (v / 100.0).clamp(0.0, *hi));
                *hi = n("hi").map_or(*hi, |v| (v / 100.0).clamp(*lo, 1.0));
            }
            MaskShape::ColorRange { refine, .. } => *refine = n("range").unwrap_or(*refine),
            _ => return Err("this mask's shape can't be changed".into()),
        }
        let shape = serde_json::to_value(shape).map_err(|e| e.to_string())?;
        self.session.execute("mask.update", &json!({ "id": id, "component": part, "shape": shape })).map(|_| ()).map_err(|e| e.to_string())
    }

    fn keep_versions(&self) -> Result<(), String> {
        let Some(file) = versions_file(&self.edits) else { return Ok(()) };
        let versions = self.session.catalog.photo(self.id).map(|p| p.versions.clone()).unwrap_or_default();
        if versions.is_empty() {
            let _ = std::fs::remove_file(file);
            return Ok(());
        }
        let all: Vec<Value> = versions.iter().map(|v| json!({ "name": v.name, "created": v.created, "settings": *v.settings })).collect();
        write_whole(&file, json!(all).to_string().as_bytes()).map_err(|e| format!("couldn't save snapshots: {e}"))
    }

    fn keep_presets(&mut self) -> Result<(), String> {
        let Some(file) = presets_file(&self.edits) else { return Ok(()) };
        if !self.presets_whole {
            return Err(format!("couldn't save presets: some in {} can't be read and would be lost", file.display()));
        }
        if self.session.presets.iter().all(|p| p.builtin) {
            let _ = std::fs::remove_file(file);
            return Ok(());
        }
        if let Some(dir) = file.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        self.session.execute("preset.export", &json!({ "path": file.to_string_lossy() })).map(|_| ()).map_err(|e| e.to_string())
    }

    fn state(&mut self) -> Value {
        self.look_back();
        let settings = self.settings();
        let mut values = serde_json::Map::new();
        for spec in controls::CONTROLS {
            if let Some(v) = controls::get(&settings, spec.id) {
                values.insert(spec.id.into(), json!(v));
            }
        }
        let (temp, tint) = if self.raw {
            lightcraft_pipeline::local::effective_wb(&self.session.source_info(self.id), &settings)
        } else if settings.wb.mode == WbMode::AsShot {
            (0.0, 0.0)
        } else {
            (kelvin_to_shift(settings.wb.temp), settings.wb.tint)
        };
        values.insert("wb.temp".into(), json!(temp));
        values.insert("wb.tint".into(), json!(tint));
        let view = self.view();
        if let Some(m) = self.session.active_mask.and_then(|id| settings.masks.iter().find(|m| m.id == id)) {
            if let Ok(Value::Object(o)) = serde_json::to_value(m.adjust) {
                values.extend(o.into_iter().filter(|(_, v)| v.is_number()).map(|(k, v)| (format!("mask.{k}"), v)));
            }
            values.insert("mask.refine".into(), json!(m.refine));
            for c in &m.components {
                match &c.shape {
                    MaskShape::Radial { feather, .. } => drop(values.insert("shape.feather".into(), json!(feather))),
                    MaskShape::ColorRange { refine, .. } => drop(values.insert("shape.range".into(), json!(refine))),
                    MaskShape::LuminanceRange { lo, hi, .. } => {
                        values.insert("shape.lo".into(), json!(lo * 100.0));
                        values.insert("shape.hi".into(), json!(hi * 100.0));
                    }
                    _ => {}
                }
            }
        }
        for (i, c) in settings.point_colors.iter().enumerate() {
            for (k, v) in [("hueShift", c.hue_shift), ("satShift", c.sat_shift), ("lumShift", c.lum_shift), ("variance", c.variance), ("range", c.range)] {
                values.insert(format!("pointColor.{i}.{k}"), json!(v));
            }
        }
        let photo = self.session.catalog.photo(self.id);
        let shot = self.session.source_info(self.id);
        let graph = lightcraft_pipeline::curve_stage::ParametricGraph::new(&settings);
        let curve = |c: &[lightcraft_geom::Point]| c.iter().map(|p| [p.x, p.y]).collect::<Vec<_>>();
        json!({
            "values": values,
            // where a control rests on this photo, if not where it does on others
            "rest": controls::CONTROLS.iter().filter_map(|c| Some((c.id, controls::get(&self.untouched, c.id).filter(|v| *v != c.default)?)))
                .map(|(id, v)| (id.to_string(), json!(v))).collect::<serde_json::Map<_, _>>(),
            "shotTemp": shot.as_shot_temp,
            "shotTint": shot.as_shot_tint,
            "raw": self.raw,
            "edited": photo.is_some_and(|p| p.is_edited()),
            "canUndo": !self.session.undo.is_empty(),
            "canRedo": !self.session.redo.is_empty(),
            "width": photo.map_or(0, |p| p.width),
            "height": photo.map_or(0, |p| p.height),
            "perLong": view.per_long(),
            "crop": view.crop(&settings),
            "masks": view.masks(&settings),
            "mask": self.session.active_mask,
            "spots": view.spots(&settings),
            "spot": self.session.active_spot,
            "redEyes": view.red_eyes(&settings),
            "curves": { "master": curve(&settings.curve.master), "red": curve(&settings.curve.red),
                        "green": curve(&settings.curve.green), "blue": curve(&settings.curve.blue),
                        // the region sliders' curve, as it is rendered
                        "regions": (0..=64).map(|i| graph.at(f64::from(i) / 64.0)).collect::<Vec<_>>() },
            // lightness, chroma, hue of each
            "pointColors": settings.point_colors.iter().map(|c| [c.lum, c.chroma, c.hue]).collect::<Vec<_>>(),
            "options": {
                "profile": settings.profile.id,
                "bw": settings.treatment == lightcraft_develop::Treatment::Bw,
                "wb": settings.wb.mode,
                "removeCa": settings.optics.remove_ca,
                "lensProfile": settings.optics.lens_profile,
                "upright": settings.geometry.upright,
                "constrain": settings.geometry.constrain_crop,
                "vignetteStyle": settings.vignette.style,
                "lensBlur": settings.lens_blur.enabled,
                "blurShape": settings.lens_blur.shape,
                "negative": settings.negative.enabled,
                "off": settings.disabled_sections,
            },
            "history": photo.map_or(json!([]), |p| json!(p.history.iter().map(|h| &h.label).collect::<Vec<_>>())),
            "changes": self.changes.iter().map(|(_, c)| c).collect::<Vec<_>>(),
            "step": photo.and_then(|p| p.history_index()).unwrap_or(0),
            "versions": photo.map_or(json!([]), |p| json!(p.versions.iter().map(|v| json!({ "name": v.name, "created": v.created })).collect::<Vec<_>>())),
            "info": photo.map_or(json!({}), |p| json!({
                "camera": p.meta.camera, "lens": p.meta.lens, "focal": p.meta.focal_mm, "aperture": p.meta.aperture,
                "shutter": p.meta.shutter, "iso": p.meta.iso, "captured": p.captured,
                "lensData": p.embedded_lens.is_some(),
            })),
        })
    }

    /// Bring `changes` up to the history. Most calls find nothing new: a drag asks for the state many times a second.
    fn look_back(&mut self) {
        let Some(photo) = self.session.catalog.photo(self.id) else { return };
        let same = self.changes.iter().zip(&photo.history).take_while(|((s, _), h)| Arc::ptr_eq(s, &h.settings)).count();
        self.changes.truncate(same);
        for i in same..photo.history.len() {
            let h = &photo.history[i];
            let what = if i == 0 { String::new() } else { change(&photo.history[i - 1].settings, &h.settings, &h.label, self.raw) };
            self.changes.push((Arc::clone(&h.settings), what));
        }
    }

    fn small(&mut self, w: usize, h: usize, settings: &DevelopSettings) -> Option<lightcraft_raster::Rgba8> {
        let job = self.session.preview_job(self.id, w, h, true, settings)?.with_stages(Arc::clone(&self.glimpse_stages));
        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| job.run())).ok()?;
        self.session.accept(&result);
        Some(result.rendered.ok()?.image)
    }

    /// White on black, what the mask covers, in a box of `w` × `h`.
    fn covered(&mut self, id: u32, w: usize, h: usize) -> Option<lightcraft_raster::Rgba8> {
        let mut settings = (*self.settings()).clone();
        let m = settings.masks.iter_mut().find(|m| m.id == id)?;
        m.adjust = Default::default();
        let look = Overlay::Mask { id: u16::try_from(id).ok()?, view: MaskView::WhiteOnBlack, color: [255; 3], opacity: 100 };
        let job = self.session.preview_job(self.id, w, h, true, &settings)?.with_overlay(look);
        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| job.run())).ok()?;
        self.session.accept(&result);
        Some(result.rendered.ok()?.image)
    }

    /// Where on the photo the chosen mask works. None: nowhere to speak of.
    fn area(&mut self, id: u32, w: usize, h: usize) -> Option<Arc<Area>> {
        let settings = self.settings();
        let m = settings.masks.iter().find(|m| m.id == id)?;
        let mut hash = std::hash::DefaultHasher::new();
        json!([m.id, m.components, m.invert, m.refine, settings.crop, settings.orientation, settings.geometry, settings.optics, w, h]).to_string().hash(&mut hash);
        let key = hash.finish();
        if self.area.as_ref().is_none_or(|a| a.key != key) {
            // (the old places are another mask's)
            self.places.retain(|k, _| !k.starts_with("mask."));
            let seen = self.covered(id, w * CLOSER, w * CLOSER * 4)?;
            let (aw, ah) = (seen.width, seen.height);
            let all = PixelWindow { x: 0, y: 0, w: aw, h: ah };
            let mut area = Area { key, w: aw, h: ah, alpha: seen.data.iter().map(|p| p[0]).collect(), closer: 1, part: all };
            let widest = self.session.catalog.photo(self.id).map_or(aw, |p| p.width.max(p.height) as usize);
            let mut best = 0.0;
            for closer in [1, 2, 4, 8].into_iter().filter(|k| *k == 1 || aw * k <= widest) {
                let (bw, bh) = ((w / closer).min(aw), (h / closer).max(1).min(ah));
                let found = (0..=ah - bh).step_by((bh / 2).max(1)).flat_map(|y| (0..=aw - bw).step_by((bw / 8).max(1)).map(move |x| (x, y)))
                    .map(|(x, y)| (area.under(aw as f64, [x, y, bw, bh]), x, y)).max_by(|a, b| a.0.total_cmp(&b.0));
                let Some((much, x, y)) = found.filter(|f| f.0 > best + 0.05) else { continue };
                best = much;
                area.closer = closer;
                area.part = if closer == 1 { all } else {
                    // that box with some room around it, to choose from
                    let (pw, ph) = ((w * 3 / 2).min(aw * closer), (h * 5).min(ah * closer));
                    let put = |mid: usize, size: usize, full: usize| mid.saturating_sub(size / 2).min(full - size);
                    PixelWindow { x: put((x + bw / 2) * closer, pw, aw * closer), y: put((y + bh / 2) * closer, ph, ah * closer), w: pw, h: ph }
                };
                if best > 0.85 {
                    break;
                }
            }
            if best < 0.1 {
                area.alpha.clear();
            }
            self.area = Some(Arc::new(area));
        }
        self.area.clone().filter(|a| !a.alpha.is_empty())
    }

    /// `w` × `h` of the photo's own pixels, one to one, where there are edges to see or where it is smooth.
    fn near(&mut self, w: usize, h: usize, edges: bool, area: Option<&Area>, settings: &DevelopSettings) -> Option<lightcraft_raster::Rgba8> {
        let photo = self.session.catalog.photo(self.id)?;
        let frame = Frame::with_lens(photo.width.max(1) as usize, photo.height.max(1) as usize, settings, true, photo.embedded_lens.as_deref());
        let (fw, fh) = { let (w, h) = frame.native_size(); frame.fit(w.round() as usize, h.round() as usize) };
        if fw < w || fh < h {
            return None;
        }
        let place = match (area.is_some(), edges) { (false, true) => "near:edges", (false, false) => "near:smooth", (true, true) => "mask.near:edges", (true, false) => "mask.near:smooth" };
        let kept = self.places.get(place).filter(|p| p[2..] == [fw, fh]).map(|p| (p[0], p[1]));
        let (x, y) = match kept {
            Some(at) => at,
            None => {
                let over = self.small(1200, 1200, settings)?;
                let k = fw as f64 / over.width as f64;
                let (cw, ch) = (((w as f64 / k) as usize).max(4), ((h as f64 / k) as usize).max(3));
                let light = |x: usize, y: usize| {
                    let p = over.data[y * over.width + x];
                    f64::from(p[0]) * 0.2126 + f64::from(p[1]) * 0.7152 + f64::from(p[2]) * 0.0722
                };
                let worth = |x: usize, y: usize| {
                    let (mut n, mut steps, mut lost) = (0.0, 0.0, 0.0);
                    let mut half = [0.0; 2];
                    for py in y..y + ch - 1 {
                        for px in x..x + cw - 1 {
                            let l = light(px, py);
                            half[usize::from(px >= x + cw / 2)] += l;
                            // (fine structure, not one hard edge)
                            steps += (light(px + 1, py) - l).abs().min(24.0) + (light(px, py + 1) - l).abs().min(24.0);
                            lost += f64::from(u8::from(!(20.0..225.0).contains(&l)));
                            n += 1.0;
                        }
                    }
                    // (neither blown out nor black: nothing is to be seen there)
                    let off = ((half[0] + half[1]) / n - 115.0).abs() + 60.0 * lost / n + (half[0] - half[1]).abs() / n;
                    let outside = area.map_or(0.0, |a| 1.0 - a.under(over.width as f64, [x, y, cw, ch]));
                    (if edges { steps / n - 0.4 * off } else { -4.0 * steps / n - off }) - 1000.0 * outside
                };
                let (x, y) = (0..over.height.saturating_sub(ch)).step_by(ch).flat_map(|y| (0..over.width.saturating_sub(cw)).step_by((cw / 2).max(1)).map(move |x| (x, y)))
                    .map(|(x, y)| (worth(x, y), (x, y))).max_by(|a, b| a.0.total_cmp(&b.0)).map_or((0, 0), |(_, at)| at);
                let at = (((x as f64 * k) as usize).min(fw - w), ((y as f64 * k) as usize).min(fh - h));
                self.places.insert(place.into(), [at.0, at.1, fw, fh]);
                at
            }
        };
        self.part(fw, fh, PixelWindow { x, y, w, h }, settings)
    }

    /// A part of the photo as it is when `fw` × `fh` large.
    fn part(&mut self, fw: usize, fh: usize, part: PixelWindow, settings: &DevelopSettings) -> Option<lightcraft_raster::Rgba8> {
        let mut job = self.session.region_job(self.id, fw, fh, part, true)?;
        job.key ^= settings.hash64().rotate_left(7);
        job.settings = Arc::new(settings.clone());
        (job.cache, job.view_cache, job.stages) = (None, None, Some(Arc::clone(&self.near_stages)));
        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| job.run())).ok()?;
        self.session.accept(&result);
        Some(result.rendered.ok()?.image)
    }

    /// One more picture for the strip of `control`. True: it is done with, and told of if there is something new to tell.
    fn track(&mut self, control: &str, w: usize, h: usize, tell: &mut impl FnMut(Tell)) -> bool {
        let name = format!("track:{control}");
        // two that aren't sliders: what a mask covers, and the photo without the overlay on it
        let masked = control.strip_prefix("mask:").map(|id| id.parse::<u32>().unwrap_or(u32::MAX));
        if masked.is_some() || control == "photo" {
            let key = self.settings().hash64() ^ 1;
            if self.glimpsed.get(&name) != Some(&key) {
                let image = match masked {
                    Some(id) => self.covered(id, 120, 120),
                    None => self.small(320, 320, &self.settings()),
                };
                if let Some(image) = image {
                    self.glimpsed.insert(name.clone(), key);
                    tell(Tell::Glimpse { preset: name, w: image.width, h: image.height, rgba: image.data });
                }
            }
            return true;
        }
        let Some((min, max, rest)) = span(control) else { return true };
        let mut now = (*self.settings()).clone();
        // a mask's sliders: what they do under it, seen there, in full strength up to its edge
        let mask = self.session.active_mask.filter(|_| control.starts_with("mask."));
        let area = mask.and_then(|id| self.area(id, w, h));
        if let Some(m) = mask.and_then(|id| now.masks.iter_mut().find(|m| m.id == id)) {
            let shape = MaskShape::Radial { center: Point::new(0.5, 0.5), rx: 50.0, ry: 50.0, angle: 0.0, feather: 0.0, invert: false };
            m.components = vec![MaskComponent { name: None, op: MaskOp::Add, invert: false, shape }];
            (m.visible, m.invert, m.refine) = (true, false, 0.0);
        }
        let with = |v: f64| {
            let mut s = now.clone();
            match control.strip_prefix("mask.") {
                None => drop(controls::set(&mut s, control, v)),
                Some(field) => {
                    let m = s.masks.iter_mut().find(|m| Some(m.id) == mask)?;
                    let mut all = serde_json::to_value(m.adjust).ok()?;
                    all[field] = json!(v);
                    m.adjust = serde_json::from_value(all).ok()?;
                }
            }
            Some(s)
        };
        let near = near(control);
        let stops = if near.is_some() { NEAR_STOPS } else { STOPS };
        let stop = |i: usize| with(min + (max - min) * i as f64 / (stops - 1) as f64);
        // (the same wherever the control itself stands)
        let Some(first) = stop(0) else { return true };
        let key = first.hash64() ^ (w << 16 | h) as u64 ^ area.as_ref().map_or(0, |a| a.key);
        if self.glimpsed.get(&name) == Some(&key) {
            return true;
        }
        let mut strip = self.strip.take().filter(|s| s.control == control && s.key == key)
            .unwrap_or_else(|| Strip { control: control.into(), key, stops: Vec::new() });
        let rest = controls::get(&self.untouched, control).unwrap_or(rest);
        let mut draw = |s: &DevelopSettings| match near {
            Some(edges) => self.near(w, h, edges, area.as_deref(), s),
            None if area.as_ref().is_some_and(|a| a.closer > 1) => area.as_ref().and_then(|a| self.part(a.w * a.closer, a.h * a.closer, a.part, s)),
            None => self.small(w * CLOSER, w * CLOSER * 4, s),
        };
        if strip.stops.len() < stops {
            let Some(image) = stop(strip.stops.len()).and_then(|s| draw(&s)) else { return true };
            strip.stops.push(image);
            self.strip = Some(strip);
            return false;
        }
        let Some(rest) = with(rest).and_then(|s| draw(&s)) else { return true };
        let (iw, ih) = (rest.width, rest.height);
        if iw < w || ih < h || strip.stops.iter().any(|s| (s.width, s.height) != (iw, ih)) {
            return true;
        }
        // the photo at (x, y), as the value that belongs to this place along the strip leaves it
        let made = |along: usize, x: usize, y: usize| -> [u8; 4] {
            let p = along as f64 / (w - 1) as f64 * (stops - 1) as f64;
            let at = (p as usize).min(stops - 2);
            let (a, b, k) = (strip.stops[at].data[y * iw + x], strip.stops[at + 1].data[y * iw + x], p - at as f64);
            std::array::from_fn(|c| (f64::from(a[c]) * (1.0 - k) + f64::from(b[c]) * k).round() as u8)
        };
        // how much of what the control does is to be seen from there
        let seen = |x: usize, y: usize| {
            let (mut n, mut sum) = (0.0, 0.0);
            for dy in (0..h).step_by(3) {
                for dx in (0..w).step_by(3) {
                    let (a, b) = (made(dx, x + dx, y + dy), rest.data[(y + dy) * iw + x + dx]);
                    let by: [f64; 3] = std::array::from_fn(|c| f64::from(a[c]) - f64::from(b[c]));
                    let light = by[0] * 0.2126 + by[1] * 0.7152 + by[2] * 0.0722;
                    // (a colour that changes shows more than the same step in light)
                    sum += light.abs() + 2.0 * by.iter().map(|d| (d - light).abs()).sum::<f64>() / 3.0;
                    n += 1.0;
                }
            }
            sum / n
        };
        // how unlike the photo itself is along it, the control at rest: what changes should be the control's doing
        let uneven = |x: usize, y: usize| {
            const PARTS: usize = 4;
            let mean: [[f64; 3]; PARTS] = std::array::from_fn(|i| {
                let (mut n, mut sum) = (0.0, [0.0; 3]);
                for dy in (0..h).step_by(3) {
                    for dx in (i * w / PARTS..(i + 1) * w / PARTS).step_by(3) {
                        let px = rest.data[(y + dy) * iw + x + dx];
                        (0..3).for_each(|c| sum[c] += f64::from(px[c]));
                        n += 1.0;
                    }
                }
                sum.map(|s| s / n)
            });
            let apart = |a: [f64; 3], b: [f64; 3]| (0..3).map(|c| (a[c] - b[c]).abs()).sum::<f64>() / 3.0;
            mean.iter().flat_map(|a| mean.iter().map(move |b| apart(*a, *b))).fold(0.0, f64::max)
        };
        // how far from the middle the light there is: in the dark and in the white little is to be seen
        let murky = |x: usize, y: usize| {
            let all = (0..h).step_by(3).flat_map(|dy| (0..w).step_by(3).map(move |dx| (dx, dy)));
            let (n, sum) = all.fold((0.0, 0.0), |(n, sum), (dx, dy)| {
                let p = rest.data[(y + dy) * iw + x + dx];
                (n + 1.0, sum + f64::from(p[0]) * 0.2126 + f64::from(p[1]) * 0.7152 + f64::from(p[2]) * 0.0722)
            });
            (sum / n - 115.0f64).abs()
        };
        let kept = self.places.get(control).filter(|p| p[2..] == [iw, ih]).map(|p| (p[0], p[1]));
        let (x, y) = kept.unwrap_or_else(|| {
            let all = (0..=ih - h).step_by(6).flat_map(|y| (0..=iw - w).step_by(w / 8).map(move |x| (x, y)));
            // the evenest of those where it shows at all
            let worth = |x, y| {
                let s = seen(x, y);
                let outside = match area.as_ref().filter(|_| near.is_none()) {
                    Some(a) => 1.0 - a.under((a.w * a.closer) as f64, [a.part.x + x, a.part.y + y, w, h]),
                    None => 0.0,
                };
                s - 0.5 * uneven(x, y) - 3000.0 * outside - if s < VISIBLE { 1000.0 + murky(x, y) } else { 0.0 }
            };
            all.map(|(x, y)| (worth(x, y), (x, y))).max_by(|a, b| a.0.total_cmp(&b.0)).map_or((0, 0), |(_, at)| at)
        });
        let rgba = (0..w * h).map(|i| made(i % w, x + i % w, y + i / w)).collect();
        self.places.insert(control.into(), [x, y, iw, ih]);
        self.glimpsed.insert(name.clone(), key);
        tell(Tell::Glimpse { preset: name, w, h, rgba });
        true
    }

    /// The photo as `preset` would have it, small. None: gone, or as it was the last time.
    fn glimpse(&mut self, id: &str, amount: f64, edge: usize) -> Option<Tell> {
        let preset = self.session.presets.iter().find(|p| p.id == id)?.clone();
        let settings = self.session.preset_applied(self.id, &preset, amount / 100.0)?;
        let key = settings.hash64() ^ edge as u64;
        if self.glimpsed.get(id) == Some(&key) {
            return None;
        }
        let image = self.small(edge, edge, &settings)?;
        self.glimpsed.insert(id.into(), key);
        Some(Tell::Glimpse { preset: id.into(), w: image.width, h: image.height, rgba: image.data })
    }

    /// Keep the settings beside nothing of the user's: in the app's own data folder, never in the photo.
    fn keep(&self) {
        let edited = self.session.catalog.photo(self.id).is_some_and(|p| p.is_edited());
        if !edited {
            let _ = std::fs::remove_file(&self.edits);
            return;
        }
        if let Ok(text) = serde_json::to_vec(&*self.settings()) {
            let _ = write_whole(&self.edits, &text);
        }
    }

    /// The settings a preset or profile under the pointer would give.
    fn tried(&mut self) -> Option<DevelopSettings> {
        if let Some(id) = self.look.trying["preset"].as_str() {
            let preset = self.session.presets.iter().find(|p| p.id == id)?.clone();
            return self.session.preset_applied(self.id, &preset, self.look.trying["amount"].as_f64().unwrap_or(100.0) / 100.0);
        }
        let mut s = (*self.settings()).clone();
        s.profile.id = self.look.trying["profile"].as_str()?.into();
        Some(s)
    }

    /// The photo before its edits, for the comparison: drawn again only when its size or place in the frame changed.
    fn comparison(&mut self, w: usize, h: usize) -> Option<Result<Tell, String>> {
        let k = (2400.0 / w.max(h) as f64).min(1.0);
        let (w, h) = ((w as f64 * k) as usize, (h as f64 * k) as usize);
        let s = self.settings();
        let place = json!([s.crop, s.orientation, s.geometry, s.optics.lens_profile, s.optics.distortion]).to_string();
        let key = Some((w, h, place));
        if !self.look.compare || self.compared == key {
            return None;
        }
        self.compared = key;
        Some(self.drawn(w, h, None, false, true))
    }

    /// [`Self::picture`]; a photo the engine trips over is an error, not the end of the worker.
    fn drawn(&mut self, w: usize, h: usize, part: Option<[f64; 4]>, draft: bool, before: bool) -> Result<Tell, String> {
        std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| self.picture(w, h, part, draft, before)))
            .unwrap_or_else(|_| Err("this photo can't be rendered".into()))
    }

    fn picture(&mut self, w: usize, h: usize, part: Option<[f64; 4]>, draft: bool, before: bool) -> Result<Tell, String> {
        let at = |n: usize| if draft { ((n as f64 * self.scale) as usize).max(64) } else { n };
        let (w, h) = (at(w), at(h));
        let from = Instant::now();
        let window = part.map(|[x, y, pw, ph]| {
            let at = |f: f64, n: usize| (f.clamp(0.0, 1.0) * n as f64).round() as usize;
            PixelWindow { x: at(x, w), y: at(y, h), w: at(pw, w).max(1), h: at(ph, h).max(1) }.clamped(w, h)
        });
        let cropped = !self.look.crop;
        let tried = if before { None } else { self.tried() };
        let mut job = if let Some(settings) = &tried {
            // (only ever a glance: the whole photo, whatever part shows)
            self.session.preview_job(self.id, w, h, cropped, settings)
        } else if let Some(window) = window {
            if before {
                self.session.region_job_before(self.id, w, h, window, cropped)
            } else {
                self.session.region_job(self.id, w, h, window, cropped)
            }
        } else if before {
            self.session.render_job(self.id, w, h, true, cropped)
        } else {
            self.session.loupe_job(self.id, w, h, cropped)
        }
        .ok_or("no photo is open")?;
        if let Some(overlay) = self.look.overlay.filter(|_| !before && tried.is_none()) {
            job = job.with_overlay(overlay);
        }
        if draft {
            job.request.quality = Quality::Draft;
            job.view_cache = None;
        }
        if !before && tried.is_none() {
            job = job.with_stages(Arc::clone(if draft { &self.draft_stages } else { &self.stages }));
        }
        let result = job.run();
        self.session.accept(&result);
        let picture = result.rendered?;
        let ms = from.elapsed().as_secs_f64() * 1e3;
        if draft {
            // the time goes with the area; half a step at a time, so one slow picture doesn't decide it
            let fits = self.scale * (FLUID / ms.max(1.0)).sqrt();
            self.scale = (self.scale + (fits - self.scale) * 0.5).clamp(SMALLEST, 1.0);
        }
        let mut facts = json!({ "draft": draft, "ms": ms, "before": before });
        if let Some(p) = window {
            // what it really covers, after rounding to pixels
            let (w, h) = (w as f64, h as f64);
            facts["part"] = json!([p.x as f64 / w, p.y as f64 / h, p.w as f64 / w, p.h as f64 / h]);
        } else {
            let h = &picture.histogram;
            facts["histogram"] = json!({ "r": h.r, "g": h.g, "b": h.b, "luma": h.luma });
        }
        // while a preset is tried, a zoomed-in part of the photo as it is would lie over it
        facts["tried"] = json!(tried.is_some());
        Ok(Tell::Picture { w: picture.image.width, h: picture.image.height, rgba: picture.image.data, facts })
    }
}

/// What a step of the history set, if it was one thing: "+14", "5200K". Of several, the one the step is named after.
fn change(from: &DevelopSettings, to: &DevelopSettings, label: &str, raw: bool) -> String {
    let moved: Vec<_> = controls::CONTROLS.iter().filter_map(|c| {
        let (a, b) = (controls::get(from, c.id)?, controls::get(to, c.id)?);
        ((a - b).abs() > 1e-9).then_some((c, b))
    }).collect();
    let named = |c: &&(&controls::ControlSpec, f64)| label.starts_with(c.0.label);
    let Some((c, v)) = (if let [one] = &moved[..] { Some(one) } else { moved.iter().find(named) }) else { return String::new() };
    let v = if c.id == "wb.temp" && !raw { kelvin_to_shift(*v) } else { *v };
    let sign = if v > 0.0 && (c.min < 0.0 || c.id == "wb.temp" && !raw) { "+" } else { "" };
    let text = format!("{sign}{v:.*}{}", c.decimals as usize, if c.id == "wb.temp" && raw { "K" } else { "" });
    text.replace('-', "\u{2212}")
}

/// The developed photo as a file, full size unless `params` say otherwise. Never written over anything.
fn export(job: &Job, params: &Value) -> Result<(), String> {
    let (mut session, id, _) = load(&job.path, &job.edits, false)?;
    let made = export::export_photo(&mut session, id, &ExportOptions::from_json(params), 1)?;
    export::write_file_new(&job.to, &made.bytes)
}

/// How long the pointer rests, still held, before the full picture is drawn: a slow hand must not wait for one.
const PAUSE: Duration = Duration::from_millis(140);
/// What a picture may take while something is dragged; drafts shrink until they do, down to SMALLEST.
const FLUID: f64 = 30.0;
const SMALLEST: f64 = 0.4;

/// The worker: takes everything that is waiting, applies it, then draws once. While a slider is dragged it draws
/// drafts, and a full picture as soon as nothing newer is waiting.
pub fn work(asks: Receiver<Ask>, tell: impl FnMut(Tell) + Send + 'static) {
    // the exports, on their own thread, tell too
    let shared = Arc::new(Mutex::new(tell));
    let mut tell = {
        let shared = Arc::clone(&shared);
        move |t: Tell| (shared.lock().unwrap_or_else(std::sync::PoisonError::into_inner))(t)
    };
    let mut open: Option<Open> = None;
    let (mut w, mut h) = (1600usize, 1000usize);
    let mut part: Option<[f64; 4]> = None;
    let (mut dragging, mut before, mut owed) = (false, false, false);
    let mut copied: Option<Arc<DevelopSettings>> = None;
    let stop = Arc::new(AtomicBool::new(false));
    let mut exporting: Option<std::thread::JoinHandle<()>> = None;
    let mut glimpses: VecDeque<String> = VecDeque::new();
    let mut tracks: VecDeque<String> = VecDeque::new();
    let mut track_size = (150, 18);
    let mut held = None;
    let (mut glimpse_amount, mut glimpse_edge) = (100.0, 160);
    loop {
        // nothing to do, and small pictures to draw: one at a time, so that whatever comes waits for one at most
        if !owed && !dragging && let Some(o) = &mut open && !(tracks.is_empty() && glimpses.is_empty()) {
            match asks.try_recv() {
                Err(TryRecvError::Empty) => {
                    // (the slow ones, one to one, after the presets)
                    if let Some(control) = tracks.front().filter(|c| glimpses.is_empty() || near(c).is_none()) {
                        if o.track(control, track_size.0, track_size.1, &mut tell) {
                            tracks.pop_front();
                        }
                    } else if let Some(preset) = glimpses.pop_front()
                        && let Some(t) = o.glimpse(&preset, glimpse_amount, glimpse_edge)
                    {
                        tell(t);
                    }
                    continue;
                }
                Err(TryRecvError::Disconnected) => return,
                Ok(ask) => held = Some(ask),
            }
        }
        // a full picture is owed after a draft: only wait when nothing is
        let first = if held.is_some() {
            held.take()
        } else if owed {
            match asks.recv_timeout(if dragging { PAUSE } else { Duration::ZERO }) {
                Ok(ask) => Some(ask),
                Err(RecvTimeoutError::Timeout) => None,
                Err(_) => return,
            }
        } else {
            match asks.recv() {
                Ok(ask) => Some(ask),
                Err(_) => return,
            }
        };
        let settle = first.is_none();
        let (mut draw, mut changed) = (settle, false);
        let mut sets: BTreeMap<String, f64> = BTreeMap::new();
        for ask in first.into_iter().chain(std::iter::from_fn(|| asks.try_recv().ok())) {
            // values wait for the newest one, but never past something that depends on them
            if !matches!(ask, Ask::Set { .. } | Ask::View { .. }) {
                changed |= apply(&mut open, &mut sets, &mut tell);
            }
            match ask {
                Ask::Quit => {
                    if let (true, Some(o)) = (dragging, &mut open) {
                        let _ = o.run("develop.endInteraction", json!({}));
                        o.keep();
                    }
                    // the file being written is finished, the ones after it are not begun
                    stop.store(true, Ordering::Relaxed);
                    if let Some(t) = exporting {
                        let _ = t.join();
                    }
                    return;
                }
                Ask::Open { path, edits } => {
                    (dragging, before, part) = (false, false, None);
                    glimpses.clear();
                    tracks.clear();
                    match Open::new(&path, edits) {
                        Ok(mut o) => {
                            tell(Tell::Lists(o.lists()));
                            open = Some(o);
                            (draw, changed) = (true, true);
                        }
                        Err(e) => {
                            open = None;
                            tell(Tell::Failed(e));
                        }
                    }
                }
                Ask::View { w: nw, h: nh, part: np } => {
                    if (nw, nh, np) != (w, h, part) && nw > 0 && nh > 0 {
                        (w, h, part) = (nw, nh, np);
                        draw = true;
                    }
                }
                Ask::Set { control, value } => {
                    sets.insert(control, value);
                }
                Ask::Begin { label } => {
                    dragging = true;
                    if let Some(o) = &mut open {
                        let _ = o.run("develop.beginInteraction", json!({ "label": label }));
                    }
                }
                Ask::End => {
                    dragging = false;
                    changed = true;
                    if let Some(o) = &mut open {
                        let _ = o.run("develop.endInteraction", json!({}));
                        // here, not after the batch: the next ask may open another photo, or quit
                        o.keep();
                    }
                }
                Ask::Run { command, params } => {
                    if let Some(o) = &mut open {
                        match o.run(&command, params) {
                            Ok(_) => {
                                changed = true;
                                // (a drag is kept when it ends)
                                if !dragging {
                                    o.keep();
                                }
                            }
                            Err(e) => tell(Tell::Failed(e)),
                        }
                        if command.starts_with("preset.") && command != "preset.apply" {
                            tell(Tell::Lists(o.lists()));
                        }
                    }
                }
                Ask::Look(v) => {
                    if let Some(o) = &mut open {
                        o.look = Look::read(&v);
                        o.compared = o.compared.take().filter(|_| o.look.compare);
                        // the crop tool's picture is another: places on it are too
                        (draw, changed) = (true, true);
                    }
                }
                Ask::Tracks { controls, w, h } => {
                    let (slow, quick): (Vec<_>, Vec<_>) = controls.into_iter().partition(|c| near(c).is_some());
                    (tracks, track_size) = (quick.into_iter().chain(slow).collect(), (w.clamp(32, 1024), h.clamp(4, 128)));
                }
                Ask::Glimpses { presets, amount, edge } => {
                    (glimpses, glimpse_amount, glimpse_edge) = (presets.into(), amount, edge.clamp(64, 512));
                }
                Ask::Copy => copied = open.as_ref().map(Open::settings),
                Ask::Paste { groups } => {
                    if let (Some(o), Some(from)) = (&mut open, &copied) {
                        let groups = if groups.is_empty() { SettingsGroup::default_copy() } else { groups };
                        match o.run("develop.merge", json!({ "settings": extract_groups(from, &groups), "label": "Paste" })) {
                            Ok(_) => {
                                changed = true;
                                o.keep();
                            }
                            Err(e) => tell(Tell::Failed(e)),
                        }
                    }
                }
                Ask::StopExport => stop.store(true, Ordering::Relaxed),
                Ask::Before(on) => {
                    before = on;
                    draw = true;
                }
                Ask::Export { jobs, params } => {
                    if exporting.as_ref().is_some_and(|t| !t.is_finished()) {
                        tell(Tell::Failed("an export is already running".into()));
                        continue;
                    }
                    if let Some(o) = &open {
                        o.keep();
                    }
                    stop.store(false, Ordering::Relaxed);
                    let (stop, shared) = (Arc::clone(&stop), Arc::clone(&shared));
                    let run = move || {
                        let of = jobs.len();
                        for (i, job) in jobs.into_iter().enumerate() {
                            let stopped = stop.load(Ordering::Relaxed);
                            let made = if stopped {
                                Err("stopped".into())
                            } else {
                                std::panic::catch_unwind(|| export(&job, &params)).unwrap_or_else(|_| Err("this photo can't be rendered".into()))
                            };
                            let v = json!({ "path": job.to, "ok": made.is_ok(), "error": made.err(), "done": i + 1, "of": of, "last": stopped || i + 1 == of });
                            (shared.lock().unwrap_or_else(std::sync::PoisonError::into_inner))(Tell::Exported(v));
                            if stopped {
                                break;
                            }
                        }
                    };
                    match std::thread::Builder::new().name("export".into()).spawn(run) {
                        Ok(t) => exporting = Some(t),
                        Err(e) => tell(Tell::Exported(json!({ "ok": false, "error": e.to_string(), "done": 0, "of": 0, "last": true }))),
                    }
                }
            }
        }
        changed |= apply(&mut open, &mut sets, &mut tell);
        let Some(o) = &mut open else {
            owed = false;
            continue;
        };
        if changed {
            tell(Tell::State(o.state()));
        }
        if draw || changed {
            let draft = dragging && !settle;
            // a preset under the pointer is only a glance: the whole photo, no larger than a screen
            let trying = !o.look.trying.is_null();
            let part = part.filter(|_| !trying);
            let k = if trying { (1600.0 / w.max(h) as f64).min(1.0) } else { 1.0 };
            let (w, h) = ((w as f64 * k) as usize, (h as f64 * k) as usize);
            // zoomed in, the whole photo is drawn small besides, for the histogram and for what panning uncovers
            let whole = part.is_some() && !draft;
            if !draft && let Some(p) = o.comparison(w, h) {
                tell(p.unwrap_or_else(Tell::Failed));
            }
            for p in std::iter::once(o.drawn(w, h, part, draft, before)).chain(whole.then(|| {
                let k = 900.0 / w.max(h) as f64;
                o.drawn((w as f64 * k) as usize, (h as f64 * k) as usize, None, false, before)
            })) {
                tell(p.unwrap_or_else(Tell::Failed));
            }
            // (a raw's white balance is known once it is decoded)
            if !draft && !settle && o.raw {
                tell(Tell::State(o.state()));
            }
            owed = draft;
        }
    }
}

fn apply(open: &mut Option<Open>, sets: &mut BTreeMap<String, f64>, tell: &mut impl FnMut(Tell)) -> bool {
    let sets = std::mem::take(sets);
    let Some(o) = open else { return false };
    let any = !sets.is_empty();
    for (control, value) in sets {
        if let Err(e) = o.set(&control, value) {
            tell(Tell::Failed(e));
        }
    }
    any
}

pub fn start(tell: impl FnMut(Tell) + Send + 'static) -> (Sender<Ask>, std::thread::JoinHandle<()>) {
    let (send, receive) = channel();
    let thread = std::thread::Builder::new().name("develop".into()).spawn(move || work(receive, tell));
    #[allow(clippy::expect_used)]
    (send, thread.expect("a thread starts"))
}

/// A small picture of a file for the strip, developed when it has edits; else the camera's own preview when a raw has
/// one, quickly.
pub fn thumb(path: &str, edits: &Path, edge: usize) -> Option<(usize, usize, Vec<[u8; 4]>)> {
    let (mut session, id, _) = load(path, edits, false).ok()?;
    if !edits.exists()
        && let Some(quick) = session.embedded_full_job(id, edge, None).map(|j| j.run())
        && let Ok(p) = quick.rendered
    {
        return Some((p.image.width, p.image.height, p.image.data));
    }
    let p = session.thumb_job(id, edge)?.run().rendered.ok()?;
    Some((p.image.width, p.image.height, p.image.data))
}
