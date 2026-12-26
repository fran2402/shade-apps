//! DeckCraft's engine for shade-slides: slides as pixels, what is selected on them as JSON, and
//! the running show.
//!
//! asks: run {id, params} · press/drag/release/hover {x, y, count, shift, ctrl, alt, tol} (slide points) ·
//! key {key, ctrl, shift, alt} · type {text} · tool {kind, …} · show {do: start|next|back|end|tick, from} ·
//! copy {cut} · paste {text, image, plain}
//! pictures: slide {scale} · thumb {id, width} · show {w, h} · try {width, run | strip} (trial.rs)

mod trial;

use std::path::Path;
use std::sync::Arc;
use std::time::Instant;

use deckcraft_anim::{LinkJump, ShowAction, ShowState, Timeline};
use deckcraft_engine::tools::{Mods, PointerEvent, PointerKind, ToolKind, box_handles};
use deckcraft_engine::{EngineError, Session, UiRequest, cmd, icons};
use deckcraft_model::text::AutoFit;
use deckcraft_model::theme::builtin_color_schemes;
use deckcraft_model::{Line, Presentation, Shape, ShapeKind, Table, edit, resolve};
use deckcraft_render::{ParaState, RenderOpts, ShapeState, render_slide, render_transition};
use shade_office_bridge::serde_json::{Map, Value, json};
use shade_office_bridge::{spell, App, Picture, Want, hash, num, office, text, yes};

/// A picture never gets more pixels than this on a side.
const MOST: f64 = 5120.0;

struct Show {
    at: ShowState,
    /// When the playing step, or the change of slides, began.
    since: Instant,
    changing: bool,
    /// When the slide had nothing left to play by itself, for those that go on after a time.
    still: Instant,
    line: Timeline,
    /// The slide shown before this one, and where this one can be clicked.
    before: Option<usize>,
    places: Option<(usize, deckcraft_render::Placed)>,
}

impl Show {
    /// What a click at `p` (slide points) follows: linked text, else what its shape was told to do. A
    /// shape that isn't there yet is clicked through; one that does nothing hides what is under it.
    fn link_at(&mut self, pres: &Presentation, x: f64, y: f64) -> Option<deckcraft_model::text::Hyperlink> {
        let i = self.at.slide;
        if self.at.ended || self.changing {
            return None;
        }
        if self.places.as_ref().is_none_or(|p| p.0 != i) {
            self.places = Some((i, deckcraft_render::place_slide(pres, i)));
        }
        let all = &self.places.as_ref()?.1;
        let on = |r: &deckcraft_geom::Rect| r.x0 <= x && x <= r.x1 && r.y0 <= y && y <= r.y1;
        let t = if self.at.playing { self.since.elapsed().as_secs_f64() } else { 0.0 };
        let top = all.shapes.iter().rposition(|s| !s.is_group && on(&s.rect) && self.line.state(s.id, None, self.at.step, t).visible)?;
        if let Some(l) = all.links.iter().rev().find(|l| l.text && l.shape == all.shapes[top].id && on(&l.rect)) {
            return Some(l.link.clone());
        }
        let mut s = all.shapes.get(top)?;
        for _ in 0..all.shapes.len() {
            if let Some(l) = &s.link {
                return Some(l.clone());
            }
            s = all.shapes.get(s.parent?)?;
        }
        None
    }
}

pub struct Deck {
    s: Session,
    title: String,
    show: Option<Show>,
    says: Option<String>,
    slow: Option<((u64, u64), Map<String, Value>)>,
    /// Where the panels' previews are made.
    bench: Option<Session>,
    /// What the last step of a drag on a slider left: the next one takes its place.
    slid: Option<usize>,
}

/// The picture styles the panel offers.
const PICTURE_STYLES: [&str; 10] = ["none", "simpleFrameWhite", "dropShadowRectangle", "softEdgeOval", "simpleFrameBlack", "softEdgeRectangle", "reflectedRoundedRectangle", "metalFrame", "rotatedWhite", "bevelRectangle"];

office!(Deck);

fn js(v: &Value, k: &str) -> Value {
    v.get(k).cloned().unwrap_or(Value::Null)
}

fn picture(i: deckcraft_render::Image) -> Option<Picture> {
    (i.width > 0).then_some(Picture { w: i.width, h: i.height, rgba: i.pixels })
}

fn kind(s: &Shape) -> &'static str {
    match &s.kind {
        ShapeKind::Shape if s.text_box || s.ph.is_some() => "text",
        ShapeKind::Shape => "shape",
        ShapeKind::Picture { .. } => "image",
        ShapeKind::Group { .. } => "group",
        ShapeKind::Connector { .. } => "line",
        ShapeKind::Table(_) => "table",
        ShapeKind::Chart(_) => "chart",
        ShapeKind::Media(_) => "media",
        ShapeKind::Ink { .. } => "ink",
        ShapeKind::Model3d { .. } => "model",
        ShapeKind::Opaque { .. } => "other",
    }
}

fn listed(shapes: &[Shape], level: u32, out: &mut Vec<Value>) {
    for s in shapes.iter().rev() {
        let children = match &s.kind {
            ShapeKind::Group { children, .. } => Some(children),
            _ => None,
        };
        let says = s.text.as_ref().map(|t| t.text().split_whitespace().collect::<Vec<_>>().join(" ")).filter(|t| !t.is_empty());
        out.push(json!({ "id": s.id, "name": s.name, "kind": kind(s), "level": level, "hidden": s.hidden, "locked": s.locked,
                         "text": says.map(|t| t.chars().take(60).collect::<String>()), "count": children.map(Vec::len) }));
        if let Some(c) = children {
            listed(c, level + 1, out);
        }
    }
}

