//! What a choice in the panels would do, tried on a copy: themes and layouts on the slide that is
//! shown, tables and diagrams on an empty one, effects and changes of slide as strips of frames.

use std::sync::Arc;

use deckcraft_anim::{ShowState, Timeline};
use deckcraft_color::Rgba;
use deckcraft_engine::Session;
use deckcraft_model::{Background, ColorRef, Fill, Presentation, SchemeSlot};
use deckcraft_render::{Image, ParaState, RenderOpts, ShapeState, SlideParts, composite_transition, render_slide, render_transition, transition_frame, uses_slide_parts};
use shade_office_bridge::serde_json::{Value, json};
use shade_office_bridge::{Want, num, text, yes};

/// Frames in a strip, after the still one that comes first.
const FRAMES: usize = 18;

pub struct Trial {
    pub doc: Arc<Presentation>,
    at: usize,
}

/// Runs what `w` asks for on a copy of `doc`'s slide `at`; nothing of it reaches the presentation.
pub fn prepare(s: &mut Session, doc: &Presentation, at: usize, w: &Want) -> Option<Trial> {
    let a = &w.arg;
    let strip = text(a, "strip").unwrap_or("");
    let mut p = doc.clone();
    let mut slide = (**p.slides.get(at)?).clone();
    slide.animations.clear();
    slide.transition = None;
    slide.hidden = false;
    if !strip.is_empty() || !yes(a, "here") {
        slide.shapes.clear();
        slide.background = None;
    }
    // `shade`: in the panel's own colors instead of the deck's: { ground, ink, hues }
    let shade = a.get("shade").filter(|v| v.is_object());
    // (`after`: a theme is the choice, so its fonts and accents stay and only the paper is the panel's)
    let after = shade.is_some_and(|v| yes(v, "after"));
    if let Some(v) = shade.filter(|_| !after) {
        slide.color_map = None;
        slide.background = None;
        in_shade(&mut p, v);
    }
    p.slides = vec![Arc::new(slide)];
    let d = s.doc_mut().ok()?;
    d.doc = Arc::new(p);
    d.selection = Default::default();
    d.history = Default::default();
    let size = d.doc.slide_size;
    let (sw, sh) = (size.width, size.height);
    let mut run = |id: &str, v: Value| s.execute(id, &v).ok();
    let mut last = 0;
    match strip {
        "effect" => {
            let w = sh * if text(a, "class") == Some("path") { 0.26 } else { 0.56 };
            let h = w;
            run("shape.insert", json!({ "preset": "roundRect", "rect": [(sw - w) / 2.0, (sh - h) / 2.0, w, h] }))?;
            run("text.set", json!({ "text": "A" }));
            run("format.align", json!({ "align": "center" }));
            run("format.size", json!({ "size": w * 0.55 }));
            if shade.is_some() {
                run("shape.fill", json!({ "color": "accent1" }));
                run("shape.line", json!({ "none": true }));
                run("format.color", json!({ "color": "bg1" }));
            }
            run("animation.set", json!({ "effect": text(a, "effect")?, "class": text(a, "class")? }))?;
        }
        "change" => {
            run("shape.insert", json!({ "preset": "ellipse", "rect": [(sw - sh * 0.5) / 2.0, sh * 0.25, sh * 0.5, sh * 0.5] }))?;
            if shade.is_some() {
                run("shape.fill", json!({ "color": "accent1" }));
                run("shape.line", json!({ "none": true }));
            }
            run("slide.duplicate", json!({}))?;
            last = 1;
            run("slide.go", json!({ "index": 1 }))?;
            run("edit.selectAll", json!({}));
            run("edit.delete", json!({}));
            run("design.background", json!({ "color": "accent2", "all": false }));
            run("shape.insert", json!({ "preset": "rect", "rect": [(sw - sh * 0.62) / 2.0, sh * 0.25, sh * 0.62, sh * 0.5] }));
            run("shape.fill", json!({ "color": "bg1" }));
            run("shape.line", json!({ "none": true }));
            run("transition.set", json!({ "kind": text(a, "kind")? }))?;
            if let Some(o) = text(a, "option") {
                run("transition.options", json!({ "option": o }));
            }
        }
        _ => {
            for r in a.get("run").and_then(Value::as_array).into_iter().flatten() {
                run(r.get(0)?.as_str()?, r.get(1).cloned().unwrap_or(json!({})))?;
            }
            last = s.doc().ok()?.selection.slide;
            // `ground`: what lies behind it, when only its own colors are the choice
            if let Some(c) = text(a, "ground") {
                s.execute("design.background", &json!({ "color": c, "all": false })).ok();
            }
        }
    }
    s.ui_requests.clear();
    if after && let Some(v) = shade {
        let d = s.doc_mut().ok()?;
        let mut p = (*d.doc).clone();
        in_shade(&mut p, v);
        for x in &mut p.slides {
            let x = Arc::make_mut(x);
            x.color_map = None;
            x.background = None;
        }
        d.doc = Arc::new(p);
    }
    Some(Trial { doc: s.doc().ok()?.doc.clone(), at: last })
}

