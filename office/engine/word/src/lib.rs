//! WordCraft's engine for shade-write: the document as pages of pixels, and what the window draws
//! over and beside them (caret, selection, outline, comments, styles) as JSON.
//!
//! asks: run {id, params} · press/drag {page, x, y, count, shift} · key {key, ctrl, shift} ·
//! type {text} · find {text, …} · paste {text, html, rtf, image} · go {pos} · paper {color} · link {page, x, y}
//! pictures: page {page, scale} · try {width, run}: what a design would make of a few lines

use std::collections::HashMap;
use std::path::Path as FsPath;
use std::sync::Arc;

use shade_office_bridge::serde_json::{Map, Value, json};
use shade_office_bridge::{App, Picture, Want, hash, num, office, text, yes};
use wordcraft_doc::para::{InlineObject, OBJ, Paragraph};
use wordcraft_doc::props::{LineSpacing, Rgb, TextColor};
use wordcraft_doc::wordart::art_style;
use wordcraft_doc::{Block, Path, Pos, StoryRef};
use wordcraft_engine::Session;
use wordcraft_geom::Rect;
use wordcraft_layout::{DocLayout, Placed};
use wordcraft_render::{RenderOptions, render_page};

/// The text effects the panel offers.
const ART: [&str; 8] = ["solid", "outlined", "hollow", "gradient", "shadowed", "glowing", "reflected", "sunset"];
const CREAM: Rgb = Rgb(0xf5, 0xf4, 0xee);

pub struct Word {
    s: Session,
    title: String,
    paper: &'static str,
    /// What a drag goes on from: the unit a double or triple click took, and the word or paragraph itself.
    grab: Option<(&'static str, Pos, Pos)>,
    story: StoryRef,
    find: Value,
    found: Vec<(Pos, Pos)>,
    at: usize,
    /// Parts that only change with the text, and the revision they were made from.
    slow: Option<((u64, u64), Map<String, Value>)>,
    /// Which document this is: a new one may start at a revision the last one had.
    docs: u64,
    heads: Vec<(Pos, u8)>,
    /// Where the panels' previews are made.
    bench: Option<Session>,
    /// Where the undo history stood before the drag on a slider that is going on.
    slid: Option<u64>,
    /// What was done to a picture's light, color and look, by the bitmap that came of it: the document
    /// keeps only that bitmap. (The bitmap itself too: after an undo its name can be another's.)
    pics: HashMap<String, (Arc<Vec<u8>>, Value)>,
}

office!(Word);

fn js<T: shade_office_bridge::serde_json::value::Index>(v: &Value, k: T) -> Value {
    v.get(k).cloned().unwrap_or(Value::Null)
}
/// Where there is ink on a white page, at one pixel a point.
fn inky(r: &wordcraft_render::Rendered) -> Option<Rect> {
    let wide = r.width as usize;
    let (mut x0, mut y0, mut x1, mut y1) = (wide, usize::MAX, 0, 0);
    for (i, p) in r.pixels.chunks_exact(4).enumerate() {
        if p[..3].iter().any(|c| *c < 250) {
            let (x, y) = (i % wide, i / wide);
            (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x), y1.max(y));
        }
    }
    (x1 >= x0 && y1 >= y0).then(|| Rect::new(x0 as f32, y0 as f32, (x1 - x0 + 1) as f32, (y1 - y0 + 1) as f32))
}

/// `cw` × `ch` pixels around a place in a picture, as far as the picture goes.
fn cut(px: &[u8], w: u32, h: u32, x: f32, y: f32, cw: u32, ch: u32) -> Picture {
    let (cw, ch) = (cw.clamp(1, w), ch.clamp(1, h));
    let from = |mid: f32, n: u32, all: u32| ((mid - n as f32 / 2.0).max(0.0) as u32).min(all - n);
    let (x, y) = (from(x, cw, w), from(y, ch, h));
    let rgba = (y..y + ch).flat_map(|v| { let at = ((v * w + x) * 4) as usize; px[at..at + cw as usize * 4].iter().copied() }).collect();
    Picture { w: cw, h: ch, rgba }
}
fn hex(v: &Value, k: &str) -> [f32; 3] {
    let n = text(v, k).and_then(|s| u32::from_str_radix(s.trim_start_matches('#'), 16).ok()).unwrap_or(0xd7dae0);
    [16, 8, 0].map(|s| ((n >> s) & 255) as f32)
}
/// What was printed on white paper, as ink on glass: black in `ink`, colors in `accent` or in their
/// own hue made light, white not there at all.
fn inked(mut p: Picture, ink: [f32; 3], accent: Option<[f32; 3]>) -> Picture {
    for q in p.rgba.chunks_exact_mut(4) {
        let c = [q[0], q[1], q[2]].map(|v| v as f32 / 255.0);
        let (lo, hi) = (c[0].min(c[1]).min(c[2]), c[0].max(c[1]).max(c[2]));
        let a = 1.0 - lo;
        if a < 0.004 {
            q.fill(0);
            continue;
        }
        // how much of a color it is, whatever part of the pixel it covers
        let hue = ((hi - lo) / a * 1.4).min(1.0);
        let own = c.map(|v| 255.0 * (0.42 + 0.58 * (v - lo) / (hi - lo).max(0.004)));
        let to = accent.unwrap_or(own);
        for i in 0..3 {
            q[i] = ((ink[i] + (to[i] - ink[i]) * hue) * a).round() as u8;
        }
        q[3] = (a * 255.0).round() as u8;
    }
    p
}
fn pos_json(p: &Pos) -> Value {
    shade_office_bridge::serde_json::to_value(p).unwrap_or(Value::Null)
}
fn pos_of(v: &Value) -> Option<Pos> {
    shade_office_bridge::serde_json::from_value(v.clone()).ok()
}
fn rect_json(page: usize, r: &Rect) -> Value {
    json!([page, r.x, r.y, r.w, r.h])
}

/// A paragraph as it reads: fields by their results, pictures and marks left out.
fn plain(p: &Paragraph) -> String {
    let mut out = String::with_capacity(p.text.len());
    for (i, c) in p.text.char_indices() {
        if c != OBJ {
            out.push(if c.is_control() { ' ' } else { c });
        } else if let Some(InlineObject::Field { result, .. }) = p.object_at(i) {
            out.push_str(result);
        }
    }
    out.trim().to_string()
}