impl Deck {
    /// Every misspelled word of the slides, their tables and notes: {known}. (DeckCraft wants a
    /// dictionary installed for its own.)
    fn spelling(&self, a: &Value) -> Result<Value, String> {
        let known = spell::known(a);
        let doc = &self.s.doc().map_err(|e| e.to_string())?.doc;
        let mut out = vec![];
        let mut check = |p: &deckcraft_model::Paragraph, at: Value| {
            for w in deckcraft_engine::spell::paragraph_words(p, "en") {
                if spell::right(&w.text, Some(&w.lang).filter(|l| !l.is_empty()).map(String::as_str), &known) {
                    continue;
                }
                let mut m = json!({ "start": w.start, "end": w.end, "word": w.text, "suggestions": if w.lang.starts_with("en") { spell::suggest(&w.text) } else { vec![] } });
                if let (Some(m), Some(at)) = (m.as_object_mut(), at.as_object()) {
                    m.extend(at.clone());
                }
                out.push(m);
            }
        };
        for (i, slide) in doc.slides.iter().enumerate() {
            deckcraft_model::walk(&slide.shapes, &mut |sh, _| {
                for (k, p) in sh.text.iter().flat_map(|t| t.paragraphs.iter().enumerate()) {
                    check(p, json!({ "slide": i, "shape": sh.id, "para": k }));
                }
                if let deckcraft_model::ShapeKind::Table(t) = &sh.kind {
                    for (r, row) in t.rows.iter().enumerate() {
                        for (c, cell) in row.cells.iter().enumerate().filter(|(_, c)| !c.is_covered()) {
                            for (k, p) in cell.text.paragraphs.iter().enumerate() {
                                check(p, json!({ "slide": i, "shape": sh.id, "row": r, "col": c, "para": k }));
                            }
                        }
                    }
                }
            });
            for (k, p) in slide.notes.paragraphs.iter().enumerate() {
                check(p, json!({ "slide": i, "notes": true, "para": k }));
            }
        }
        out.truncate(500);
        Ok(Value::Array(out))
    }

    fn run(&mut self, id: &str, params: Value) -> Result<Value, String> {
        if id == "review.spelling" {
            return self.spelling(&params);
        }
        let r = self.s.execute(id, &params);
        self.heard();
        r.map_err(|e| match e {
            EngineError::Disabled(_, why) => why,
            EngineError::BadParams { msg, .. } => msg,
            e => e.to_string(),
        })
    }

    /// One step of a drag on a slider; `again`: in place of the one before, so all of it is undone at once.
    fn slide_on(&mut self, id: &str, params: Value, again: bool) -> Result<Value, String> {
        let now = |s: &Session| s.doc().ok().map(|d| Arc::as_ptr(&d.doc) as usize);
        if again && self.slid.is_some() && self.slid == now(&self.s) {
            self.run("edit.undo", json!({}))?;
        }
        let was = now(&self.s);
        let r = self.run(id, params);
        let is = now(&self.s);
        self.slid = if is == was { None } else { is };
        r
    }

    /// What the engine wants said; dialogs it asks for have their places in the panels.
    fn heard(&mut self) {
        for r in std::mem::take(&mut self.s.ui_requests) {
            if let UiRequest::Message { text } = r {
                self.says = Some(text);
            }
        }
    }

    fn pointer(&mut self, kind: PointerKind, a: &Value) -> Result<Value, String> {
        let r = self.s.pointer(PointerEvent {
            kind,
            x: num(a, "x"),
            y: num(a, "y"),
            mods: Mods { shift: yes(a, "shift"), alt: yes(a, "alt"), cmd: yes(a, "ctrl") },
            tol: num(a, "tol").clamp(0.5, 40.0),
            pressure: None,
        });
        self.heard();
        r.map(|_| Value::Null).map_err(|e| e.to_string())
    }

    fn enter(&mut self, act: ShowAction, pres: &Presentation, forward: bool) -> bool {
        let Some(w) = &mut self.show else { return false };
        match act {
            ShowAction::Slide(i) => {
                w.line = ShowState::timeline(pres, i);
                let moves = pres.slides.get(i).and_then(|s| s.transition.as_ref()).is_some_and(|t| !matches!(t.kind.as_str(), "none" | "" | "cut") && t.duration_ms > 0);
                w.changing = forward && moves;
                w.since = Instant::now();
                w.still = w.since;
            }
            ShowAction::PlayStep(_) => w.since = Instant::now(),
            ShowAction::FinishStep(_) | ShowAction::StepBack(_) => w.still = Instant::now(),
            ShowAction::Exit => {
                self.leave_show();
                return false;
            }
            ShowAction::End | ShowAction::None => {}
        }
        true
    }

    fn leave_show(&mut self) {
        if let Some(w) = self.show.take() {
            let _ = self.run("slide.go", json!({ "index": w.at.slide }));
        }
    }