fn in_shade(p: &mut Presentation, v: &Value) {
    let of = |k: &str| text(v, k).and_then(Rgba::from_hex);
    let (Some(ground), Some(ink)) = (of("ground"), of("ink")) else { return };
    let hues: Vec<Rgba> = v.get("hues").and_then(Value::as_array).into_iter().flatten().filter_map(|h| Rgba::from_hex(h.as_str()?)).collect();
    const ACCENTS: [SchemeSlot; 6] = [SchemeSlot::Accent1, SchemeSlot::Accent2, SchemeSlot::Accent3, SchemeSlot::Accent4, SchemeSlot::Accent5, SchemeSlot::Accent6];
    for m in &mut p.masters {
        let m = Arc::make_mut(m);
        let c = &mut m.theme.colors;
        c.tints.clear();
        for (slot, to) in [(SchemeSlot::Lt1, ground), (SchemeSlot::Lt2, ground), (SchemeSlot::Dk1, ink), (SchemeSlot::Dk2, ink)] {
            c.set(slot, to);
        }
        for (slot, to) in ACCENTS.into_iter().zip(hues.iter().cycle()) {
            c.set(slot, *to);
        }
        m.color_map.clear();
        m.background = Some(Background::Fill { fill: Fill::solid(ColorRef::rgb(ground)) });
        for l in &mut m.layouts {
            l.background = None;
            l.color_map = None;
        }
    }
}

pub fn draw(t: &Trial, w: &Want) -> Option<Image> {
    let sw = t.doc.slide_size.width.max(1.0);
    let scale = (num(&w.arg, "width") / sw).clamp(0.02, 2.0);
    match text(&w.arg, "strip").unwrap_or("") {
        "effect" => Some(film(effect(t, scale, text(&w.arg, "class").unwrap_or("entrance"), text(&w.arg, "effect").unwrap_or("")))),
        "change" => Some(film(change(t, scale)?)),
        _ => {
            let edit = yes(&w.arg, "prompts");
            if !yes(&w.arg, "close") {
                return Some(render_slide(&t.doc, t.at, &RenderOpts { scale, edit, threads: 1, ..Default::default() }));
            }
            // no more of the slide than what was put on it takes, in the slide's own proportions
            let sh = t.doc.slide_size.height;
            let s = t.doc.slides.get(t.at)?;
            let (mut l, mut o, mut r, mut b) = (sw, sh, 0.0f64, 0.0f64);
            for x in &s.shapes {
                let k = x.xfrm?;
                (l, o, r, b) = (l.min(k.x), o.min(k.y), r.max(k.x + k.w), b.max(k.y + k.h));
            }
            // `room`: how much wider than it the picture is; `below`: moved up by that share, for what falls under it
            let room = Some(num(&w.arg, "room")).filter(|r| *r > 1.0).unwrap_or(1.12);
            let part = (((r - l) / sw).max((b - o) / sh) * room).clamp(0.05, 1.0);
            let whole = render_slide(&t.doc, t.at, &RenderOpts { scale: scale / part, threads: 1, ..Default::default() });
            let (cw, ch) = ((sw * scale).round() as u32, (sh * scale).round() as u32);
            let at = |mid: f64, n: u32, all: u32| ((mid * scale / part - n as f64 / 2.0).round().max(0.0) as u32).min(all.saturating_sub(n));
            Some(cut(&whole, at((l + r) / 2.0, cw, whole.width), at((o + b) / 2.0 + num(&w.arg, "below") * sh * part, ch, whole.height), cw, ch))
        }
    }
}