impl Word {
    fn run(&mut self, id: &str, params: Value) -> Result<Value, String> {
        if id == "arrange.bounds"
            && let Some(r) = self.resize_drawn(&params)
        {
            return r;
        }
        let was = if id.starts_with("picture.") { self.pic().map(|(_, v)| v) } else { None };
        let r = self.s.run(id, &params).map_err(|e| {
            let e = e.to_string();
            e.strip_prefix("not available: ").map(str::to_string).unwrap_or(e)
        });
        self.s.ui_requests.clear();
        if let (Some(was), true) = (was, r.is_ok()) {
            self.note_picture(id, &params, was);
        }
        r
    }

    /// The chosen picture's bitmap, and what was done to it here.
    fn pic(&self) -> Option<(String, Value)> {
        let (_, o) = wordcraft_engine::cmd::objects::object_selection(&self.s)?;
        let InlineObject::Image { media, .. } = o else { return None };
        Some((media.clone(), self.done_to(media)))
    }

    fn done_to(&self, media: &str) -> Value {
        let now = self.s.doc.media.get(media);
        self.pics.get(media).filter(|(b, _)| now.is_some_and(|n| Arc::ptr_eq(n, b))).map_or_else(|| json!({}), |(_, v)| v.clone())
    }

    /// Light, color and transparency each start again from the picture as it was put in, so each takes
    /// the place of the others; effect, style and border go on top of them.
    fn note_picture(&mut self, id: &str, a: &Value, was: Value) {
        let Some((media, _)) = self.pic() else { return };
        let mut v = was;
        match id {
            "picture.corrections" => v = json!({ "light": a }),
            "picture.color" => v = json!({ "color": a }),
            "picture.transparency" => v = json!({ "clear": a["percent"] }),
            "picture.effects" => v["effect"] = a["effect"].clone(),
            "picture.style" => {
                v["style"] = a["style"].clone();
                v["border"] = Value::Null;
            }
            "picture.border" => v["border"] = a["color"].clone(),
            "picture.removeBackground" | "picture.compress" => {}
            "picture.reset" | "picture.change" => v = json!({}),
            _ => return,
        }
        if let Some(b) = self.s.doc.media.get(&media) {
            self.pics.insert(media, (b.clone(), v));
        }
    }

    /// A chart or diagram in another size, which WordCraft has no command for: a new one is put in its
    /// place (that is the step to undo), then what it was, drawn again at that size. None: it isn't one.
    fn resize_drawn(&mut self, a: &Value) -> Option<Result<Value, String>> {
        let (pos, was) = wordcraft_engine::cmd::objects::object_selection(&self.s).map(|(p, o)| (p, o.clone()))?;
        let InlineObject::Graphic { graphic, .. } = &was else { return None };
        let id = if graphic.chart.is_some() { "insert.chart" } else if graphic.smart_art.is_some() { "insert.smartArt" } else { return None };
        let (w, h, _) = was.frame()?;
        let of = |k: &str, now: f32| a.get(k).and_then(Value::as_f64).map_or(now, |v| (v as f32).clamp(24.0, 1400.0));
        let (w, h) = (of("width", w), of("height", h));
        if let Err(e) = self.run(id, if id == "insert.chart" { json!({ "type": "column", "width": w, "height": h }) } else { json!({ "layout": "process", "width": w, "height": h }) }) {
            return Some(Err(e));
        }
        let mut o = was;
        o.set_size(w, h);
        if id == "insert.chart" { wordcraft_engine::cmd::chart::redraw(&mut o, &self.s.doc.settings.theme_colors) } else { wordcraft_engine::cmd::smart_art::redraw(&mut o, &self.s.doc.settings.theme_colors) }
        if let Ok(p) = self.s.doc.para_mut(pos.story, &pos.path) {
            if let Some(x) = p.object_at_mut(pos.off) {
                *x = o;
            }
            p.touch();
        }
        self.s.relayout();
        self.s.sel.focus = Pos { off: pos.off + wordcraft_doc::para::OBJ.len_utf8(), ..pos.clone() };
        self.s.sel.anchor = pos;
        Some(Ok(json!({ "width": w, "height": h })))
    }

    fn pages(&mut self, wants: &[&Want]) -> Vec<Option<Picture>> {
        let l = self.s.layout();
        let doc = &self.s.doc;
        let mut o = RenderOptions { paper: if self.paper == "cream" { CREAM } else { Rgb::WHITE }, dark: self.paper == "dark", hinting: false, ..Default::default() };
        o.display.markup = self.s.view.show_markup;
        o.display.marks = self.s.view.marks;
        o.display.revisions = self.s.prefs.markup.clone();
        o.display.placeholders = true;
        o.display.dim_header = !self.s.in_header_footer();
        o.display.dim_body = self.s.in_header_footer();
        std::thread::scope(|sc| {
            let jobs: Vec<_> = wants
                .iter()
                .map(|w| {
                    let (l, o) = (&l, &o);
                    sc.spawn(move || {
                        let page = l.pages.get(num(&w.arg, "page") as usize)?;
                        let r = render_page(doc, page, num(&w.arg, "scale") as f32, o);
                        Some(Picture { w: r.width, h: r.height, rgba: r.pixels })
                    })
                })
                .collect();
            jobs.into_iter().map(|j| j.join().ok().flatten()).collect()
        })
    }