    fn show(&mut self, a: &Value) -> Result<Value, String> {
        let pres = self.s.doc().map_err(|e| e.to_string())?.doc.clone();
        let what = text(a, "do").unwrap_or("");
        if what == "start" {
            let at = match a.get("from").and_then(Value::as_u64) {
                Some(i) => ShowState::start_at(&pres, i as usize),
                None => ShowState::new(&pres),
            };
            let i = at.slide;
            self.show = Some(Show { at, since: Instant::now(), changing: false, still: Instant::now(), line: Timeline::default(), before: None, places: None });
            self.enter(ShowAction::Slide(i), &pres, true);
            return Ok(Value::Null);
        }
        let Some(w) = &mut self.show else { return Ok(Value::Null) };
        let was = w.at.slide;
        let link = if matches!(what, "click" | "over") { w.link_at(&pres, num(a, "x"), num(a, "y")) } else { None };
        let mut open = Value::Null;
        match what {
            "over" => return Ok(json!(link.is_some())),
            "click" if link.is_some() => {
                let Some(link) = link else { return Ok(Value::Null) };
                match w.at.follow_link(&pres, &link, w.before) {
                    LinkJump::Show(act) => {
                        self.enter(act, &pres, false);
                    }
                    LinkJump::Open(url) => open = json!(url),
                    LinkJump::Exit => self.leave_show(),
                    LinkJump::None => {}
                }
            }
            "next" | "click" if w.changing => {
                w.changing = false;
                w.since = Instant::now();
                w.still = w.since;
            }
            "next" | "click" => {
                let act = w.at.next(&pres);
                self.enter(act, &pres, true);
            }
            "back" => {
                w.changing = false;
                let act = w.at.prev(&pres);
                self.enter(act, &pres, false);
            }
            "go" => {
                let i = num(a, "slide") as usize;
                w.changing = false;
                let act = w.at.goto(&pres, i);
                self.enter(act, &pres, false);
            }
            "end" => self.leave_show(),
            _ => {
                let t = w.since.elapsed().as_secs_f64();
                if w.changing {
                    let len = pres.slides.get(w.at.slide).and_then(|s| s.transition.as_ref()).map_or(0.0, |t| t.duration_ms as f64 / 1000.0);
                    if t >= len {
                        w.changing = false;
                        w.since = Instant::now();
                        w.still = w.since;
                    }
                } else if w.at.playing {
                    if t >= w.line.step_duration(w.at.step) {
                        let act = w.at.step_done(&pres);
                        self.enter(act, &pres, true);
                    }
                } else if !w.at.ended && w.at.auto_advance_due(&pres, w.still.elapsed().as_secs_f64()) {
                    let act = w.at.next(&pres);
                    self.enter(act, &pres, true);
                }
            }
        }
        if let Some(w) = self.show.as_mut().filter(|w| w.at.slide != was) {
            w.before = Some(was);
        }
        Ok(open)
    }

    fn slow_parts(&mut self) -> Map<String, Value> {
        let mut m = Map::new();
        let doc = self.s.execute("document.inspect", &Value::Null).unwrap_or(Value::Null);
        let Ok(d) = self.s.doc() else { return m };
        let secs: Vec<f64> = d
            .doc
            .slides
            .iter()
            .map(|s| {
                // speaking time: 150 words a minute, from the notes
                let words = s.notes.text().split_whitespace().count();
                words as f64 * 0.4
            })
            .collect();
        let slides: Vec<Value> = doc
            .get("slides")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .zip(&secs)
            .map(|(s, t)| {
                let mut s = s.clone();
                s["seconds"] = json!(t);
                if let Some(o) = s.as_object_mut() {
                    o.remove("shapes");
                }
                s
            })
            .collect();
        m.insert("slides".into(), json!(slides));
        let place = |id: &deckcraft_model::SlideId| d.doc.slides.iter().position(|s| s.id == *id);
        m.insert("sections".into(), d.doc.sections.iter().map(|s| json!({ "name": s.name, "slides": s.slides.iter().filter_map(place).collect::<Vec<_>>() })).collect());
        let g = &d.doc.show;
        m.insert(
            "setup".into(),
            json!({ "type": g.show_type, "loop": g.loop_until_esc, "still": g.without_animation, "timed": g.use_timings, "range": g.range, "custom": g.custom_show,
                    "shows": d.doc.custom_shows.iter().map(|c| json!({ "name": c.name, "slides": c.slides.iter().filter_map(place).collect::<Vec<_>>() })).collect::<Vec<_>>() }),
        );
        m.insert("deck".into(), json!({ "layouts": doc["layouts"], "theme": doc["theme"], "fonts": doc["fonts"], "scheme": self.s.doc().ok().and_then(|d| d.doc.masters.first()).and_then(|m| builtin_color_schemes().into_iter().find(|c| c.colors == m.theme.colors.colors)).map(|c| c.name), "size": doc["slideSize"], "seconds": secs.iter().sum::<f64>() }));
        m
    }

    /// The colors the deck has now (its theme's, or the scheme picked for it), as design.themes gives them.
    fn colors(&self) -> Value {
        self.s.doc().ok().and_then(|d| d.doc.masters.first()).map_or(Value::Null, |m| m.theme.colors.colors.iter().map(|c| json!(format!("#{}", c.hex()))).collect())
    }
}