fn cut(i: &Image, x: u32, y: u32, w: u32, h: u32) -> Image {
    let (w, h) = (w.min(i.width), h.min(i.height));
    let mut pixels = Vec::with_capacity((w * h * 4) as usize);
    for row in y..y + h {
        let at = ((row * i.width + x) * 4) as usize;
        pixels.extend_from_slice(&i.pixels[at..at + (w * 4) as usize]);
    }
    Image { width: w, height: h, pixels }
}

/// Frames beside each other, the way they are played: cell 0 is what stands there at rest.
fn film(frames: Vec<Image>) -> Image {
    let (w, h, n) = (frames[0].width, frames[0].height, frames.len());
    let mut pixels = Vec::with_capacity(w as usize * h as usize * n * 4);
    for y in 0..h as usize {
        for f in &frames {
            let at = y * w as usize * 4;
            pixels.extend_from_slice(&f.pixels[at..at + w as usize * 4]);
        }
    }
    Image { width: w * n as u32, height: h, pixels }
}

fn effect(t: &Trial, scale: f64, class: &str, name: &str) -> Vec<Image> {
    let line: Timeline = ShowState::timeline(&t.doc, t.at);
    let frame = |step: usize, time: f64| {
        let state = |id| {
            let paras = line.paragraph_targets(id).into_iter().map(|p| (p, ParaState::from(line.state(id, Some(p), step, time)))).collect();
            ShapeState { paras, ..ShapeState::from(line.state(id, None, step, time)) }
        };
        render_slide(&t.doc, t.at, &RenderOpts { scale, state: Some(&state), threads: 1, ..Default::default() })
    };
    let len = line.step_duration(0).max(0.001);
    let run: Vec<Image> = (0..FRAMES).map(|i| frame(0, len * i as f64 / (FRAMES - 1) as f64)).collect();
    let still = match class {
        // changes in place: its middle says most
        "emphasis" => run[FRAMES * 2 / 5].clone(),
        _ => {
            // these go a tenth of the slide, too little to see in a still: their trail is drawn longer
            let far = [("float", 0.22), ("rise", 0.5), ("sink", 0.5)].iter().find(|(n, _)| name.starts_with(n)).map_or(0.0, |f| f.1);
            let long: Vec<Image> = if far > 0.0 { stretched(&run, class == "exit", far) } else { vec![] };
            let (all, rest) = (trail(if far > 0.0 { &long } else { &run }, class == "exit"), if class == "exit" { &run[0] } else { &run[FRAMES - 1] });
            let away = all.pixels.chunks_exact(4).zip(rest.pixels.chunks_exact(4)).filter(|(a, b)| a.iter().zip(b.iter()).any(|(a, b)| a.abs_diff(*b) > 24)).count();
            // it stays where it is: half of it done, over a hint of the rest
            if away * 60 < all.pixels.len() / 4 { half(&run[FRAMES * 45 / 100], rest) } else { all }
        }
    };
    std::iter::once(still).chain(run).collect()
}

/// The frames, each moved on the way it already goes, by up to `far` of the height where it is furthest from rest.
fn stretched(run: &[Image], goes: bool, far: f64) -> Vec<Image> {
    let mid = |i: &Image| {
        let (mut sum, mut n) = (0.0, 0.0);
        for (at, p) in i.pixels.chunks_exact(4).enumerate() {
            if (0..3).any(|c| p[c].abs_diff(i.pixels[c]) > 6) {
                sum += (at as u32 / i.width) as f64;
                n += 1.0;
            }
        }
        if n > 0.0 { sum / n } else { 0.0 }
    };
    let last = run.len() - 1;
    let (rest, away) = if goes { (0, last * 2 / 3) } else { (last, last / 3) };
    let way = (mid(&run[away]) - mid(&run[rest])).signum();
    run.iter()
        .enumerate()
        .map(|(n, f)| {
            let off = if goes { n } else { last - n } as f64 / last as f64;
            let by = (way * far * off * f.height as f64).round() as i64 * f.width as i64 * 4;
            let mut out = f.clone();
            for (i, p) in out.pixels.iter_mut().enumerate() {
                let from = i as i64 - by;
                *p = f.pixels[if (0..f.pixels.len() as i64).contains(&from) { from as usize } else { i % 4 }];
            }
            out
        })
        .collect()
}