    /// A small page in the document's own styles, for what `run` would do to it.
    fn trial(&mut self, w: &Want) -> Option<Picture> {
        let bench = self.bench.get_or_insert_with(|| Session::new(Default::default()));
        let mut d = wordcraft_doc::Document::new();
        d.styles = self.s.doc.styles.clone();
        d.settings = self.s.doc.settings.clone();
        let line = |t: &str, style: &str| Block::Para(Paragraph::with_text(t, Default::default()).styled(style));
        d.body = vec![
            line("Night sky", "Title"),
            line("What is up there", "Heading1"),
            line("Galaxies, gas and light trace the same dark matter in different ways, and each fills in what the others miss.", "Normal"),
            line("How it is seen", "Heading2"),
            line("Counting halos of each mass comes first; how strongly they cluster follows from it.", "Normal"),
        ]
        .into_iter()
        .map(std::sync::Arc::new)
        .collect();
        // `equation`: that alone, as wide as it is, in a picture `aspect` times as wide as high
        let math = text(&w.arg, "equation");
        // `word`: that alone, chosen, and what `run` makes of it; `put`: what `run` puts in an empty page
        let word = text(&w.arg, "word").or(if yes(&w.arg, "put") { Some("") } else { None });
        if math.is_some() || word.is_some() {
            d.body.truncate(1);
            d.body[0] = std::sync::Arc::new(line(word.unwrap_or(""), "Normal"));
        }
        let p = &mut d.last_section;
        (p.page_w, p.page_h, p.margin_top, p.margin_bottom, p.margin_left, p.margin_right) = if math.is_some() { (1000.0, 400.0, 150.0, 0.0, 22.0, 22.0) } else if word.is_some() { (700.0, 700.0, 150.0, 0.0, 100.0, 100.0) } else { (270.0, 210.0, 16.0, 0.0, 22.0, 22.0) };
        bench.doc = d;
        bench.reset_history();
        // (the caret of the picture before this one may stand where there is nothing now)
        bench.sel = Default::default();
        bench.page_hint = 0;
        if word.is_some_and(|t| !t.is_empty()) {
            bench.run("select.all", &Value::Null).ok()?;
            bench.run("format.size", &json!({ "size": 60 })).ok()?;
        }
        for r in w.arg.get("run").and_then(Value::as_array).into_iter().flatten() {
            bench.run(r.get(0)?.as_str()?, &js(r, 1)).ok()?;
        }
        if let Some(e) = math {
            bench.run("insert.equation", &json!({ "linear": e })).ok()?;
        }
        bench.ui_requests.clear();
        let l = bench.layout();
        let o = RenderOptions { paper: Rgb::WHITE, hinting: false, ..Default::default() };
        // in the panel's ink on nothing, where the panel's own ground is the paper: { ink, accent }; no accent: colors stay as they are, lightened
        let shade = |p: Picture| if let Some(v) = w.arg.get("shade") { inked(p, hex(v, "ink"), text(v, "accent").map(|_| hex(v, "accent"))) } else { p };
        let scale = |wide: f32| (num(&w.arg, "width") as f32 / wide).clamp(0.1, 4.0);
        if word.is_some() {
            // as large as it goes in a picture `aspect` times as wide as high
            let b = match wordcraft_engine::cmd::objects::object_selection(bench).and_then(|(p, _)| l.object(&p, 0)) {
                Some(o) => o.rect,
                // nothing is left chosen after some: then it is all the ink there is
                None if yes(&w.arg, "put") => inky(&render_page(&bench.doc, l.pages.first()?, 1.0, &o))?,
                None => {
                    let (a, b) = bench.sel.ordered();
                    l.selection_rects(&bench.doc, &a, &b, 0).first()?.1
                }
            };
            let (cw, ch) = (num(&w.arg, "width"), num(&w.arg, "width") / num(&w.arg, "aspect").max(1.0));
            let k = (cw as f32 / (b.w * 1.16)).min(ch as f32 / (b.h * 1.16)).clamp(0.1, 4.0);
            let r = render_page(&bench.doc, l.pages.first()?, k, &o);
            return Some(shade(cut(&r.pixels, r.width, r.height, (b.x + b.w / 2.0) * k, (b.y + b.h / 2.0) * k, cw as u32, ch as u32)));
        }
        if math.is_none() {
            let r = render_page(&bench.doc, l.pages.first()?, scale(270.0), &o);
            return Some(shade(Picture { w: r.width, h: r.height, rgba: r.pixels }));
        }
        // cut out of a page with room for any
        let b = inky(&render_page(&bench.doc, l.pages.first()?, 1.0, &o))?;
        let k = scale((b.w + 28.0).max(210.0));
        let r = render_page(&bench.doc, l.pages.first()?, k, &o);
        Some(shade(cut(&r.pixels, r.width, r.height, (b.x + b.w / 2.0) * k, (b.y + b.h / 2.0) * k, num(&w.arg, "width") as u32, (num(&w.arg, "width") / num(&w.arg, "aspect").max(1.0)) as u32)))
    }

    /// What a new, empty document looks like: a serif set to both edges, headings in its bold and
    /// the ink's own color.
    fn dress(&mut self) {
        const FACE: &str = "Libertinus Serif";
        const INK: Rgb = Rgb(0x1f, 0x1f, 0x1b);
        let d = &mut self.s.doc;
        d.settings.theme_name = "Shade".into();
        d.settings.major_font = FACE.into();
        d.settings.minor_font = FACE.into();
        let sheet = std::sync::Arc::make_mut(&mut d.styles);
        sheet.default_chr.font = Some(FACE.into());
        for st in &mut sheet.styles {
            let level = st.id.strip_prefix("Heading").and_then(|n| n.parse::<usize>().ok());
            if st.chr.font.is_some() || level.is_some() || st.id == "Title" {
                st.chr.font = Some(FACE.into());
            }
            if st.id == "Normal" {
                st.chr.size = Some(12.0);
                st.para.align = Some(wordcraft_doc::Align::Justify);
                st.para.line_spacing = Some(LineSpacing::Multiple(1.15));
                st.para.space_after = Some(8.0);
            }
            if level.is_some() || matches!(st.id.as_str(), "Title" | "Subtitle") {
                st.para.align = Some(wordcraft_doc::Align::Left);
                st.para.line_spacing = Some(LineSpacing::Multiple(1.0));
                st.chr.color = Some(TextColor::Rgb(if st.id == "Subtitle" { Rgb(0x5c, 0x5c, 0x54) } else { INK }));
            }
            if let Some(n) = level {
                let (size, above, below) = [(22.0, 22.0, 6.0), (17.0, 18.0, 4.0), (14.0, 14.0, 3.0)].get(n.saturating_sub(1)).copied().unwrap_or((12.0, 12.0, 2.0));
                (st.chr.size, st.chr.bold, st.chr.italic) = (Some(size), Some(true), Some(n > 4));
                (st.para.space_before, st.para.space_after) = (Some(above), Some(below));
            }
            if st.id == "Title" {
                (st.chr.size, st.chr.bold, st.chr.spacing) = (Some(30.0), Some(true), None);
            }
        }
    }

    /// What the panels show of a chosen object: how a shape is painted, what a chart or a diagram holds.
    fn about(&self, o: &InlineObject) -> Value {
        match o {
            InlineObject::Image { media, crop, alt, .. } => json!({ "kind": "image", "media": media, "crop": crop, "alt": alt, "done": self.done_to(media) }),
            InlineObject::Graphic { graphic, alt, .. } => json!({ "kind": if graphic.chart.is_some() { "chart" } else if graphic.smart_art.is_some() { "diagram" } else { "drawing" }, "chart": graphic.chart, "diagram": graphic.smart_art, "alt": alt }),
            InlineObject::Shape { kind, fill, stroke, stroke_width, effects, extra, story, .. } => json!({ "kind": "shape", "shape": kind, "fill": fill, "stroke": stroke.map(|c| c.hex()), "strokeWidth": stroke_width, "effects": effects,
                "dash": extra.dash, "body": story.and_then(|n| self.s.doc.parts.get(&n)).map(|p| p.body) }),
            _ => json!({ "kind": "group" }),
        }
    }