impl Deck {
    /// What `format.state` leaves out of the chosen text: its color, where it stands in its box, and
    /// how the two are fitted to each other.
    fn text_look(&self) -> Option<Map<String, Value>> {
        let d = self.s.doc().ok()?;
        let ctx = resolve::Ctx::for_slide(&d.doc, d.current_slide()?)?;
        let sel = d.selection.text.as_ref().filter(|t| !t.notes);
        let shape = match sel {
            Some(t) => d.shape(t.shape)?,
            None => d.selected_shapes().first().copied()?,
        };
        let (body, anchor) = match (&shape.kind, sel.and_then(|t| t.cell)) {
            (ShapeKind::Table(t), at) => {
                let (r, c) = at.unwrap_or((0, 0));
                let cell = t.cell(r, c)?;
                (&cell.text, cell.anchor)
            }
            _ => (shape.text.as_ref()?, resolve::body(&ctx, shape).anchor),
        };
        let at = sel.map_or((0, 0), |t| t.ordered().0);
        let props = edit::props_at(body, if sel.is_none_or(|t| t.is_range()) { (at.0, at.1 + 1) } else { at });
        let c = resolve::text_color(&ctx, &resolve::run(&ctx, shape, body.paragraphs.get(at.0)?, &props));
        let fit = match resolve::body(&ctx, shape).autofit {
            Some(AutoFit::Shrink { .. }) => "shrink",
            Some(AutoFit::Shape) => "resize",
            _ => "none",
        };
        let b = resolve::body(&ctx, shape);
        let r = &props;
        let mut look = json!({
            "highlight": r.highlight, "shadow": r.shadow.is_some(), "outline": r.outline.is_some(), "spacing": r.spacing.unwrap_or(0.0), "caps": r.caps, "kind": r.underline,
            "columns": b.columns.unwrap_or(1), "gap": b.col_spacing.unwrap_or(0.0), "warp": b.warp, "dir": b.vert, "wrap": b.wrap.unwrap_or(true),
            "margins": [b.inset_l.unwrap_or(7.2), b.inset_t.unwrap_or(3.6), b.inset_r.unwrap_or(7.2), b.inset_b.unwrap_or(3.6)],
        });
        if let (Some(l), Some(p)) = (look.as_object_mut(), body.paragraphs.get(at.0)) {
            let p = &p.props;
            l.insert("before".into(), json!(p.space_before));
            l.insert("after".into(), json!(p.space_after));
            l.insert("rtl".into(), json!(p.rtl.unwrap_or(false)));
        }
        let mut all = json!({ "color": format!("#{:02x}{:02x}{:02x}", c.r, c.g, c.b), "anchor": anchor.map_or(json!("top"), |a| json!(a)), "autofit": fit });
        all.as_object_mut()?.append(look.as_object_mut()?);
        all.as_object().cloned()
    }
}

/// The gallery picks a shape looks like now: a pick is worn when picking it again would change nothing.
fn worn(s: &Shape) -> Value {
    let picture = if let ShapeKind::Picture { fill } = &s.kind {
        let style = PICTURE_STYLES.iter().find(|id| {
            let mut t = s.clone();
            cmd::picture_style::apply(&mut t, id) && (&t.geom, &t.line, &t.effects, t.xfrm.map(|x| x.rot)) == (&s.geom, &s.line, &s.effects, s.xfrm.map(|x| x.rot))
        });
        let tint = cmd::recolor::presets().into_iter().map(|p| p.0).find(|id| {
            let mut a = fill.adjust.clone();
            id != "none" && cmd::recolor::apply(&mut a, id) && a == fill.adjust
        });
        json!({ "style": style, "tint": tint })
    } else {
        Value::Null
    };
    let quick = s.style.as_ref().and_then(|st| (0..42).find(|i| { let (a, f, l) = cmd::shape::quick_style_for(*i); &a == st && f == s.fill && l == s.line && s.effects.is_none() }));
    json!({ "picture": picture, "quick": quick })
}

/// Which of the border buttons describes the lines of the cells that are selected: "" for some other set.
fn lines(t: &Table, ((a, b), (c, d)): ((usize, usize), (usize, usize))) -> &'static str {
    let (r0, r1, c0, c1) = (a.min(c), a.max(c), b.min(d), b.max(d));
    // left, right, top, bottom, and what is inside: whether all of them have a line, whether any, whether all have been cleared
    let (mut all, mut any, mut clear) = ([true; 5], [false; 5], true);
    for r in r0..=r1 {
        for c in c0..=c1 {
            let Some(cell) = t.cell(r, c) else { continue };
            for (side, edge) in [c == c0, c == c1, r == r0, r == r1].into_iter().enumerate() {
                let has = cell.borders[side].as_ref().is_some_and(|l| *l != Line::none());
                let k = if edge { side } else { 4 };
                all[k] &= has;
                any[k] |= has;
                clear &= cell.borders[side] == Some(Line::none());
            }
        }
    }
    let one = (r0, c0) == (r1, c1);
    match (all, any) {
        _ if clear => "none",
        ([true, true, true, true, true], _) if any[4] || one => "all",
        ([true, true, true, true, _], [.., false]) => "outside",
        ([.., true], [false, false, false, false, true]) => "inside",
        (_, [true, false, false, false, false]) if all[0] => "left",
        (_, [false, true, false, false, false]) if all[1] => "right",
        (_, [false, false, true, false, false]) if all[2] => "top",
        (_, [false, false, false, true, false]) if all[3] => "bottom",
        _ => "",
    }
}

impl App for Deck {
    const NAME: &'static str = "slides";
    const EXT: &'static str = "pptx";

    fn new() -> Self {
        let mut s = Session::with_new();
        // the copies for after a crash are this library's to keep
        s.recovery_dir = None;
        if let Ok(me) = std::env::var("USER") {
            let mut c = me.chars();
            s.prefs.author = c.next().map(|f| f.to_uppercase().collect::<String>() + c.as_str()).unwrap_or_default();
        }
        Deck { s, title: "Untitled".into(), show: None, says: None, slow: None, bench: None, slid: None }
    }