fn half(now: &Image, rest: &Image) -> Image {
    let ground: [u8; 3] = std::array::from_fn(|c| rest.pixels[c]);
    let mut out = now.clone();
    for (p, r) in out.pixels.chunks_exact_mut(4).zip(rest.pixels.chunks_exact(4)) {
        if (0..3).all(|c| p[c].abs_diff(ground[c]) < 6) {
            for c in 0..3 {
                p[c] = (ground[c] as f64 + (r[c] as f64 - ground[c] as f64) * 0.18).round() as u8;
            }
        }
    }
    out
}

/// All frames in one: where it goes, faint at the far end and full where it comes to rest.
fn trail(run: &[Image], goes: bool) -> Image {
    let ground: [i32; 3] = std::array::from_fn(|c| run[0].pixels[c] as i32);
    let mut out = run[0].clone();
    for (i, p) in out.pixels.chunks_exact_mut(4).enumerate() {
        let mut best = (0.0f64, [0.0f64; 3]);
        for (n, f) in run.iter().enumerate() {
            let far = if goes { run.len() - 1 - n } else { n } as f64 / (run.len() - 1) as f64;
            let part = 0.12 + 0.88 * far * far;
            let q = &f.pixels[i * 4..i * 4 + 3];
            let d: [f64; 3] = std::array::from_fn(|c| (q[c] as i32 - ground[c]) as f64 * part);
            let size = d.iter().map(|x| x.abs()).sum::<f64>();
            if size >= best.0 {
                best = (size, d);
            }
        }
        for c in 0..3 {
            p[c] = (ground[c] as f64 + best.1[c]).round().clamp(0.0, 255.0) as u8;
        }
    }
    out
}

fn change(t: &Trial, scale: f64) -> Option<Vec<Image>> {
    let o = RenderOpts { scale, threads: 1, ..Default::default() };
    let tr = t.doc.slides.get(t.at)?.transition.as_ref();
    let (kind, option) = tr.map_or(("none", ""), |t| (t.kind.as_str(), t.option.as_str()));
    let (old, new) = (render_slide(&t.doc, t.at - 1, &o), render_slide(&t.doc, t.at, &o));
    let parts = uses_slide_parts(kind, option).then(|| SlideParts::render(&t.doc, Some(t.at - 1), t.at, &o));
    let aspect = t.doc.slide_size.width / t.doc.slide_size.height.max(1.0);
    let frame = |x: f64| match kind {
        "none" | "cut" if x < 0.5 => old.clone(),
        "none" | "cut" => new.clone(),
        "morph" => render_transition(&t.doc, t.at, x, &o),
        _ => composite_transition(Some(&old), &new, parts.as_ref(), &transition_frame(kind, option, x, aspect)),
    };
    let run: Vec<Image> = (0..FRAMES).map(|i| frame(i as f64 / (FRAMES - 1) as f64)).collect();
    let still = match kind {
        "none" => new.clone(),
        // one, then the other, with nothing between
        "cut" => {
            let mut both = new.clone();
            for (i, p) in both.pixels.iter_mut().enumerate() {
                if (i / 4) as u32 % old.width < old.width / 2 {
                    *p = old.pixels[i];
                }
            }
            both
        }
        // these are blank in their middle: the frame furthest from both slides that still shows something
        "flash" | "reveal" => {
            let apart = |a: &Image, b: &Image| a.pixels.iter().zip(&b.pixels).map(|(a, b)| a.abs_diff(*b) as u64).sum::<u64>();
            let plain = |i: &Image| i.pixels.chunks_exact(4).all(|p| (0..3).all(|c| p[c].abs_diff(i.pixels[c]) < 40));
            run.iter().filter(|f| !plain(f)).max_by_key(|f| apart(f, &old).min(apart(f, &new))).unwrap_or(&new).clone()
        }
        _ => frame(0.42),
    };
    Some(std::iter::once(still).chain(run).collect())
}