    /// Which of the style sets the headings have, by what each of them does to a heading ("" when none).
    fn style_set(&self) -> &'static str {
        let (Some(h), plain) = (self.s.doc.styles.get("Heading1"), wordcraft_doc::StyleSheet::builtin()) else { return "" };
        let under = h.para.borders.as_ref().is_some_and(|b| b.bottom.is_some());
        match () {
            _ if h.para.align == Some(wordcraft_doc::Align::Center) => "centered",
            _ if under => "lines",
            _ if h.chr.italic == Some(true) => "casual",
            _ if h.chr.caps == Some(true) => "minimalist",
            _ if h.chr.bold == Some(true) => "basic",
            // the theme gives headings their color and font, whichever set they are from
            _ if plain.get("Heading1").is_some_and(|p| (p.chr.size, p.chr.bold, p.chr.italic, p.chr.caps, p.chr.spacing) == (h.chr.size, h.chr.bold, h.chr.italic, h.chr.caps, h.chr.spacing)) => "default",
            _ => "",
        }
    }

    /// The paragraph spacing the whole document was given, if it is one of those the panel offers.
    fn spacing(&self) -> Option<&'static str> {
        let p = &self.s.doc.styles.default_para;
        let Some(LineSpacing::Multiple(line)) = p.line_spacing else { return None };
        let now = (p.space_before.unwrap_or(0.0), p.space_after.unwrap_or(0.0), line);
        [("none", (0.0, 0.0, 1.0)), ("compact", (0.0, 4.0, 1.0)), ("tight", (0.0, 6.0, 1.15)), ("open", (0.0, 10.0, 1.15)), ("relaxed", (0.0, 6.0, 1.5)), ("double", (0.0, 8.0, 2.0))].into_iter().find(|k| k.1 == now).map(|k| k.0)
    }

    /// Where the page number stands at the foot of a section's pages, if there is one.
    fn number_at(&self, sect: &wordcraft_doc::SectionProps) -> Option<wordcraft_doc::Align> {
        let part = self.s.doc.parts.get(&sect.footers.default?)?;
        part.blocks.iter().find_map(|b| match &**b {
            Block::Para(p) if p.objects.iter().any(|o| matches!(o, InlineObject::Field { instr, .. } if instr.trim_start().starts_with("PAGE"))) => Some(self.s.doc.styles.resolve_para(&p.props).align),
            _ => None,
        })
    }

    fn equation(&mut self) -> Option<Value> {
        self.s.run("equation.get", &Value::Null).ok().filter(|v| yes(v, "editing"))
    }

    fn press(&mut self, a: &Value) -> Result<Value, String> {
        let (page, x, y) = (num(a, "page") as usize, num(a, "x") as f32, num(a, "y") as f32);
        let count = num(a, "count") as u32;
        let layout = self.s.layout();
        self.s.page_hint = page;
        self.grab = None;
        let area = layout.pages.get(page).map(|p| p.body).ok_or("no such page")?;
        // the margins above and below the text hold the header and the footer
        if count == 2 && !self.s.in_header_footer() && (y < area.y || y > area.y + area.h) {
            let id = if y < area.y { "insert.editHeader" } else { "insert.editFooter" };
            return self.run(id, json!({ "page": page }));
        }
        if count == 2 && self.s.in_header_footer() && y >= area.y && y <= area.y + area.h {
            self.run("insert.closeHeader", json!({}))?;
        }
        let here = self.s.sel.focus.story;
        let story = if self.s.in_header_footer() { here } else { layout.story_at(page, x, y).unwrap_or(StoryRef::Body) };
        if count == 1
            && let Some(o) = layout.object_at_in(page, x, y, 4.0, if self.s.in_header_footer() { here } else { StoryRef::Body })
        {
            let a = Pos { story: o.story, path: o.path.clone(), off: o.off };
            let b = Pos { off: o.off + OBJ.len_utf8(), ..a.clone() };
            self.run("select.range", json!({ "anchor": pos_json(&a), "focus": pos_json(&b) }))?;
            return Ok(json!({ "object": true }));
        }
        if let Some((at, inside)) = layout.equation_hit(page, x, y, story) {
            self.run("caret.set", json!({ "pos": pos_json(&at) }))?;
            let inside = shade_office_bridge::serde_json::to_value(&inside).unwrap_or_default();
            return self.run("equation.edit", json!({ "pos": inside })).map(|_| Value::Null);
        }
        if self.equation().is_some() {
            self.run("equation.exit", json!({}))?;
        }
        let pos = layout.hit(page, x, y, story).ok_or("nothing to put the caret in there")?;
        self.story = story;
        match count {
            0 | 1 => {
                self.run("caret.set", json!({ "pos": pos_json(&pos), "extend": yes(a, "shift") }))?;
            }
            n => {
                self.run("caret.set", json!({ "pos": pos_json(&pos) }))?;
                let (id, unit) = if n == 2 { ("select.word", "word") } else { ("select.paragraph", "paragraph") };
                self.run(id, json!({}))?;
                let (a, b) = self.s.sel.ordered();
                self.grab = Some((unit, a.clone(), b.clone()));
            }
        }
        Ok(Value::Null)
    }

    fn drag(&mut self, a: &Value) -> Result<Value, String> {
        let (page, x, y) = (num(a, "page") as usize, num(a, "x") as f32, num(a, "y") as f32);
        let layout = self.s.layout();
        let Some(pos) = layout.hit(page, x, y, self.story) else { return Ok(Value::Null) };
        self.s.page_hint = page;
        match self.grab.clone() {
            Some((unit, a, b)) => {
                self.run("select.dragUnit", json!({ "unit": unit, "start": pos_json(&a), "end": pos_json(&b), "pos": pos_json(&pos) }))
            }
            None => self.run("caret.set", json!({ "pos": pos_json(&pos), "extend": true })),
        }
        .map(|_| Value::Null)
    }

    fn key(&mut self, a: &Value) -> Result<Value, String> {
        let key = text(a, "key").unwrap_or("");
        let (ctrl, shift, alt) = (yes(a, "ctrl"), yes(a, "shift"), yes(a, "alt"));
        if self.equation().is_some() && !ctrl {
            let go = |d: &str| Some(("equation.move", json!({ "dir": d })));
            let r = match key {
                "Left" => go("left"),
                "Right" => go("right"),
                "Up" => go("up"),
                "Down" => go("down"),
                "Home" => go("home"),
                "End" => go("end"),
                "Tab" => go(if shift { "prev" } else { "next" }),
                "Backspace" => Some(("equation.backspace", json!({}))),
                "Delete" => Some(("equation.delete", json!({}))),
                "Return" => Some(("equation.enter", json!({}))),
                "Escape" => Some(("equation.exit", json!({}))),
                _ => None,
            };
            if let Some((id, p)) = r {
                return self.run(id, p).map(|_| Value::Null);
            }
        }
        if alt && matches!(key, "Up" | "Down") {
            return self.run(if key == "Up" { "para.moveUp" } else { "para.moveDown" }, json!({})).map(|_| Value::Null);
        }
        if key == "Escape" {
            if self.s.in_header_footer() {
                return self.run("insert.closeHeader", json!({})).map(|_| Value::Null);
            }
            return self.run("select.collapse", json!({ "end": true })).map(|_| Value::Null);
        }
        let move_to = match (key, ctrl) {
            ("Left", false) => "caret.left",
            ("Right", false) => "caret.right",
            ("Up", false) => "caret.up",
            ("Down", false) => "caret.down",
            ("Home", false) => "caret.home",
            ("End", false) => "caret.end",
            ("PageUp", _) => "caret.pageUp",
            ("PageDown", _) => "caret.pageDown",
            ("Left", true) => "caret.wordLeft",
            ("Right", true) => "caret.wordRight",
            ("Up", true) => "caret.paraUp",
            ("Down", true) => "caret.paraDown",
            ("Home", true) => "caret.docStart",
            ("End", true) => "caret.docEnd",
            _ => "",
        };
        if !move_to.is_empty() {
            return self.run(move_to, json!({ "extend": shift })).map(|_| Value::Null);
        }
        let id = match (key, ctrl, shift) {
            ("Return", false, false) => "text.newParagraph",
            ("Return", false, true) => "text.lineBreak",
            ("Return", true, false) => "text.pageBreak",
            ("Return", true, true) => "text.columnBreak",
            ("Tab", _, false) => "text.tab",
            ("Tab", _, true) => "text.backTab",
            ("Backspace", false, _) => "text.backspace",
            ("Backspace", true, _) => "text.deleteWordBack",
            ("Delete", false, _) => "text.delete",
            ("Delete", true, _) => "text.deleteWordForward",
            _ => return Ok(Value::Null),
        };
        self.run(id, json!({})).map(|_| Value::Null)
    }

    fn look(&mut self) {
        self.found.clear();
        if text(&self.find, "text").is_none_or(str::is_empty) {
            return;
        }
        let Ok(r) = self.s.run("edit.find", &self.find.clone()) else { return };
        self.s.ui_requests.clear();
        for m in r.get("matches").and_then(Value::as_array).into_iter().flatten() {
            if let (Some(a), Some(b)) = (pos_of(&js(m, "start")), pos_of(&js(m, "end"))) {
                self.found.push((a, b));
            }
        }
    }

    /// The match `step` on from the current one, or the nearest from the caret on for 0.
    fn find_go(&mut self, step: i64) -> Result<Value, String> {
        let n = self.found.len();
        if n == 0 {
            return Ok(json!({ "count": 0 }));
        }
        self.at = if step == 0 {
            let from = self.s.sel.ordered().0.clone();
            self.found.iter().position(|(a, _)| *a >= from).unwrap_or(0)
        } else {
            (self.at as i64 + step).rem_euclid(n as i64) as usize
        };
        let (a, b) = self.found[self.at].clone();
        self.run("select.range", json!({ "anchor": pos_json(&a), "focus": pos_json(&b) }))?;
        Ok(json!({ "count": n, "at": self.at + 1 }))
    }

    /// Outline, figures, sources, comments, styles, counts: made again only when the text changed.
    fn slow_parts(&mut self, l: &DocLayout) -> Map<String, Value> {
        let mut m = Map::new();
        let mut heads = vec![];
        let mut outline = vec![];
        let mut figures = vec![];
        let mut cites: Vec<(Pos, String)> = vec![];
        for (i, b) in self.s.doc.body.iter().enumerate() {
            let Block::Para(p) = &**b else { continue };
            let pos = Pos { story: StoryRef::Body, path: Path::top(i), off: 0 };
            let rp = self.s.doc.styles.resolve_para(&p.props);
            if let Some(level) = rp.outline_level.filter(|l| *l < 9)
                && !p.text.trim().is_empty()
            {
                let piece = l.index.get(&(StoryRef::Body, pos.path.clone())).and_then(|v| v.first()).copied();
                let label = piece.and_then(|(pg, it)| match l.pages.get(pg)?.items.get(it)? {
                    Placed::Lines { para, .. } => para.label.as_ref().map(|l| l.text.clone()),
                    _ => None,
                });
                outline.push(json!({ "text": plain(p), "level": level, "number": label.unwrap_or_default(), "page": piece.map(|p| p.0), "pos": pos_json(&pos) }));
                heads.push((pos.clone(), level));
            }
            let mut caption = None;
            for off in p.object_offsets() {
                if let Some(InlineObject::Field { instr, .. }) = p.object_at(off) {
                    let mut w = instr.split_whitespace();
                    match w.next() {
                        Some("SEQ") => caption = w.next().map(str::to_string),
                        Some("CITATION") => {
                            if let Some(tag) = w.next() {
                                cites.push((Pos { off, ..pos.clone() }, tag.trim_matches('"').to_string()));
                            }
                        }
                        _ => {}
                    }
                }
            }
            if let Some(kind) = caption {
                figures.push(json!({ "text": plain(p), "kind": kind, "page": l.page_of(&pos), "pos": pos_json(&pos) }));
            }
        }
        self.heads = heads;
        m.insert("outline".into(), json!(outline));
        m.insert("figures".into(), json!(figures));
        m.insert("cites".into(), json!(cites.iter().map(|(p, t)| json!({ "pos": pos_json(p), "tag": t })).collect::<Vec<_>>()));
        m.insert("sources".into(), json!(self.s.doc.sources));
        m.insert("words".into(), json!(self.s.word_count()));

        let mut comments = vec![];
        if !self.s.doc.comments.is_empty()
            && let Ok(Value::Array(all)) = self.s.run("review.comments", &Value::Null)
        {
            for mut c in all {
                let at = pos_of(&js(&c, "anchor")).and_then(|p| l.caret_on(&p, 0));
                c["page"] = json!(at.map(|a| a.page));
                c["y"] = json!(at.map(|a| a.top));
                comments.push(c);
            }
        }
        m.insert("comments".into(), Value::Array(comments));
        let mut changes = vec![];
        if !self.s.doc.revisions.is_empty()
            && let Ok(Value::Array(all)) = self.s.run("review.changes", &Value::Null)
        {
            changes = all;
        }
        m.insert("changes".into(), Value::Array(changes));

        let sheet = &self.s.doc.styles;
        let styles: Vec<Value> = sheet
            .styles
            .iter()
            .filter(|s| s.quick && !s.hidden && s.kind == wordcraft_doc::styles::StyleKind::Paragraph)
            .map(|s| {
                let c = sheet.resolve_char(Some(&s.id), &Default::default());
                json!({ "id": s.id, "name": s.name, "font": c.font, "size": c.size, "bold": c.bold, "italic": c.italic, "color": c.color, "own": !s.builtin })
            })
            .collect();
        m.insert("styles".into(), json!(styles));
        m
    }

    /// How the first levels of a list are numbered: [format, text] each.
    fn levels(&self, num: u32) -> Vec<Value> {
        (0..3).filter_map(|i| self.s.doc.numbering.level(num, i)).map(|l| json!([l.format.ooxml(), l.text])).collect()
    }

    fn caret(&mut self, l: &DocLayout) -> Value {
        if let Some(eq) = self.equation()
            && let Some(at) = pos_of(&js(&eq, "at"))
            && let Some(b) = l.equation_box(&at, self.s.page_hint)
        {
            let path: Vec<(usize, usize)> = shade_office_bridge::serde_json::from_value(eq["pos"]["path"].clone()).unwrap_or_default();
            let off = eq["pos"]["off"].as_u64().unwrap_or(0) as usize;
            let (x, y, h) = match b.math.slot(&path, off) {
                Some(s) => (b.x + s.x, b.base + s.y - s.a, s.a + s.d),
                None => (b.x, b.top, b.bottom - b.top),
            };
            let frame = rect_json(b.page, &Rect::new(b.x, b.top, b.math.width, b.bottom - b.top));
            return json!({ "page": b.page, "x": x, "y": y, "w": 0, "h": h, "equation": frame, "latex": eq["latex"], "display": eq["display"] });
        }
        match l.caret_on(&self.s.sel.focus, self.s.page_hint) {
            Some(c) => json!({ "page": c.page, "x": c.x, "y": c.top, "w": c.width, "h": c.height }),
            None => Value::Null,
        }
    }
}