    fn ask(&mut self, what: &str, a: &Value) -> Result<Value, String> {
        match what {
            "run" => {
                let id = text(a, "id").ok_or("no command")?.to_string();
                let p = if a.get("params").is_some_and(Value::is_object) { js(a, "params") } else { json!({}) };
                if a.get("again").is_none() { self.run(&id, p) } else { self.slide_on(&id, p, yes(a, "again")) }
            }
            "press" => self.pointer(
                match num(a, "count") as u32 {
                    2 => PointerKind::DoubleClick,
                    n if n > 2 => PointerKind::TripleClick,
                    _ if yes(a, "right") => PointerKind::ContextClick,
                    _ => PointerKind::Down,
                },
                a,
            ),
            "drag" => self.pointer(PointerKind::Drag, a),
            "release" => self.pointer(PointerKind::Up, a),
            "hover" => self.pointer(PointerKind::Move, a),
            "key" => {
                let m = Mods { shift: yes(a, "shift"), alt: yes(a, "alt"), cmd: yes(a, "ctrl") };
                let r = self.s.key(text(a, "key").unwrap_or(""), m);
                self.heard();
                r.map_err(|e| e.to_string())
            }
            "type" => {
                // with something selected but no caret: a table's words go into the chosen cell or its
                // first, and what holds no text (a picture, a chart) takes none
                let d = self.s.doc().map_err(|e| e.to_string())?;
                if d.selection.text.is_none()
                    && let [s] = d.selected_shapes().as_slice()
                {
                    match s.kind {
                        ShapeKind::Table(_) => {
                            let (id, (r, c)) = (s.id, d.selection.cells.map_or((0, 0), |c| c.1));
                            self.run("text.edit", json!({ "id": id, "cell": [r, c] }))?;
                            self.run("text.selectAll", json!({}))?;
                        }
                        ShapeKind::Shape | ShapeKind::Connector { .. } => {}
                        _ => return Ok(Value::Null),
                    }
                }
                let r = self.s.type_text(text(a, "text").unwrap_or(""));
                self.heard();
                r.map_err(|e| e.to_string())
            }
            "tool" => {
                let kind = match text(a, "kind") {
                    Some("shape") => ToolKind::Shape { preset: text(a, "preset").unwrap_or("rect").into() },
                    Some("text") => ToolKind::TextBox,
                    Some("ink") => ToolKind::Ink { mode: text(a, "mode").unwrap_or("pen").into(), color: deckcraft_color::Rgba::from_hex(text(a, "color").unwrap_or("#e0483a")).unwrap_or_default(), width: num(a, "width").clamp(0.25, 60.0) },
                    _ => ToolKind::Select,
                };
                self.s.set_tool(kind);
                Ok(Value::Null)
            }
            "show" => self.show(a),
            "copy" => self.run(if yes(a, "cut") { "edit.cut" } else { "edit.copy" }, if yes(a, "slides") { json!({ "scope": "slides" }) } else { json!({}) }),
            "paste" => {
                let mut p = Map::new();
                for k in ["text", "html", "image"] {
                    if let Some(t) = text(a, k) {
                        p.insert(k.into(), json!(t));
                    }
                }
                if let Some(data) = text(a, "image") {
                    return self.run("insert.picture", json!({ "data": data, "name": "Pasted picture.png" }));
                }
                self.run(if yes(a, "plain") { "edit.pasteText" } else { "edit.paste" }, Value::Object(p))
            }
            "icons" => Ok(icons::icons().iter().map(|i| json!({ "name": i.name, "label": i.label, "category": i.category, "path": icons::path_data(i.name) })).collect()),
            "themes" => self.run("design.themes", json!({})),
            _ => Err(format!("slides doesn't know “{what}”")),
        }
    }

