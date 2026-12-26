//! What is asked for besides single commands: copies for other programs, ways of looking at the
//! picture, several files at once, going into what a layer holds, and other pictures' help.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use photocraft_doc::{BlendMode, Document, Layer, LayerContent, LayerId, VideoData};
use photocraft_engine::color_cmds::ColorExt;
use photocraft_engine::preset_store::{self, PresetStoreExt};
use photocraft_engine::Session;
use photocraft_geom::{Rect, Size};
use rayon::prelude::*;
use shade_office_bridge::serde_json::{Map, Value, json};
use shade_office_bridge::{Picture, num, text, yes};

use crate::tools::text_of;
use crate::vector::is_vector;
use crate::view::{Canvas, View};
use crate::{Done, Fail, Studio, hex};

/// Where an animation's timing is kept in the document.
const MOVING: &str = "shade-studio:animation";

/// How the picture is looked at. None of it changes the document.
#[derive(Default)]
pub struct Looking {
    /// Only the outlines of shapes.
    pub outline: bool,
    /// Pictures besides the main one, each with its own tiles: by the first part of their key.
    pub others: std::collections::HashMap<String, Other>,
    /// One layer of an animation, with those below that stay.
    pub frame: Option<LayerId>,
    /// What printing changes, for colours as they are shown: with the state it was made for.
    proof: Option<(String, Option<Table>)>,
    /// Pixels no print has a colour for.
    gamut: Option<(u64, String, Arc<Vec<u8>>, u32)>,
}

#[derive(Default)]
pub struct Other {
    canvas: Canvas,
    drawn: u64,
}

struct Table {
    n: usize,
    /// `n` cubed colours, the red one changing fastest.
    to: Vec<[f32; 3]>,
}

impl Table {
    fn at(&self, c: [f32; 3]) -> [f32; 3] {
        let m = (self.n - 1) as f32;
        let p = c.map(|v| v.clamp(0.0, 1.0) * m);
        let lo = p.map(|v| (v as usize).min(self.n - 2));
        let f = [p[0] - lo[0] as f32, p[1] - lo[1] as f32, p[2] - lo[2] as f32];
        let mut out = [0.0; 3];
        for i in 0..8 {
            let on = [i & 1, i >> 1 & 1, i >> 2 & 1];
            let w: f32 = (0..3).map(|k| if on[k] == 1 { f[k] } else { 1.0 - f[k] }).product();
            let v = self.to[(lo[0] + on[0]) + self.n * ((lo[1] + on[1]) + self.n * (lo[2] + on[2]))];
            for k in 0..3 {
                out[k] += v[k] * w;
            }
        }
        out
    }
}

/// What a set of files is made of.
struct Area {
    name: String,
    rect: Rect,
    /// Only what is in this board.
    board: Option<LayerId>,
}

fn safe(name: &str) -> String {
    let s: String = name.chars().map(|c| if c == '/' || c.is_control() { '-' } else { c }).collect();
    let s = s.trim().trim_start_matches('.').to_string();
    if s.is_empty() { "Untitled".into() } else { s }
}

/// `dir/name.end`, with a number where there is one already.
fn free(dir: &Path, name: &str, end: &str, used: &mut Vec<PathBuf>) -> PathBuf {
    let mut n = 1;
    loop {
        let p = dir.join(if n == 1 { format!("{name}.{end}") } else { format!("{name} {n}.{end}") });
        if !p.exists() && !used.contains(&p) {
            used.push(p.clone());
            return p;
        }
        n += 1;
    }
}

pub fn encoding(a: &Value) -> photocraft_io::ExportOptions {
    let mut o = photocraft_io::ExportOptions::default();
    if let Some(q) = a.get("quality").and_then(Value::as_u64) {
        let q = q.clamp(1, 100) as u8;
        (o.encode.jpeg_quality, o.encode.webp_quality, o.encode.webp_lossless) = (q, q, q == 100);
    }
    o
}

fn sized(doc: &Arc<Document>, scale: f64) -> Result<Arc<Document>, Fail> {
    if (scale - 1.0).abs() < 1e-6 {
        return Ok(doc.clone());
    }
    let side = |n: u32| ((f64::from(n) * scale).round() as u32).clamp(1, 30000);
    let mut s = Session::new();
    s.add_document((**doc).clone(), None);
    s.execute("image.imageSize", json!({ "width": side(doc.size.width), "height": side(doc.size.height) }))?;
    Ok(s.active().ok_or("no document")?.doc.clone())
}

fn cut(doc: &Arc<Document>, area: &Area) -> Result<Arc<Document>, Fail> {
    let mut own = (**doc).clone();
    if let Some(b) = area.board {
        for l in own.layers.iter_mut() {
            if l.id != b && matches!(&l.content, LayerContent::Group(g) if g.artboard.is_some()) {
                l.visible = false;
            }
        }
    }
    let r = area.rect;
    if r == own.bounds() {
        return Ok(Arc::new(own));
    }
    let mut s = Session::new();
    s.add_document(own, None);
    s.execute("image.crop", json!({ "x": r.x0, "y": r.y0, "width": r.width(), "height": r.height(), "deleteCroppedPixels": true }))?;
    Ok(s.active().ok_or("no document")?.doc.clone())
}

fn vectors<'a>(layers: impl Iterator<Item = &'a Layer>, out: &mut Vec<LayerId>) {
    for l in layers {
        if let LayerContent::Group(g) = &l.content {
            vectors(g.children.iter(), out);
        } else if is_vector(l) {
            out.push(l.id);
        }
    }
}