impl App for Word {
    const NAME: &'static str = "write";
    const EXT: &'static str = "docx";

    fn new() -> Self {
        let mut s = Session::new(Default::default());
        let me = std::env::var("USER").unwrap_or_default();
        if !me.is_empty() {
            let mut c = me.chars();
            s.author = c.next().map(|f| f.to_uppercase().collect::<String>() + c.as_str()).unwrap_or_default();
            s.initials = s.author.chars().take(1).collect();
        }
        // what was put in and taken out, told apart by more than who did it
        s.prefs.markup.insert_color = Some(Rgb(58, 112, 26));
        s.prefs.markup.delete_color = Some(Rgb(184, 60, 27));
        let mut w = Word {
            s,
            title: "Untitled".into(),
            paper: "cream",
            grab: None,
            story: StoryRef::Body,
            find: Value::Null,
            found: vec![],
            at: 0,
            slow: None,
            docs: 0,
            heads: vec![],
            bench: None,
            slid: None,
            pics: HashMap::new(),
        };
        let _ = w.create(&Value::Null);
        w
    }

    fn ask(&mut self, what: &str, a: &Value) -> Result<Value, String> {
        match what {
            "run" => {
                let id = text(a, "id").ok_or("no command")?.to_string();
                if a.get("again").is_none() {
                    return self.run(&id, js(a, "params"));
                }
                // a drag on a slider: all its steps are one undo
                let from = self.s.undo_mark();
                let base = self.slid.filter(|b| yes(a, "again") && *b + 1 == from).unwrap_or(from);
                let r = self.run(&id, js(a, "params"));
                if self.s.undo_mark() > base + 1 {
                    self.s.merge_undo_since(base);
                }
                self.slid = (self.s.undo_mark() == base + 1).then_some(base);
                r
            }
            "press" => self.press(a),
            "drag" => self.drag(a),
            "key" => self.key(a),
            "type" => {
                let t = text(a, "text").unwrap_or("");
                let id = if self.equation().is_some() { "equation.type" } else { "text.insert" };
                self.run(id, json!({ "text": t })).map(|_| Value::Null)
            }
            "go" => {
                let pos = js(a, "pos");
                if let Some(l) = pos_of(&pos).and_then(|p| self.s.layout().page_of(&p)) {
                    self.s.page_hint = l;
                }
                if self.s.in_header_footer() {
                    self.run("insert.closeHeader", json!({}))?;
                }
                self.run("caret.set", json!({ "pos": pos })).map(|_| Value::Null)
            }
            // everything a cross-reference can point to
            "places" => {
                let mut m = Map::new();
                for to in ["heading", "bookmark", "figure", "table", "equation"] {
                    let all = self.s.run("insert.crossReference", &json!({ "to": to })).unwrap_or(Value::Null);
                    let all = all.as_array().into_iter().flatten().filter_map(Value::as_str).filter(|t| !t.starts_with('_') && !t.is_empty());
                    m.insert(to.into(), all.map(|t| json!({ "text": t, "target": t })).collect());
                }
                Ok(Value::Object(m))
            }
            // chooses the text between two places and shows it
            "mark" => {
                // (nothing named: what was just put in before the caret)
                let to = pos_of(&js(a, "end")).unwrap_or(self.s.sel.focus.clone());
                let from = pos_of(&js(a, "start")).unwrap_or(Pos { off: to.off.saturating_sub(wordcraft_doc::para::OBJ.len_utf8()), ..to.clone() });
                if a.get("start").is_none() && self.s.doc.para_at(&from).and_then(|p| p.object_at(from.off)).is_none() {
                    return Ok(Value::Null);
                }
                if let Some(l) = self.s.layout().page_of(&from) {
                    self.s.page_hint = l;
                }
                self.s.sel.anchor = from;
                self.s.sel.focus = to;
                Ok(Value::Null)
            }
            "link" => {
                let l = self.s.layout();
                let (page, x, y) = (num(a, "page") as usize, num(a, "x") as f32, num(a, "y") as f32);
                let story = l.story_at(page, x, y).unwrap_or(StoryRef::Body);
                let link = l.hit(page, x, y, story).and_then(|p| {
                    let para = self.s.doc.para_at(&p)?;
                    let mut at = 0;
                    for r in &para.runs {
                        at += r.len as usize;
                        if p.off < at {
                            return r.props.link.clone();
                        }
                    }
                    None
                });
                Ok(json!(link))
            }
            "find" => {
                self.find = a.clone();
                self.look();
                self.find_go(0)
            }
            "findStep" => self.find_go(num(a, "by") as i64),
            "paste" => {
                if let Some(data) = text(a, "image") {
                    return self.run("insert.picture", json!({ "data": data }));
                }
                let own = text(a, "text").is_some_and(|t| t == self.s.clipboard_text) && !self.s.clipboard_text.is_empty();
                let id = if yes(a, "plain") { "edit.pasteText" } else { "edit.paste" };
                let p = if own && !yes(a, "plain") { json!({}) } else { json!({ "text": js(a, "text"), "html": js(a, "html"), "rtf": js(a, "rtf") }) };
                let p = Value::Object(p.as_object().cloned().unwrap_or_default().into_iter().filter(|(_, v)| !v.is_null()).collect());
                self.run(id, p).map(|_| Value::Null)
            }
            "paper" => {
                self.paper = match text(a, "color") {
                    Some("white") => "white",
                    Some("dark") => "dark",
                    _ => "cream",
                };
                Ok(Value::Null)
            }
            _ => Err(format!("write doesn't know “{what}”")),
        }
    }