    fn state(&mut self) -> Map<String, Value> {
        let Ok(d) = self.s.doc() else { return Map::new() };
        let key = (d.uid, d.revision);
        if self.slow.as_ref().is_none_or(|s| s.0 != key) {
            let mut parts = self.slow_parts();
            let c = self.colors();
            parts.insert("colors".into(), c);
            self.slow = Some((key, parts));
        }
        let mut m = self.slow.as_ref().map(|s| s.1.clone()).unwrap_or_default();
        let mut format = self.s.execute("format.state", &Value::Null).unwrap_or(Value::Null);
        if let (Some(f), Some(more)) = (format.as_object_mut(), self.text_look()) {
            f.extend(more);
        }
        let slide = self.s.execute("slide.inspect", &Value::Null).unwrap_or(Value::Null);
        m.insert("format".into(), format);

        let title = self.title();
        let Ok(d) = self.s.doc() else { return m };
        m.insert(
            "doc".into(),
            json!({ "title": title, "path": d.path, "dirty": d.is_dirty(), "canUndo": !d.history.undo.is_empty(), "canRedo": !d.history.redo.is_empty(),
                    "undo": d.history.undo.last().map(|u| u.label.clone()), "redo": d.history.redo.last().map(|u| u.label.clone()), "missingFonts": d.missing_fonts,
                    "author": self.s.prefs.author, "says": self.says }),
        );
        let sel = &d.selection;
        let mut objects = vec![];
        listed(d.shapes(), 0, &mut objects);
        m.insert("objects".into(), json!(objects));
        let comments = d.current_slide().map(|s| &s.comments).into_iter().flatten().enumerate();
        m.insert(
            "comments".into(),
            comments
                .map(|(i, c)| json!({ "id": i, "author": c.author, "text": c.text, "date": c.date, "x": c.x, "y": c.y, "resolved": c.resolved,
                                      "replies": c.replies.iter().map(|r| json!({ "author": r.author, "text": r.text, "date": r.date })).collect::<Vec<_>>() }))
                .collect(),
        );
        let trim = |k: &str| js(&slide, k);
        let ids: Vec<Value> = sel.slides.iter().map(|i| json!(i)).collect();
        m.insert("slide".into(), json!({ "index": sel.slide, "id": trim("id"), "notes": trim("notes"), "title": trim("title"), "layout": trim("layout"), "background": trim("background"),
                                          "transition": trim("transition"), "animations": trim("animations"), "hidden": trim("hidden"), "chosen": ids, "bare": d.current_slide().is_some_and(|s| !s.show_master_shapes) }));
        m.insert("footer".into(), json!(d.doc.header_footer));

        // what is selected: every box with its angle, and for one object all there is to set
        let mut boxes = vec![];
        let mut one = Value::Null;
        let chosen = d.selected_shapes();
        for s in &chosen {
            let x = cmd::xfrm_of(&d.doc, sel, s);
            let (h, r) = box_handles(&x);
            boxes.push(json!({ "id": s.id, "name": s.name, "x": x.x, "y": x.y, "w": x.w, "h": x.h, "angle": x.rot, "locked": s.locked,
                               "handles": h.iter().map(|p| json!([p.x, p.y])).collect::<Vec<_>>(), "turn": [r.x, r.y] }));
        }
        if let [s] = chosen.as_slice() {
            let shown = slide["shapes"].as_array().and_then(|l| find(l, s.id.0 as u64));
            let place = d.shapes().iter().position(|x| x.id == s.id);
            let at = sel.cells.map(|c| c.1).or(sel.text.as_ref().and_then(|t| t.cell)).unwrap_or((0, 0));
            let img = if let ShapeKind::Picture { fill } = &s.kind { shade_office_bridge::serde_json::to_value(fill).ok() } else { None };
            one = json!({ "id": s.id, "name": s.name, "kind": kind(s), "count": if let ShapeKind::Group { children, .. } = &s.kind { children.len() } else { 0 }, "order": place, "of": d.shapes().len(),
                          "fill": shown.as_ref().map(|v| js(v, "fill")), "line": s.line, "effects": s.effects, "picture": img, "geom": s.geom, "paint": s.fill,
                          "chart": if let ShapeKind::Chart(c) = &s.kind { json!({ "type": c.kind, "title": c.title, "categories": c.categories, "legend": c.legend, "labels": c.data_labels, "grid": c.gridlines,
                                                                                  "series": c.series.iter().map(|s| json!({ "name": s.name, "values": s.values })).collect::<Vec<_>>() }) } else { Value::Null }, "text": s.text.is_some(), "click": s.click.as_ref().map(|l| &l.action), "alt": s.descr,
                          "diagram": s.diagram.as_ref().map(|d| json!({ "style": d.style, "colors": d.colors })), "worn": worn(s), "media": kind(s) == "media",
                          "table": if let ShapeKind::Table(t) = &s.kind { json!({ "style": t.style, "lines": lines(t, sel.cells.map(|c| (c.1, c.2)).or(sel.text.as_ref().and_then(|t| t.cell).map(|c| (c, c))).unwrap_or(((0, 0), (t.n_rows().saturating_sub(1), t.n_cols().saturating_sub(1))))), "headerRow": t.first_row, "totalRow": t.last_row, "firstColumn": t.first_col, "lastColumn": t.last_col, "bandedRows": t.band_row, "bandedColumns": t.band_col, "cols": t.cols, "rows": t.rows.iter().map(|r| r.height).collect::<Vec<_>>(),
                                      "cell": t.cell(at.0, at.1).map(|c| json!({ "fill": c.fill, "anchor": c.anchor, "margins": c.margins, "merged": c.grid_span > 1 || c.row_span > 1, "align": c.text.paragraphs.first().and_then(|p| p.props.align) })) }) } else { Value::Null } });
        }
        let mut caret = Value::Null;
        let mut marks = vec![];
        if let Some(t) = &sel.text {
            if let Some((a, b)) = cmd::text::caret_line(d, t) {
                caret = json!([a.x, a.y, b.x, b.y]);
            }
            if t.is_range()
                && let Some((l, to)) = cmd::text::text_frame(d, t)
            {
                let (a, b) = t.ordered();
                let at = |p: (usize, usize)| deckcraft_text::Pos { para: p.0, ch: p.1 };
                for r in l.selection_rects(at(a), at(b)) {
                    let p = [(r.x0, r.y0), (r.x1, r.y0), (r.x1, r.y1), (r.x0, r.y1)].map(|(x, y)| to * deckcraft_geom::Point::new(x, y));
                    marks.push(json!(p.map(|p| [p.x, p.y])));
                }
            }
        }
        m.insert("sel".into(), json!({ "boxes": boxes, "one": one, "text": sel.text.as_ref().map(|t| t.shape), "range": sel.text.as_ref().is_some_and(|t| t.is_range()), "caret": caret, "marks": marks,
                                        "cells": sel.cells.map(|c| json!([c.1.0, c.1.1, c.2.0, c.2.1])) }));
        let t = &self.s.tool;
        m.insert(
            "tool".into(),
            json!({ "kind": t.kind, "marquee": t.marquee.map(|r| [r.x0, r.y0, r.width(), r.height()]), "preview": t.preview.map(|x| [x.x, x.y, x.w, x.h]),
                    "guides": t.guides.iter().map(|g| json!([g.vertical, g.pos, g.from, g.to])).collect::<Vec<_>>(), "hover": t.hover, "points": t.edit_points,
                    "ink": t.ink_preview.iter().map(|p| json!([p.0, p.1])).collect::<Vec<_>>(), "path": t.path_preview.iter().map(|p| json!([p.x, p.y])).collect::<Vec<_>>() }),
        );
        m.insert(
            "show".into(),
            match &self.show {
                Some(w) => json!({ "on": true, "slide": w.at.slide, "ended": w.at.ended, "moving": w.changing || w.at.playing,
                                   "timed": !w.at.ended && w.at.advance_after(&d.doc).is_some() }),
                None => json!({ "on": false }),
            },
        );
        m
    }