impl Studio {
    /// Brushes, patterns and recorded steps of one's own stay on the disk.
    pub fn remember(&mut self) {
        let home = std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).or_else(|| Some(PathBuf::from(std::env::var_os("HOME")?).join(".local/share")));
        let Some(dir) = home.map(|h| h.join("shade-studio/kept")) else { return };
        if std::fs::create_dir_all(&dir).is_ok() {
            let warnings = self.p.attach_preset_store(preset_store::open_dir(dir));
            if let Some(w) = warnings.first() {
                self.says = Some(w.clone());
            }
        }
    }

    pub fn more(&mut self, what: &str, a: &Value) -> Done {
        match what {
            "clip" => self.clip(),
            "look" => {
                self.looking.outline = yes(a, "outline");
                self.v.outline = self.looking.outline;
                self.all = true;
                self.touch();
                Ok(Value::Null)
            }
            "histogram" => self.histogram(),
            "exports" => self.exports(a),
            "rows" => self.rows(a),
            "assets" => self.assets(a),
            "dive" => self.dive(a),
            "rise" => self.rise(yes(a, "keep")),
            "inside" => self.go_inside(a),
            "outside" => self.come_out(yes(a, "keep")),
            "merge" => self.merge(a),
            "match" => self.match_colors(a),
            "swapText" => self.swap_text(a),
            "missing" => self.missing(),
            "swapFont" => self.swap_font(a),
            "under" => self.under(),
            "check" => self.check(),
            // the brush as it is set now, with its controls, under a name of its own
            "keepBrush" => {
                let o = self.options().clone();
                let mut p = Value::Object(o.clone());
                self.bristles(&mut p);
                let mut b = p["brush"].clone();
                for (k, by) in [("size", 1.0), ("hardness", 100.0), ("spacing", 100.0)] {
                    b[k] = json!(o.get(k).and_then(Value::as_f64).unwrap_or(by) / by);
                }
                match o.get("preset").filter(|p| p.is_string()) {
                    Some(name) => b["preset"] = name.clone(),
                    None => b["reset"] = json!(true),
                }
                self.p.execute("tools.setBrush", b)?;
                self.p.execute("brush.presets.save", json!({ "name": text_of(a, "name")? }))?;
                self.options().insert("preset".into(), a["name"].clone());
                self.touch();
                Ok(Value::Null)
            }
            // nothing is open any more
            "close" => {
                *self = <Studio as shade_office_bridge::App>::new();
                self.remember();
                Ok(Value::Null)
            }
            "keepTemplate" => {
                self.finish()?;
                self.p.active().ok_or("No document is open")?;
                let to = PathBuf::from(text_of(a, "path")?);
                if let Some(d) = to.parent() {
                    std::fs::create_dir_all(d)?;
                }
                shade_office_bridge::App::copy_to(self, &to)?;
                Ok(Value::Null)
            }
            // a box of the same size at the right of the chosen text, into which it runs on
            "nextBox" => {
                self.finish()?;
                let ids = self.v.picked();
                let id = *ids.first().ok_or("Select an area type object first")?;
                let b = self.v.s.shown_box(&ids).ok_or("Select an area type object first")?.rect;
                let gap = (b.width() * 0.05).max(8.0);
                let r = self.v.s.execute("text.thread.add", &json!({ "from": id, "rect": [b.x1 + gap, b.y0, b.width(), b.height()] }))?;
                self.settle()?;
                self.touch();
                Ok(r)
            }
            "template" => {
                let doc = photocraft_format::load_path(Path::new(text_of(a, "path")?))?;
                self.take(doc, None, text(a, "name").unwrap_or("Untitled").to_string())?;
                Ok(Value::Null)
            }
            "pages" => {
                self.finish()?;
                let doc = self.p.active().ok_or("No document is open")?.doc.clone();
                Ok(json!(self.areas(&doc, text(a, "of").unwrap_or("all"))?.iter().map(|p| json!({ "name": p.name, "box": [p.rect.x0, p.rect.y0, p.rect.width(), p.rect.height()] })).collect::<Vec<_>>()))
            }
            "frame" => {
                self.looking.frame = a.get("id").and_then(Value::as_u64).map(LayerId);
                self.all = true;
                self.touch();
                Ok(Value::Null)
            }
            "timing" => {
                self.finish()?;
                let kept = json!({ "fps": num(a, "fps").clamp(0.1, 60.0), "stays": yes(a, "stays"), "holds": a.get("holds").cloned().unwrap_or(json!({})) }).to_string();
                self.p.edit("Animation Timing", |doc, _| {
                    doc.metadata.text.retain(|(k, _)| k != MOVING);
                    doc.metadata.text.push((MOVING.into(), kept));
                    Ok(())
                })?;
                self.touch();
                Ok(Value::Null)
            }
            "animate" => self.animate(a),
            _ => Err(Fail(format!("{what} is not something to ask for"))),
        }
    }

    // ── for other programs

    /// What was copied last, as a file of pixels and, of shapes, as a drawing too.
    pub(crate) fn clip(&mut self) -> Done {
        let dir = std::env::var_os("XDG_RUNTIME_DIR").map_or_else(std::env::temp_dir, PathBuf::from);
        let file = dir.join(format!("shade-studio-copy-{}.png", std::process::id()));
        if self.copied_art {
            use base64::Engine as _;
            let svg = self.v.s.execute("clipboard.exportSvg", &json!({}))?;
            let png = self.v.s.execute("clipboard.exportPng", &json!({ "scale": 2 }))?;
            std::fs::write(&file, base64::engine::general_purpose::STANDARD.decode(text_of(&png, "dataBase64")?)?)?;
            return Ok(json!({ "png": file.to_string_lossy(), "svg": svg["svg"] }));
        }
        let c = self.p.clipboard.as_ref().ok_or("The clipboard is empty")?;
        let (r, surface) = (c.bounds, c.surface.clone());
        if r.is_empty() {
            return Err("The clipboard is empty".into());
        }
        let mut s = Session::new();
        let mut one = Document::new("copy", Size { width: r.width(), height: r.height() }, photocraft_color::ColorMode::Rgb, photocraft_color::SampleType::U8);
        one.layers.push(Layer::new("copy", LayerContent::Raster(surface)));
        s.add_document(one, None);
        s.execute("layer.translate", json!({ "dx": -r.x0, "dy": -r.y0 }))?;
        let got = photocraft_io::export(&s.active().ok_or("no document")?.doc.clone(), "png", &photocraft_io::ExportOptions::default())?;
        std::fs::write(&file, got.bytes)?;
        Ok(json!({ "png": file.to_string_lossy() }))
    }

    // ── looking

    /// How many pixels there are of each lightness: red, green, blue, and all of them, 0 to 1.
    fn histogram(&mut self) -> Done {
        let (doc, _, _) = self.seen().ok_or("No document is open")?;
        let t = photocraft_compose::thumbnail(&doc, 512);
        let mut n = [[0u32; 64]; 4];
        for p in t.pixels.chunks_exact(4).filter(|p| p[3] > 8) {
            let c = [p[0], p[1], p[2]].map(|v| (u32::from(v) * 255 / u32::from(p[3])).min(255));
            for (n, c) in n.iter_mut().zip(c) {
                n[c as usize / 4] += 1;
            }
            n[3][((c[0] * 54 + c[1] * 183 + c[2] * 19) / 256) as usize / 4] += 1;
        }
        // (one full bin, such as a white paper, must not flatten the rest)
        let mut all: Vec<u32> = n.iter().flat_map(|c| c[1..63].iter().copied()).collect();
        all.sort_unstable();
        let top = f64::from(all[all.len() * 99 / 100].max(1)) * 1.1;
        Ok(json!(n.map(|c| c.iter().map(|v| ((f64::from(*v) / top).min(1.0) * 1000.0).round() / 1000.0).collect::<Vec<_>>())))
    }

    /// The picture from another place, or as it was at first.
    pub fn draw_other(&mut self, name: &str, v: &View) -> Option<Picture> {
        let (doc, top, changed) = if name == "before" {
            let d = self.p.active()?;
            let doc = d.snapshots().first().map(|s| s.doc.clone()).or_else(|| d.history.state(0))?;
            let top = self.v.on_top(&doc);
            // (the art held now is not the art of then: its pixels are drawn)
            (doc, top.into_iter().filter(|id| Some(*id) != self.v.layer()).collect(), Some(Rect::EMPTY))
        } else {
            let (doc, top, mixed) = self.seen()?;
            let from = self.looking.others.get(name).map_or(0, |o| o.drawn);
            let same = !mixed && from != 0 && self.drag.is_none();
            let changed = if same { self.p.active()?.damage_since(from) } else { None };
            (doc, top, changed)
        };
        let now = self.revision();
        let o = self.looking.others.entry(name.to_string()).or_default();
        let first = std::mem::replace(&mut o.drawn, now) == 0;
        let mut rgba = o.canvas.draw(&doc, &top, changed.filter(|_| !first), v, now, Some(&mut crate::lens::Pens { v: &mut self.v, now: name != "before" }));
        self.lay(&doc, top, &mut rgba, v);
        Some(Picture { w: v.w as u32, h: v.h as u32, rgba })
    }

    /// The vector layers that lie on top of the rest, sharp.
    pub fn lay(&mut self, doc: &Document, top: Vec<LayerId>, rgba: &mut [u8], v: &View) {
        for id in top {
            let Some(l) = doc.layer(id) else { continue };
            if let Some(px) = self.v.draw(l, v) {
                crate::view::over(rgba, &px, v.w, l.opacity * l.fill_opacity);
            }
        }
    }

    /// One frame of an animation: its layer, and the lowest one if that stays.
    pub fn only_frame(&self, doc: &Arc<Document>) -> Option<Arc<Document>> {
        let id = self.looking.frame?;
        doc.layers.iter().any(|l| l.id == id).then(|| Arc::new(one_frame(doc, id, timing(doc).1)))
    }

    /// Colours as a print has them, those it has not in gray, and single channels.
    pub fn develop(&mut self, rgba: &mut [u8], v: &View) {
        let Some(d) = self.p.active() else { return };
        let doc = d.doc.clone();
        let view = d.channel_view.clone();
        let off: Vec<bool> = (0..3).map(|i| view.color_hidden.get(i).copied().unwrap_or(false)).collect();
        let c = self.p.color();
        let (proofs, warns) = c.proof_ref(doc.id).map_or((false, false), |p| (p.enabled, p.gamut_warning));
        if proofs {
            let key = format!("{:?} {:?}", doc.id, c.proofs_revision());
            if self.looking.proof.as_ref().is_none_or(|p| p.0 != key) {
                let to = |f: &dyn Fn([f32; 3]) -> [f32; 3]| Table { n: 25, to: (0..25usize.pow(3)).map(|i| f([i % 25, i / 25 % 25, i / 625].map(|v| v as f32 / 24.0))).collect() };
                // (one ink, or a way of seeing, is worked out apart from a plain profile)
                let lut = match photocraft_engine::proof_sim::display_lut(c, &doc, 25) {
                    Ok(Some(l)) => Some(to(&|c| l.sample(c))),
                    _ => c.display_lut(&doc, 25).ok().map(|l| to(&|c| l.sample(c))),
                };
                self.looking.proof = Some((key, lut));
            }
        }
        if warns {
            let setup = self.p.color().proof(doc.id);
            let key = format!("{:?}", self.p.color().proofs_revision());
            let at = self.revision();
            if self.looking.gamut.as_ref().is_none_or(|g| (g.0, &g.1) != (at, &key))
                && let Ok((mask, _)) = self.p.color().gamut_mask(&doc, &setup.setup, setup.gamut_threshold)
            {
                self.looking.gamut = Some((at, key, Arc::new(mask), doc.size.width));
            }
        }
        let table = self.looking.proof.as_ref().filter(|_| proofs).and_then(|p| p.1.as_ref());
        let mask = self.looking.gamut.as_ref().filter(|_| warns);
        let single = off.iter().filter(|o| !**o).count() == 1;
        let alphas: Vec<_> = doc.channels.iter().enumerate().filter(|(i, _)| view.alpha_visible.get(*i).copied().unwrap_or(false)).map(|(_, c)| c.surface.clone()).collect();
        let none = off.iter().all(|o| *o);
        if table.is_none() && mask.is_none() && !off.contains(&true) && alphas.is_empty() {
            return;
        }
        rgba.par_chunks_mut(v.w * 4).enumerate().for_each(|(j, line)| {
            let y = (v.y + (j as f64 + 0.5) / v.scale).floor() as i32;
            for (i, p) in line.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                if p[3] == 0 && alphas.is_empty() {
                    continue;
                }
                let x = (v.x + (i as f64 + 0.5) / v.scale).floor() as i32;
                if !doc.bounds().contains(x, y) {
                    continue;
                }
                let a = f32::from(p[3]) / 255.0;
                if let Some(t) = table.filter(|_| a > 0.0) {
                    let c = t.at([p[0], p[1], p[2]].map(|v| f32::from(v) / 255.0 / a));
                    for k in 0..3 {
                        p[k] = (c[k].clamp(0.0, 1.0) * a * 255.0 + 0.5) as u8;
                    }
                }
                if let Some((_, _, m, w)) = mask
                    && m.get(y as usize * *w as usize + x as usize).is_some_and(|v| *v > 127)
                {
                    *p = [128, 128, 128, 255].map(|v: u8| (f32::from(v) * a.max(0.01)) as u8);
                }
                if single {
                    let k = off.iter().position(|o| !o).unwrap_or(0);
                    *p = [p[k], p[k], p[k], p[3]];
                } else {
                    for k in 0..3 {
                        if off[k] {
                            p[k] = 0;
                        }
                    }
                }
                for (n, s) in alphas.iter().enumerate() {
                    let on = s.pixel(x, y).first().copied().unwrap_or(0.0).clamp(0.0, 1.0);
                    if none {
                        // alone: as the gray it is kept as
                        let g = (on * 255.0 + 0.5) as u8;
                        *p = [g, g, g, 255];
                    } else {
                        // over the picture: what is not selected lies under red
                        let k = (1.0 - on) * 0.5;
                        let tint = if n == 0 { [255.0, 0.0, 0.0] } else { [0.0, 120.0, 255.0] };
                        for i in 0..3 {
                            p[i] = (f32::from(p[i]) * (1.0 - k) + tint[i] * k * a) as u8;
                        }
                    }
                }
            }
        });
    }

    // ── files

    fn areas(&self, doc: &Document, of: &str) -> Result<Vec<Area>, Fail> {
        let all = |r: Rect| r.intersect(&doc.bounds());
        Ok(match of {
            "boards" => doc.artboards().into_iter().map(|(id, name, b)| Area { name: name.into(), rect: all(b.rect), board: Some(id) }).filter(|a| !a.rect.is_empty()).collect(),
            "slices" => doc.slices.list.iter().enumerate().map(|(i, s)| Area { name: if s.name.is_empty() { format!("Slice {}", i + 1) } else { s.name.clone() }, rect: all(s.rect), board: None }).filter(|a| !a.rect.is_empty()).collect(),
            _ => vec![Area { name: self.bare(), rect: doc.bounds(), board: None }],
        })
    }

    fn bare(&self) -> String {
        Path::new(&self.title).file_stem().map_or("Untitled".into(), |n| n.to_string_lossy().into_owned())
    }

    /// Every size asked for of the picture, of each board or of each slice.
    fn exports(&mut self, a: &Value) -> Done {
        self.finish()?;
        let doc = self.outer().ok_or("No document is open")?;
        let dir = PathBuf::from(text_of(a, "dir")?);
        let areas = self.areas(&doc, text(a, "of").unwrap_or("all"))?;
        if areas.is_empty() {
            return Err("The document has nothing of that type to export".into());
        }
        let sizes = a.get("sizes").and_then(Value::as_array).cloned().unwrap_or_default();
        let (mut files, mut warnings, mut used) = (vec![], vec![], vec![]);
        // (an artboard's file holds all that is seen on it)
        let shown = crate::view::share(&doc).map_or_else(|| doc.clone(), Arc::new);
        for area in &areas {
            let part = cut(&shown, area)?;
            for z in &sizes {
                let (end, scale) = (text(z, "format").unwrap_or("png").to_string(), num(z, "scale").clamp(0.01, 16.0));
                let name = format!("{}{}", safe(&area.name), safe_end(text(z, "suffix").unwrap_or("")));
                let to = free(&dir, &name, &end, &mut used);
                warnings.extend(self.write(&part, &to, &end, scale, z)?);
                files.push(to.to_string_lossy().into_owned());
            }
        }
        // (that a picture has no layers goes without saying)
        warnings.retain(|w| !w.contains("flattened"));
        warnings.dedup();
        Ok(json!({ "files": files, "warnings": warnings }))
    }

    /// One file of a document, by its ending.
    pub fn write(&mut self, doc: &Arc<Document>, to: &Path, end: &str, scale: f64, a: &Value) -> Result<Vec<String>, Fail> {
        if matches!(end, "svg" | "ai" | "eps" | "dxf") {
            let (svg, warnings) = self.v.drawing(doc)?;
            if end == "svg" {
                photocraft_format::atomic_write(to, svg.as_bytes())?;
                return Ok(warnings);
            }
            let from = std::env::temp_dir().join(format!("shade-studio-{}.svg", std::process::id()));
            std::fs::write(&from, svg)?;
            let mut s = vectorcraft_engine::Session::new();
            let done = s.execute("document.open", &json!({ "path": from.to_string_lossy() })).and_then(|_| s.execute("document.export", &json!({ "path": to.to_string_lossy(), "format": end })));
            let _ = std::fs::remove_file(&from);
            done?;
            return Ok(warnings);
        }
        let got = photocraft_io::export(&*sized(doc, scale)?, end, &encoding(a))?;
        photocraft_format::atomic_write(to, &got.bytes)?;
        Ok(got.warnings)
    }

    /// The vector layer's collected assets as files in a folder, none written over: `{dir, ids, formats}`.
    fn assets(&mut self, a: &Value) -> Done {
        use base64::Engine as _;
        self.finish()?;
        let dir = PathBuf::from(text_of(a, "dir")?);
        let got = self.v.s.execute("assets.export", &json!({ "assets": a.get("ids"), "formats": a.get("formats"), "subfolders": false }))?;
        let (mut files, mut used) = (vec![], vec![]);
        for f in got["files"].as_array().into_iter().flatten() {
            let (Some(name), Some(data)) = (f["name"].as_str(), f["dataBase64"].as_str()) else { continue };
            let (name, end) = name.rsplit_once('.').unwrap_or((name, "png"));
            let to = free(&dir, &safe(name), end, &mut used);
            std::fs::write(&to, base64::engine::general_purpose::STANDARD.decode(data)?)?;
            files.push(to.to_string_lossy().into_owned());
        }
        if files.is_empty() {
            return Err("The document has nothing of that type to export".into());
        }
        Ok(json!({ "files": files, "warnings": got["warnings"].as_array().cloned().unwrap_or_default() }))
    }

    /// A file for each row of the list a design is filled from.
    fn rows(&mut self, a: &Value) -> Done {
        self.finish()?;
        let dir = PathBuf::from(text_of(a, "dir")?);
        let all = self.v.s.execute("dataset.list", &json!({}))?;
        // (its file is called what the line says first)
        let names: Vec<(String, String)> = all["datasets"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|d| {
                let name = d["name"].as_str()?.to_string();
                let says = d["values"].as_object().and_then(|v| v.values().find_map(|v| v["text"].as_str().filter(|t| !t.trim().is_empty())));
                Some((name.clone(), says.map_or(name, |t| t.trim().chars().take(60).collect())))
            })
            .collect();
        if names.is_empty() {
            return Err("No data set loaded. Import variables first.".into());
        }
        let was = self.p.active().map_or(0, |d| d.history.past_len());
        let (end, scale) = (text(a, "format").unwrap_or("png").to_string(), a.get("scale").and_then(Value::as_f64).unwrap_or(1.0));
        let (mut files, mut used) = (vec![], vec![]);
        let mut go = || -> Result<(), Fail> {
            for (n, says) in &names {
                self.vec("dataset.select", json!({ "name": n }))?;
                let doc = self.p.active().ok_or("No document is open")?.doc.clone();
                let to = free(&dir, &format!("{} {}", safe(&self.bare()), safe(says)), &end, &mut used);
                self.write(&doc, &to, &end, scale, a)?;
                files.push(to.to_string_lossy().into_owned());
            }
            Ok(())
        };
        let done = go();
        while self.p.active().is_some_and(|d| d.history.past_len() > was) && self.p.undo() {}
        self.follow()?;
        self.touch();
        done?;
        Ok(json!({ "files": files }))
    }

    // ── what a layer holds, opened in place of the picture

    /// The document that has a file: the one it was gone into from, too.
    pub fn outer(&self) -> Option<Arc<Document>> {
        self.p.documents().first().map(|d| d.doc.clone())
    }

    pub fn deep(&self) -> bool {
        self.p.documents().len() > 1
    }

    fn turned(&mut self) -> Result<(), Fail> {
        self.v.reset();
        self.canvas.clear();
        self.looking.others.clear();
        (self.drag, self.trial, self.slow, self.all) = (None, None, None, true);
        self.p.tools.mask_targeted = false;
        self.follow()?;
        self.arm()?;
        self.touch();
        Ok(())
    }

    fn dive(&mut self, a: &Value) -> Done {
        self.finish()?;
        self.p.execute("layer.smartObjects.editContents", a.get("layer").map_or(json!({}), |l| json!({ "layer": l })))?;
        self.turned()?;
        Ok(Value::Null)
    }

    /// Back up to the picture, with what was changed or without.
    pub fn rise(&mut self, keep: bool) -> Done {
        self.finish()?;
        if !self.deep() {
            return Ok(Value::Null);
        }
        if keep && self.p.active().is_some_and(|d| d.is_dirty()) {
            self.p.execute("layer.smartObjects.saveContents", json!({}))?;
        }
        let at = self.p.documents().len() - 1;
        self.p.close(at);
        self.p.set_active(at - 1);
        self.turned()?;
        Ok(Value::Null)
    }

    // ── what a shape holds: a mask, a pattern's tile, a symbol, a bent shape

    /// What is open of the shapes, for the bar over the picture.
    pub fn within(&self) -> Value {
        let Some(d) = self.v.s.active() else { return Value::Null };
        if d.doc.mask_edit.is_some() {
            json!("mask")
        } else if d.doc.pattern_edit.is_some() {
            json!("pattern")
        } else if d.doc.symbol_edit.is_some() {
            json!("symbol")
        } else if d.isolation.is_some() {
            json!("group")
        } else {
            Value::Null
        }
    }

    /// Whether the art is taken apart now: it goes into the document when it is whole again.
    pub fn apart(&self) -> bool {
        self.v.s.active().is_some_and(|d| d.doc.mask_edit.is_some() || d.doc.pattern_edit.is_some() || d.doc.symbol_edit.is_some())
    }

    fn go_inside(&mut self, a: &Value) -> Done {
        self.finish()?;
        let id = match text_of(a, "what")? {
            "mask" => "transparency.editOpacityMask",
            "newMask" => "transparency.makeOpacityMask",
            "pattern" => "object.pattern.edit",
            "symbol" => "symbol.edit",
            "bent" => "object.envelope.editContents",
            "clipped" => "object.clippingMask.editContents",
            "clip" => "object.clippingMask.editMask",
            _ => "object.isolate",
        };
        let r = self.v.s.execute(id, a.get("params").unwrap_or(&json!({})))?;
        self.settle()?;
        self.touch();
        Ok(r)
    }

    pub fn come_out(&mut self, keep: bool) -> Done {
        let none = json!({});
        let st = self.v.s.active().ok_or("No document is open")?;
        let (mask, tile, symbol) = (st.doc.mask_edit.is_some(), st.doc.pattern_edit.is_some(), st.doc.symbol_edit.is_some());
        if self.v.s.in_interaction() {
            self.v.s.commit_interaction()?;
            self.drag = None;
        }
        if mask {
            self.v.s.execute("transparency.stopEditingOpacityMask", &none)?;
        } else if tile {
            self.v.s.execute(if keep { "object.pattern.done" } else { "object.pattern.cancel" }, &none)?;
        } else if symbol {
            self.v.s.execute("symbol.exitEditing", &none)?;
        } else {
            self.v.s.execute("object.exitIsolation", &json!({ "all": true }))?;
        }
        self.settle()?;
        Ok(Value::Null)
    }

    // ── with the help of other pictures

    /// Several photos made one: it takes this document's place.
    fn merge(&mut self, a: &Value) -> Done {
        const MAKES: [&str; 4] = ["file.automate.photomerge", "file.automate.mergeToHdrPro", "file.scripts.loadFilesIntoStack", "file.import.videoFramesToLayers"];
        let id = text_of(a, "id")?;
        if !MAKES.contains(&id) {
            return Err(Fail(format!("{id} makes no picture")));
        }
        let mut s = Session::new();
        let mut p = a.get("params").cloned().unwrap_or_else(|| json!({}));
        let mut got = s.execute(id, p.clone())?;
        // (photos that are only shifted are found more easily when no bend is looked for)
        if got["aligned"] == json!(false) && p.get("layout").is_none() {
            p["layout"] = json!("reposition");
            s = Session::new();
            got = s.execute(id, p)?;
        }
        // (laid side by side with half of them hidden: nothing to go on with)
        if got["aligned"] == json!(false) {
            return Err("The images could not be aligned. They need about 30% overlap and a shared viewpoint.".into());
        }
        let doc = (*s.active().ok_or("The operation produced no result")?.doc).clone();
        self.take(doc, None, text(a, "name").unwrap_or("Merged").to_string())?;
        // (it is nowhere on the disk yet)
        self.adopted = true;
        Ok(json!({ "failed": got["failed"].as_array().cloned().unwrap_or_default() }))
    }

    fn match_colors(&mut self, a: &Value) -> Done {
        self.finish()?;
        let path = text_of(a, "path")?;
        let got = photocraft_io::import_file(&crate::file_name(path), Path::new(path), &photocraft_io::ImportOptions::default(), &photocraft_raster::Interrupt::NONE)?;
        let here = self.p.active_index().ok_or("No document is open")?;
        let there = self.p.add_document(got.document, None);
        self.p.set_active(here);
        let mut p = a.get("params").cloned().unwrap_or_else(|| json!({}));
        p["source"] = json!(there);
        let done = self.p.execute("image.adjustments.matchColor", p);
        self.p.close(there);
        self.p.set_active(here);
        self.follow()?;
        self.touch();
        Ok(done?)
    }

    // ── text, on all layers

    /// Each vector layer in hand in turn; then the one that was.
    fn through(&mut self, mut f: impl FnMut(&mut Studio, LayerId) -> Result<(), Fail>) -> Result<(), Fail> {
        self.finish()?;
        let d = self.p.active().ok_or("No document is open")?;
        let (was, mut ids) = (d.active_layer, vec![]);
        vectors(d.doc.layers.iter(), &mut ids);
        let mut done = Ok(());
        for id in ids {
            self.choose(id, false)?;
            done = f(self, id);
            if done.is_err() {
                break;
            }
        }
        if let Some(w) = was {
            self.choose(w, false)?;
        }
        done
    }

    fn swap_text(&mut self, a: &Value) -> Done {
        let (find, with) = (text_of(a, "find")?.to_string(), text(a, "replace").unwrap_or("").to_string());
        if find.is_empty() {
            return Err("Enter text to find".into());
        }
        if yes(a, "count") {
            // counted in copies: replacing is what counts them
            let p = json!({ "find": find, "replace": with, "matchCase": yes(a, "matchCase"), "wholeWord": yes(a, "wholeWord"), "lockedLayers": false });
            let mut n = 0;
            self.finish()?;
            let doc = self.p.active().ok_or("No document is open")?.doc.clone();
            let mut ids = vec![];
            vectors(doc.layers.iter(), &mut ids);
            for l in ids.iter().filter_map(|id| doc.layer(*id)) {
                if let Ok((art, _)) = self.v.art_of(l) {
                    let mut s = crate::vector::holding(art);
                    n += s.execute("edit.findReplace", &p)?["count"].as_u64().unwrap_or(0);
                }
            }
            return Ok(json!({ "count": n }));
        }
        let p = json!({ "find": find, "replace": with, "matchCase": yes(a, "matchCase"), "wholeWord": yes(a, "wholeWord"), "lockedLayers": false });
        let mut n = 0;
        self.through(|s, _| {
            n += s.v.s.execute("edit.findReplace", &p)?["count"].as_u64().unwrap_or(0);
            s.settle()
        })?;
        Ok(json!({ "count": n }))
    }

    fn missing(&mut self) -> Done {
        let mut out: Vec<Value> = vec![];
        self.through(|s, _| {
            for f in s.v.s.execute("text.missingFonts", &json!({}))?["fonts"].as_array().into_iter().flatten() {
                if !out.contains(f) {
                    out.push(f.clone());
                }
            }
            Ok(())
        })?;
        Ok(json!(out))
    }

    fn swap_font(&mut self, a: &Value) -> Done {
        let p = json!({ "from": a.get("from"), "to": a.get("to") });
        let mut worked = false;
        let mut wrong = None;
        self.through(|s, _| {
            match s.v.s.execute("text.replaceFont", &p) {
                Ok(_) => worked = true,
                Err(e) => wrong = Some(e),
            }
            s.settle()
        })?;
        match wrong {
            Some(e) if !worked => Err(e.into()),
            _ => Ok(Value::Null),
        }
    }

    /// The colour behind the chosen shapes, on average.
    fn under(&mut self) -> Done {
        let frame = self.state_box().ok_or("Select a type object first")?;
        let d = self.p.active().ok_or("No document is open")?;
        let mut doc = (*d.doc).clone();
        if let Some(l) = self.v.layer().and_then(|id| doc.layer_mut(id)) {
            l.visible = false;
        }
        let r = Rect::new(frame[0].floor() as i32, frame[1].floor() as i32, (frame[0] + frame[2]).ceil() as i32, (frame[1] + frame[3]).ceil() as i32).intersect(&doc.bounds());
        if r.is_empty() {
            return Ok(Value::Null);
        }
        let px = photocraft_compose::render(&doc, r);
        let mut sum = [0f64; 4];
        for p in &px.px {
            for i in 0..3 {
                sum[i] += f64::from(p[i] * p[3]);
            }
            sum[3] += f64::from(p[3]);
        }
        let n = px.px.len().max(1) as f64;
        // (what is see-through is taken as white paper)
        let c = [0, 1, 2].map(|i| ((sum[i] + (n - sum[3])) / n) as f32);
        Ok(json!(hex([c[0], c[1], c[2], 1.0])))
    }

    fn state_box(&mut self) -> Option<[f64; 4]> {
        let ids = self.v.picked();
        let place = self.v.place();
        let b = self.v.s.shown_box(&ids).filter(|_| !ids.is_empty())?;
        let at = place * b.corners()[0];
        Some([at.x, at.y, b.rect.width(), b.rect.height()])
    }

    // ── before it is printed

    fn check(&mut self) -> Done {
        self.finish()?;
        let mut out = vec![];
        let mut say = |level: &str, text: String| out.push(json!({ "level": level, "text": text }));
        let doc = self.p.active().ok_or("No document is open")?.doc.clone();
        let dpi = f64::from(doc.resolution_dpi);
        let cm = |n: u32| (f64::from(n) / dpi * 25.4).round() / 10.0;
        let size = format!("{} × {} cm at {} pixels per inch", cm(doc.size.width), cm(doc.size.height), dpi.round());
        if dpi < 150.0 {
            say("warn", format!("Coarse: {size}. Prints look sharp from about 250"));
        } else if dpi < 250.0 {
            say("info", format!("Good enough for a poster: {size}. Something held in the hand wants 300"));
        } else {
            say("good", format!("Sharp: {size}"));
        }
        if doc.mode == photocraft_color::ColorMode::Rgb {
            let p = self.p.color().proof(doc.id);
            let (_, n) = self.p.color().gamut_mask(&doc, &p.setup, p.gamut_threshold)?;
            let share = n as f64 / (f64::from(doc.size.width) * f64::from(doc.size.height)) * 100.0;
            if share >= 0.1 {
                say("warn", format!("{}% of the picture is brighter than ink can be; the preview shows how it will look", (share * 10.0).round() / 10.0));
            } else {
                say("good", "Its colors can be printed".into());
            }
        }
        for f in self.missing()?.as_array().into_iter().flatten() {
            say("warn", format!("The font {} isn't installed", f["family"].as_str().unwrap_or("?")));
        }
        let mut ids = vec![];
        vectors(doc.layers.iter(), &mut ids);
        let (mut thin, mut tiny) = (0, 0);
        for id in ids {
            let Some(l) = doc.layer(id).filter(|l| l.visible) else { continue };
            let Ok((art, k)) = self.v.art_of(l) else { continue };
            let points = k * 72.0 / dpi;
            crate::vector::every(&art, &mut |n| {
                thin += usize::from(n.appearance.stroke().is_some_and(|s| s.width > 0.0 && s.width * points < 0.25));
                if let vectorcraft_doc::NodeKind::Text(t) = &n.kind {
                    tiny += usize::from(t.runs.iter().any(|r| !r.text.trim().is_empty() && r.style.size * points < 6.0));
                }
            });
        }
        if thin > 0 {
            say("warn", format!("{thin} {} thinner than a printer can draw (a quarter point)", if thin == 1 { "line is" } else { "lines are" }));
        }
        if tiny > 0 {
            say("warn", format!("{tiny} {} smaller than 6 points", if tiny == 1 { "text is" } else { "texts are" }));
        }
        let hidden = doc.layers.iter().filter(|l| !l.visible).count();
        if hidden > 0 {
            say("info", format!("{hidden} hidden {} won't be printed", if hidden == 1 { "layer" } else { "layers" }));
        }
        Ok(json!(out))
    }

    // ── moving pictures: every layer is one, from the lowest up

    /// For the state: how fast, whether the lowest layer stays, and which layers last longer.
    pub fn moving(&self, doc: &Document) -> Value {
        let (fps, stays, holds) = timing(doc);
        json!({ "fps": fps, "stays": stays, "holds": holds, "frame": self.looking.frame.map(|f| f.0) })
    }

    fn animate(&mut self, a: &Value) -> Done {
        self.finish()?;
        let doc = self.outer().ok_or("No document is open")?;
        let (fps, stays, holds) = timing(&doc);
        let to = PathBuf::from(text_of(a, "path")?);
        let doc = sized(&doc, a.get("scale").and_then(Value::as_f64).unwrap_or(1.0))?;
        let ids: Vec<LayerId> = doc.layers.iter().skip(usize::from(stays)).map(|l| l.id).collect();
        if ids.is_empty() {
            return Err("An animation requires one layer per frame".into());
        }
        let mut frames = vec![];
        for id in ids {
            let px = photocraft_compose::render(&one_frame(&doc, id, stays), doc.bounds());
            let bytes: Vec<u8> = px.px.iter().flat_map(|c| c.map(|v| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8)).collect();
            let s = photocraft_raster::Surface::from_interleaved(photocraft_color::PixelFormat::RGBA8, doc.bounds(), &bytes);
            let n = holds.get(&id.0.to_string()).and_then(Value::as_u64).unwrap_or(1).clamp(1, 600);
            frames.extend((0..n).map(|_| s.clone()));
        }
        let n = frames.len();
        let mut film = Document::new(self.bare(), doc.size, photocraft_color::ColorMode::Rgb, photocraft_color::SampleType::U8);
        let mut l = Layer::new("film", LayerContent::Raster(frames[0].clone()));
        l.blend = BlendMode::Normal;
        l.video = Some(VideoData::new(frames, fps));
        film.layers.push(l);
        let mut s = Session::new();
        s.add_document(film, None);
        s.execute("timeline.create", json!({ "duration": n, "fps": fps }))?;
        // (it is written into a folder of its own, under a name of its own)
        let dir = to.with_file_name(format!(".shade-studio-{}", std::process::id()));
        std::fs::create_dir_all(&dir)?;
        let done = s.execute("file.export.renderVideo", json!({ "dir": dir.to_string_lossy(), "format": "gif" }));
        let got = std::fs::read_dir(&dir)?.filter_map(Result::ok).map(|e| e.path()).find(|p| p.extension().is_some_and(|e| e == "gif"));
        let moved = got.map(|g| std::fs::rename(g, &to));
        let _ = std::fs::remove_dir_all(&dir);
        done?;
        moved.ok_or("The animation could not be exported")??;
        Ok(json!({ "frames": n }))
    }
}

fn safe_end(s: &str) -> String {
    s.chars().filter(|c| *c != '/' && !c.is_control()).collect()
}

fn timing(doc: &Document) -> (f32, bool, Map<String, Value>) {
    let kept = doc.metadata.text.iter().find(|(k, _)| k == MOVING).and_then(|(_, v)| shade_office_bridge::serde_json::from_str::<Value>(v).ok()).unwrap_or(Value::Null);
    let fps = kept["fps"].as_f64().unwrap_or(8.0) as f32;
    (fps, kept["stays"].as_bool().unwrap_or(false), kept["holds"].as_object().cloned().unwrap_or_default())
}

fn one_frame(doc: &Document, id: LayerId, stays: bool) -> Document {
    let mut own = doc.clone();
    for (i, l) in own.layers.iter_mut().enumerate() {
        l.visible = l.id == id || (stays && i == 0);
    }
    own
}