    fn state(&mut self) -> Map<String, Value> {
        let l = self.s.layout();
        let rev = (self.docs, self.s.rev());
        if self.slow.as_ref().is_none_or(|(r, _)| *r != rev) {
            let parts = self.slow_parts(&l);
            self.slow = Some((rev, parts));
            self.look();
        }
        let mut m = self.slow.as_ref().map(|s| s.1.clone()).unwrap_or_default();
        m.insert(
            "doc".into(),
            json!({
                "title": self.title(), "path": self.path(), "dirty": self.s.dirty, "canUndo": self.s.can_undo(), "canRedo": self.s.can_redo(),
                "undo": self.s.undo_label(), "redo": self.s.redo_label(), "tracking": self.s.doc.settings.track_changes, "protected": self.s.doc.settings.protection, "oddEven": self.s.doc.settings.even_odd_headers, "hyphens": self.s.doc.settings.auto_hyphenation, "spelling": self.s.view.proofing, "markup": self.s.view.show_markup, "author": self.s.author,
                "header": self.s.in_header_footer(), "paper": self.paper, "painter": self.s.painter.is_some(),
                "pageColor": self.s.doc.settings.page_color.map(|c| c.hex()), "theme": self.s.doc.settings.theme_name, "watermark": self.s.doc.settings.watermark.as_ref().map(|w| json!({ "text": w.text, "diagonal": w.diagonal, "color": w.color.hex() })),
                "marks": self.s.view.marks,
                "citeStyle": self.s.bib_style, "styleSet": self.style_set(), "spacing": self.spacing(),
                "headings": self.s.doc.styles.get("Heading1").and_then(|h| h.para.numbering.as_ref()).map(|n| self.levels(n.num)),
            }),
        );
        m.insert("pages".into(), json!(l.pages.iter().map(|p| json!([p.w, p.h, p.number])).collect::<Vec<_>>()));
        let caret = self.caret(&l);
        let focus = self.s.sel.focus.clone();
        let hint = self.s.page_hint;

        // selection: text, cells, or one picture
        let mut rects = vec![];
        let mut object = Value::Null;
        let (a, b) = self.s.sel.ordered();
        let (a, b) = (a.clone(), b.clone());
        if a != b {
            let one = wordcraft_engine::cmd::objects::object_selection(&self.s).map(|(p, o)| (p, o.frame().map(|(w, h, _)| (w, h)), matches!(o, InlineObject::Image { .. }), o.text_box().is_some(), self.about(o)));
            if let Some((p, size, image, text_box, about)) = one {
                if let Some(o) = l.object(&p, hint) {
                    object = json!({ "rect": rect_json(o.page, &o.rect), "picture": image, "textBox": text_box, "wrap": o.wrap, "angle": o.spin.deg,
                                     "w": size.map(|s| s.0), "h": size.map(|s| s.1), "it": about });
                }
            } else {
                let segs = self.s.column_segments().map(<[_]>::to_vec).unwrap_or_else(|| vec![(a.clone(), b.clone())]);
                for (a, b) in segs {
                    rects.extend(l.selection_rects(&self.s.doc, &a, &b, hint).iter().map(|(p, r)| rect_json(*p, r)));
                }
            }
        }
        m.insert("sel".into(), json!({ "rects": rects, "object": object, "empty": a == b, "focus": pos_json(&focus) }));

        // the paragraph the caret is in, framed; its look and its table
        let mut frame = Value::Null;
        if focus.path.0.len() == 1 && focus.story == StoryRef::Body && self.s.doc.sections().iter().all(|(_, s)| s.columns.count <= 1) {
            let end = self.s.doc.para_at(&focus).map_or(0, |p| p.text.len());
            let first = l.caret_on(&Pos { off: 0, ..focus.clone() }, hint);
            let last = l.caret_on(&Pos { off: end, ..focus.clone() }, hint);
            if let (Some(f), Some(e)) = (first, last)
                && let Some(p) = l.pages.get(f.page)
            {
                let bottom = if e.page == f.page { e.top + e.height } else { p.body.y + p.body.h };
                frame = rect_json(f.page, &Rect::new(p.body.x, f.top, p.body.w, bottom - f.top));
            }
        }
        let para = self.s.doc.para_at(&focus).map(|p| {
            let r = self.s.doc.styles.resolve_para(&p.props);
            json!({ "align": r.align, "left": r.indent_left, "right": r.indent_right, "first": r.indent_first, "before": r.space_before, "after": r.space_after,
                    "line": r.line_spacing, "list": r.numbering.is_some(), "level": r.numbering.as_ref().map(|n| n.level), "numbered": r.numbering.as_ref().and_then(|n| self.s.doc.numbering.level(n.num, n.level)).is_some_and(|l| l.format.ooxml() != "bullet"), "levels": r.numbering.as_ref().map(|n| self.levels(n.num)),
                    "borders": r.borders.as_ref().map(|b| json!({ "top": b.top.is_some(), "left": b.left.is_some(), "bottom": b.bottom.is_some(), "right": b.right.is_some(), "between": b.between.is_some() })), "keepNext": r.keep_next, "keepLines": r.keep_lines, "pageBreak": r.page_break_before, "tabs": r.tabs, "shading": r.shading.map(|c| c.hex()), "widow": r.widow_control, "rtl": r.bidi, "outline": r.outline_level, "dropCap": r.drop_cap, "dropMargin": r.drop_cap_margin })
        });
        m.insert("para".into(), json!({ "look": para, "frame": frame, "inTable": focus.path.0.len() > 1, "cell": focus.path.0.get(1..3) }));
        let fmt = self.s.run("format.state", &Value::Null).unwrap_or(Value::Null);
        let chr = self.s.doc.para_at(&focus).map(|p| {
            // the run before the caret, as typing would go on
            let off = a.off.max(if a == b { 0 } else { a.off + 1 });
            let mut at = 0;
            let mut c = p.mark.clone();
            for r in &p.runs {
                at += r.len as usize;
                c = r.props.clone();
                if off <= at {
                    break;
                }
            }
            let r = self.s.doc.styles.resolve_char(p.props.style.as_deref(), &c);
            json!({ "doubleStrike": r.double_strike, "outline": r.outline, "shadow": r.shadow, "emboss": r.emboss, "engrave": r.engrave, "hidden": r.hidden, "smallCaps": r.small_caps, "effects": r.text_effects, "underline": r.underline, "position": r.position, "scale": r.scale, "kern": r.kern, "ligatures": r.ligatures.map(|l| l.standard).unwrap_or(true), "link": r.link,
                    "shading": r.shading.map(|c| c.hex()), "art": r.text_effects.as_deref().and_then(|now| ART.into_iter().find(|k| art_style(k, &self.s.doc.settings.theme_colors).as_ref() == Some(now))) })
        });
        m.insert("format".into(), fmt);
        m.insert("letters".into(), json!(chr));
        let mut section = self.s.run("layout.pageSetup", &Value::Null).unwrap_or(Value::Null);
        let sections = self.s.doc.sections();
        let at = if focus.story == StoryRef::Body { self.s.doc.section_index_of(focus.path.0.first().map_or(0, |n| *n as usize)) } else { 0 };
        if let Some((_, own)) = sections.get(at).or(sections.last()) {
            section["notes"] = json!(self.s.doc.note_options(own, false));
            section["numberAt"] = json!(self.number_at(own));
        }
        m.insert("section".into(), section);
        m.insert("table".into(), if focus.path.0.len() > 1 { self.s.run("table.properties", &Value::Null).unwrap_or(Value::Null) } else { Value::Null });
        self.s.ui_requests.clear();

        // where in the outline: the last heading at or before the caret; its citations
        let here = if focus.story == StoryRef::Body { self.heads.iter().rposition(|(p, _)| p.path <= focus.path) } else { None };
        m.insert("place".into(), json!({ "heading": here, "page": caret.get("page") }));
        m.insert("caret".into(), caret);
        let marks: Vec<Value> = self.found.iter().take(400).flat_map(|(a, b)| l.selection_rects(&self.s.doc, a, b, 0)).map(|(p, r)| rect_json(p, &r)).collect();
        m.insert("find".into(), json!({ "count": self.found.len(), "at": if self.found.is_empty() { 0 } else { self.at + 1 }, "marks": marks }));
        m
    }