    fn stamp(&mut self, w: &Want) -> Option<u64> {
        let d = self.s.doc().ok()?;
        let looks = |i: usize| {
            // slides are shared until they change; so is everything they inherit
            let s = d.doc.slides.get(i).map(|s| Arc::as_ptr(s) as usize);
            let m: Vec<usize> = d.doc.masters.iter().map(|m| Arc::as_ptr(m) as usize).collect();
            hash((s, m, d.doc.media.len(), i, d.doc.slide_size.width.to_bits(), d.doc.slide_size.height.to_bits()))
        };
        match text(&w.arg, "what").unwrap_or("slide") {
            "thumb" => {
                let id = num(&w.arg, "id") as u64;
                let i = d.doc.slides.iter().position(|s| s.id.0 as u64 == id)?;
                Some(hash((looks(i), num(&w.arg, "width").to_bits())))
            }
            "try" => {
                let i = if yes(&w.arg, "here") { d.selection.slide } else { 0 };
                Some(hash((looks(i), w.arg.to_string())))
            }
            "show" => {
                let v = self.show.as_ref()?;
                let t = if v.changing || v.at.playing { v.since.elapsed().as_nanos() as u64 } else { 0 };
                Some(hash((looks(v.at.slide), v.at.step, v.at.ended, v.changing, t, num(&w.arg, "w").to_bits(), num(&w.arg, "h").to_bits())))
            }
            _ => {
                let i = d.selection.slide;
                d.doc.slides.get(i)?;
                Some(hash((looks(i), num(&w.arg, "scale").to_bits(), d.selection.text.as_ref().map(|t| t.shape))))
            }
        }
    }

    fn draw(&mut self, wants: &[&Want]) -> Vec<Option<Picture>> {
        let Ok(d) = self.s.doc() else { return wants.iter().map(|_| None).collect() };
        let doc = &d.doc;
        let mut tries = std::collections::HashMap::new();
        for w in wants.iter().filter(|w| text(&w.arg, "what") == Some("try")) {
            let bench = self.bench.get_or_insert_with(Session::with_new);
            let at = if yes(&w.arg, "here") { d.selection.slide } else { 0 };
            if let Some(t) = trial::prepare(bench, doc, at, w) {
                tries.insert(w.key.clone(), t);
            }
        }
        let (sw, sh) = (doc.slide_size.width.max(1.0), doc.slide_size.height.max(1.0));
        let most = MOST / sw.max(sh);
        let editing = d.selection.text.as_ref().map(|t| t.shape);
        let slide = d.selection.slide;
        let show = &self.show;
        let threads = (std::thread::available_parallelism().map_or(4, |n| n.get()) / wants.len().max(1)).clamp(1, 8) as u16;
        let one = |w: &Want| match text(&w.arg, "what").unwrap_or("slide") {
            "thumb" => {
                let id = num(&w.arg, "id") as u64;
                let i = doc.slides.iter().position(|s| s.id.0 as u64 == id)?;
                picture(render_slide(doc, i, &RenderOpts { scale: (num(&w.arg, "width") / sw).clamp(0.02, most), threads: 1, ..Default::default() }))
            }
            "try" => picture(trial::draw(tries.get(&w.key)?, w)?),
            "show" => {
                let v = show.as_ref()?;
                let scale = (num(&w.arg, "w") / sw).min(num(&w.arg, "h") / sh).clamp(0.05, most);
                let t = v.since.elapsed().as_secs_f64();
                if v.changing {
                    let len = doc.slides.get(v.at.slide)?.transition.as_ref().map_or(1.0, |t| t.duration_ms as f64 / 1000.0).max(0.001);
                    // half the pixels while everything moves keeps it smooth on a big screen
                    return picture(render_transition(doc, v.at.slide, (t / len).min(1.0), &RenderOpts { scale: scale * 0.6, threads, ..Default::default() }));
                }
                let (line, step) = (&v.line, v.at.step);
                let t = if v.at.playing { t } else { 0.0 };
                let still = doc.show.without_animation || line.is_empty();
                let state = |id| {
                    if still {
                        return ShapeState::default();
                    }
                    let paras = line.paragraph_targets(id).into_iter().map(|p| (p, ParaState::from(line.state(id, Some(p), step, t)))).collect();
                    ShapeState { paras, ..ShapeState::from(line.state(id, None, step, t)) }
                };
                picture(render_slide(doc, v.at.slide, &RenderOpts { scale, state: Some(&state), threads, ..Default::default() }))
            }
            _ => picture(render_slide(doc, slide, &RenderOpts { scale: num(&w.arg, "scale").clamp(0.05, most), edit: true, editing_text: editing, threads, ..Default::default() })),
        };
        let jobs = std::thread::available_parallelism().map_or(4, |n| n.get()).min(8);
        let mut out = vec![];
        for some in wants.chunks(jobs) {
            std::thread::scope(|sc| {
                let run: Vec<_> = some.iter().map(|w| sc.spawn(|| one(w))).collect();
                out.extend(run.into_iter().map(|j| j.join().ok().flatten()));
            });
        }
        out
    }

    fn create(&mut self, a: &Value) -> Result<Value, String> {
        let r = self.run("file.new", text(a, "template").map(|t| json!({ "template": t })).unwrap_or(json!({})))?;
        self.only_this();
        self.title = "Untitled".into();
        Ok(r)
    }

    fn open(&mut self, path: &str, _: &Value) -> Result<Value, String> {
        let r = self.run("file.open", json!({ "path": path }))?;
        self.only_this();
        Ok(r)
    }

    fn save(&mut self, path: Option<&str>, a: &Value) -> Result<Value, String> {
        self.for_file(|k| match path {
            Some(p) if yes(a, "copy") => k.run("file.export", json!({ "path": p, "all": true })),
            Some(p) => k.run("file.saveAs", json!({ "path": p })),
            None => k.run("file.save", json!({})),
        })
    }

    fn copy_to(&mut self, path: &Path) -> Result<(), String> {
        let r = self.for_file(|k| k.run("file.saveBytes", json!({ "format": "pptx" })))?;
        let bytes = r.get("data").and_then(Value::as_str).and_then(cmd::base64_decode).ok_or("no copy")?;
        std::fs::write(path, bytes).map_err(|e| e.to_string())
    }

    fn adopt(&mut self, path: Option<&str>, title: &str) {
        self.title = title.into();
        if let Ok(d) = self.s.doc_mut() {
            d.path = path.map(Into::into);
            d.title = title.into();
            // nothing on disk matches it yet
            d.saved_doc = Arc::new(Presentation::default());
        }
    }

    fn path(&self) -> Option<String> {
        self.s.doc().ok()?.path.clone()
    }
    fn title(&self) -> String {
        self.path().and_then(|p| Path::new(&p).file_stem().map(|s| s.to_string_lossy().into_owned())).unwrap_or_else(|| self.title.clone())
    }
    fn dirty(&self) -> bool {
        self.s.doc().is_ok_and(|d| d.is_dirty())
    }
    fn rev(&self) -> u64 {
        self.s.doc().map(|d| hash((d.uid, d.revision))).unwrap_or(0)
    }
}

/// A picture's own bytes with its colors made stronger or weaker, as DeckCraft shows them.
fn saturated(bytes: &[u8], by: f64) -> Option<Vec<u8>> {
    let kind = image::guess_format(bytes).ok()?;
    let mut img = image::load_from_memory(bytes).ok()?.to_rgba8();
    for p in img.pixels_mut() {
        let [r, g, b, _] = p.0.map(f64::from);
        let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        for c in &mut p.0[..3] {
            *c = (gray + (f64::from(*c) - gray) * by).round().clamp(0.0, 255.0) as u8;
        }
    }
    let mut out = std::io::Cursor::new(vec![]);
    if kind == image::ImageFormat::Jpeg {
        let rgb = image::DynamicImage::ImageRgba8(img).to_rgb8();
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, 92).encode_image(&rgb).ok()?;
    } else {
        img.write_to(&mut out, image::ImageFormat::Png).ok()?;
    }
    Some(out.into_inner())
}

/// A shape in `slide.inspect`'s tree.
fn find(list: &[Value], id: u64) -> Option<Value> {
    list.iter().find_map(|s| if s["id"].as_u64() == Some(id) { Some(s.clone()) } else { s["children"].as_array().and_then(|c| find(c, id)) })
}

impl Deck {
    /// Saves with what the file has no word for written into the pictures: DeckCraft leaves out how
    /// strong their colors are. The presentation that stays open keeps the setting.
    fn for_file(&mut self, save: impl FnOnce(&mut Self) -> Result<Value, String>) -> Result<Value, String> {
        fn strong(shapes: &mut [Shape], put: &mut dyn FnMut(&mut deckcraft_model::style::PictureFill)) {
            for s in shapes {
                match &mut s.kind {
                    ShapeKind::Picture { fill } if fill.adjust.saturation.is_some_and(|v| v != 1.0) => put(fill),
                    ShapeKind::Group { children, .. } => strong(children, put),
                    _ => {}
                }
            }
        }
        let was = self.s.doc().map_err(|e| e.to_string())?.doc.clone();
        let mut doc = (*was).clone();
        let mut made: Vec<(deckcraft_model::MediaId, u64, deckcraft_model::MediaId)> = vec![];
        let mut slides = std::mem::take(&mut doc.slides);
        for slide in &mut slides {
            strong(&mut Arc::make_mut(slide).shapes, &mut |fill| {
                let by = fill.adjust.saturation.unwrap_or(1.0);
                let new = made.iter().find(|m| m.0 == fill.media && m.1 == by.to_bits()).map(|m| m.2).or_else(|| {
                    let m = doc.media.iter().find(|m| m.id == fill.media)?;
                    let (name, bytes) = (m.name.clone(), saturated(&m.data, by)?);
                    let kind = if image::guess_format(&bytes).ok()? == image::ImageFormat::Jpeg { "image/jpeg" } else { "image/png" };
                    let name = format!("{}.{}", name.rsplit_once('.').map_or(name.as_str(), |n| n.0), &kind[6..]);
                    doc.add_media(&name, kind, bytes)
                });
                if let Some(new) = new {
                    made.push((fill.media, by.to_bits(), new));
                    fill.media = new;
                    fill.adjust.saturation = None;
                }
            });
        }
        if made.is_empty() {
            return save(self);
        }
        doc.slides = slides;
        self.s.doc_mut().map_err(|e| e.to_string())?.doc = Arc::new(doc);
        let r = save(self);
        if let Ok(d) = self.s.doc_mut() {
            // saved as it was handed over: then what is open is what is saved
            if Arc::ptr_eq(&d.doc, &d.saved_doc) {
                d.saved_doc = was.clone();
            }
            d.doc = was;
        }
        r
    }

    /// One presentation a window: whatever was open before the newest one goes.
    fn only_this(&mut self) {
        let keep = self.s.doc().map(|d| d.uid).unwrap_or(0);
        while let Some(i) = self.s.documents().iter().position(|d| d.uid != keep) {
            self.s.close_document(i);
        }
        self.show = None;
        self.says = None;
    }
}