    fn stamp(&mut self, w: &Want) -> Option<u64> {
        if text(&w.arg, "what") == Some("try") {
            let d = &self.s.doc;
            return Some(hash((std::sync::Arc::as_ptr(&d.styles) as usize, &d.settings.major_font, &d.settings.minor_font, self.paper, w.arg.to_string())));
        }
        let l = self.s.layout();
        let i = num(&w.arg, "page") as usize;
        l.pages.get(i)?;
        Some(hash((self.docs, self.s.rev(), std::sync::Arc::as_ptr(&l) as usize, i, num(&w.arg, "scale").to_bits(), self.paper, self.s.view.marks, self.s.in_header_footer())))
    }

    fn draw(&mut self, wants: &[&Want]) -> Vec<Option<Picture>> {
        let tries = |w: &&Want| text(&w.arg, "what") == Some("try");
        if wants.iter().any(tries) {
            // (previews and pages are never in the same turn often enough to matter)
            return wants.iter().map(|w| if tries(w) { self.trial(w) } else { self.pages(&[*w]).pop().flatten() }).collect();
        }
        self.pages(wants)
    }
    fn create(&mut self, a: &Value) -> Result<Value, String> {
        let r = self.run("file.new", json!({ "template": text(a, "template").unwrap_or("blank") }))?;
        if text(a, "template").is_none_or(|t| t == "blank") {
            self.dress();
        }
        self.docs += 1;
        self.title = "Untitled".into();
        self.s.path = None;
        self.s.dirty = false;
        self.find = Value::Null;
        self.found.clear();
        Ok(r)
    }

    fn open(&mut self, path: &str, a: &Value) -> Result<Value, String> {
        let mut p = json!({ "path": path });
        if let Some(pw) = text(a, "password") {
            p["password"] = json!(pw);
        }
        let r = self.run("file.open", p)?;
        self.docs += 1;
        self.found.clear();
        self.find = Value::Null;
        Ok(r)
    }

    fn save(&mut self, path: Option<&str>, a: &Value) -> Result<Value, String> {
        let copy = yes(a, "copy");
        match path {
            Some(p) => self.run("file.saveAs", if copy { json!({ "path": p, "copy": true }) } else { json!({ "path": p }) }),
            None => self.run("file.save", json!({})),
        }
    }

    fn copy_to(&mut self, path: &FsPath) -> Result<(), String> {
        self.run("file.save", json!({ "path": path.to_string_lossy(), "copy": true })).map(|_| ())
    }

    fn adopt(&mut self, path: Option<&str>, title: &str) {
        self.s.path = path.map(Into::into);
        self.s.file_name = None;
        self.title = title.into();
        self.s.dirty = true;
    }

    fn path(&self) -> Option<String> {
        self.s.path.as_ref().map(|p| p.to_string_lossy().into_owned())
    }
    fn title(&self) -> String {
        self.s.path.as_ref().and_then(|p| p.file_stem()).map_or_else(|| self.title.clone(), |s| s.to_string_lossy().into_owned())
    }
    fn dirty(&self) -> bool {
        self.s.dirty
    }
    fn rev(&self) -> u64 {
        self.s.rev()
    }
}

/// The fonts the engine brings along, one file each, so that the panels can show them too; null past the last.
///
/// # Safety
/// `len` can be written to.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn so_font(i: usize, len: *mut usize) -> *const u8 {
    match wordcraft_fonts::bundled().get(i) {
        Some(f) => {
            unsafe { *len = f.len() };
            f.as_ptr()
        }
        None => std::ptr::null(),
    }
}
