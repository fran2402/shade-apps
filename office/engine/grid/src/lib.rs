//! GridCraft's engine for shade-sheets. The window draws the grid itself: it says which part of
//! the sheet it looks at (`view`) and gets the cells there, as they read and look.
//!
//! asks: run {id, params} · view {x, y, w, h} (sheet pixels) · pick {what, r, c, extend, add, count} ·
//! looks · key {key, ctrl, shift} · commit {input, move, fill} · editing {text}|null · find {what, …} · go {reference} · more {rule, on}
//! pictures: image {id}

use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;

use gridcraft_chart::{ApproxMeasure, HAlign as TextH, Prim, VAlign as TextV};
use gridcraft_core::{CellRef, MAX_COLS, MAX_ROWS, RangeRef, Value as Cell, col_to_letters};
use gridcraft_engine::formula::lexer::{Tok, tokenize};
use gridcraft_engine::cmd::format::{CELL_STYLE_NAMES, builtin_cell_style};
use gridcraft_engine::{EngineError, Session, cf::CfCache, display, tables};
use gridcraft_model::{BorderLine, BorderStyle, Color, HAlign, PatternType, Sheet, Style, Underline, VAlign, VertAlign, Workbook};
use shade_office_bridge::serde_json::{Map, Value, json};
use shade_office_bridge::{spell, App, Picture, Want, hash, num, office, text, yes};

/// Most cells worth sending at once: far more than a screen shows.
const MOST_ROWS: u32 = 400;
const MOST_COLS: u32 = 120;

pub struct Grid {
    s: Session,
    title: String,
    view: [f64; 4],
    /// What the color rules know about their cells, good for one sheet as it is now (`cf_of`).
    cf: CfCache,
    cf_of: u64,
    /// The formula being typed, for its colored references and its result.
    editing: Option<String>,
    find: Value,
    slow: Option<((u64, u64, usize), Map<String, Value>)>,
    cells: Option<(u64, Value)>,
    functions: Value,
    /// What the last step of a drag on a slider left: the next one takes its place.
    slid: Option<u64>,
}

office!(Grid);

fn js(v: &Value, k: &str) -> Value {
    v.get(k).cloned().unwrap_or(Value::Null)
}
fn hex(c: [u8; 3]) -> String {
    format!("#{:02x}{:02x}{:02x}", c[0], c[1], c[2])
}
fn color(c: Color, wb: &Workbook) -> Option<String> {
    c.resolve(&wb.theme).map(hex)
}
fn put(m: &mut Map<String, Value>, k: &str, v: impl Into<Value>) {
    m.insert(k.into(), v.into());
}

/// The references a formula's text holds: where they stand in it (UTF-16), what they cover, on
/// which sheet, and which color they get (the same reference, the same color).
fn references(text: &str) -> Vec<(usize, usize, RangeRef, Option<String>, usize)> {
    let Some(body) = text.strip_prefix('=') else { return vec![] };
    let Ok(toks) = tokenize(body) else { return vec![] };
    let wide = |byte: usize| 1 + body.get(..byte).map_or(0, |t| t.encode_utf16().count());
    let mut seen: Vec<String> = vec![];
    let mut out = vec![];
    let mut i = 0;
    while i < toks.len() {
        let (sheet, start, j) = match &toks[i].tok {
            Tok::Sheet(a, _) => (Some(a.clone()), toks[i].start, i + 1),
            _ => (None, toks[i].start, i),
        };
        let Some(Tok::Word(w)) = toks.get(j).map(|t| &t.tok) else {
            i += 1;
            continue;
        };
        let ranged = matches!(toks.get(j + 1).map(|t| &t.tok), Some(Tok::Colon | Tok::Trim(_)))
            .then(|| toks.get(j + 2))
            .flatten()
            .and_then(|t| {
                let end = match &t.tok {
                    Tok::Word(w) => w.clone(),
                    Tok::Number(n) if n.fract() == 0.0 && *n >= 1.0 => format!("{n}"),
                    _ => return None,
                };
                RangeRef::parse(&format!("{w}:{end}")).map(|r| (r, t.end))
            });
        let (range, end) = if let Some(r) = ranged {
            i = j + 3;
            r
        } else if let Some(c) = CellRef::parse(w) {
            i = j + 1;
            (RangeRef::cell(c), toks[j].end)
        } else {
            i += 1;
            continue;
        };
        let key = body.get(start..end).unwrap_or("").replace('$', "").to_ascii_uppercase();
        let at = seen.iter().position(|k| *k == key).unwrap_or_else(|| {
            seen.push(key);
            seen.len() - 1
        });
        out.push((wide(start), wide(end), range, sheet, at));
    }
    out
}

fn prims(all: &[Prim]) -> Value {
    let c = |c: &[u8; 4]| format!("#{:02x}{:02x}{:02x}{:02x}", c[3], c[0], c[1], c[2]);
    let edge = |s: &Option<([u8; 4], f32)>| s.as_ref().map(|(k, w)| json!([c(k), w]));
    all.iter()
        .map(|p| match p {
            Prim::Rect { x, y, w, h, fill, stroke, radius } => json!({ "k": "r", "x": x, "y": y, "w": w, "h": h, "f": fill.as_ref().map(c), "s": edge(stroke), "r": radius }),
            Prim::Line { pts, color, width, dash } => json!({ "k": "l", "p": pts, "c": c(color), "w": width, "d": dash }),
            Prim::Polygon { pts, fill, stroke } => json!({ "k": "p", "p": pts, "f": c(fill), "s": edge(stroke) }),
            Prim::Wedge { cx, cy, r_outer, r_inner, a0, a1, fill, stroke } => {
                json!({ "k": "w", "x": cx, "y": cy, "o": r_outer, "i": r_inner, "a": a0, "b": a1, "f": c(fill), "s": edge(stroke) })
            }
            Prim::Circle { cx, cy, r, fill, stroke } => json!({ "k": "c", "x": cx, "y": cy, "r": r, "f": fill.as_ref().map(c), "s": edge(stroke) }),
            Prim::Text { x, y, text, size, color, bold, align, valign, rotation } => json!({
                "k": "t", "x": x, "y": y, "t": text, "z": size, "c": c(color), "b": bold, "e": rotation,
                "h": match align { TextH::Left => 0, TextH::Center => 1, TextH::Right => 2 },
                "v": match valign { TextV::Top => 0, TextV::Middle => 1, TextV::Bottom => 2 },
            }),
        })
        .collect()
}

fn border(b: &BorderLine, wb: &Workbook) -> Option<Value> {
    if b.is_none() {
        return None;
    }
    let dash = match b.style {
        BorderStyle::Dashed | BorderStyle::MediumDashed => 1,
        BorderStyle::Dotted | BorderStyle::Hair => 2,
        BorderStyle::Double => 3,
        BorderStyle::DashDot | BorderStyle::DashDotDot | BorderStyle::MediumDashDot | BorderStyle::MediumDashDotDot | BorderStyle::SlantDashDot => 4,
        _ => 0,
    };
    Some(json!([b.style.width(), dash, color(b.color, wb)]))
}

impl Grid {
    /// Every misspelled word of the sheet: {known}. (GridCraft wants a word list installed for its own.)
    fn spelling(&self, a: &Value) -> Result<Value, String> {
        let known = spell::known(a);
        let sheet = self.s.doc().map_err(|e| e.to_string())?.wb.active().ok_or("no sheet")?;
        let Some(all) = sheet.used_range() else { return Ok(json!([])) };
        let mut out = vec![];
        for (at, cell) in sheet.cells.iter_range(all) {
            let Cell::Text(t) = &cell.value else { continue };
            if cell.formula.is_some() {
                continue;
            }
            out.extend(spell::misses(t, &known).into_iter().map(|m| json!({ "cell": at.a1(), "word": m.word, "suggestions": m.suggestions })));
            if out.len() >= 500 {
                break;
            }
        }
        Ok(Value::Array(out))
    }

    fn run(&mut self, id: &str, params: Value) -> Result<Value, String> {
        if id == "review.spelling" {
            return self.spelling(&params);
        }
        self.s.execute(id, params).map_err(|e| match e {
            EngineError::Confirm(q) => format!("confirm:{q}"),
            EngineError::Disabled(_, why) => why,
            EngineError::BadParams { msg, .. } => msg,
            EngineError::Approve(_) => "Macros aren't run here".into(),
            e => e.to_string(),
        })
    }

    fn active(&self) -> (CellRef, usize) {
        self.s.doc().map(|d| (d.selection.active, d.wb.active_sheet())).unwrap_or((CellRef::new(0, 0), 0))
    }

    /// A cell's style as it shows: its own, its table's, then what conditional formats add.
    fn style(cf: &mut CfCache, wb: &Workbook, si: usize, sh: &Sheet, c: CellRef) -> (Style, Option<gridcraft_engine::cf::CfLook>) {
        let mut style = wb.styles.get(sh.style_id(c)).clone();
        if let Some(t) = sh.table_at(c) {
            style = tables::table_cell_shown_style(wb, si, t, cf.table_edges(sh, t), c);
        }
        let look = cf.look(wb, si, c);
        if let Some(st) = look.as_ref().and_then(|l| l.style.as_ref()) {
            if st.fill.pattern != PatternType::None {
                style.fill = st.fill;
            }
            if st.font.color != Color::Auto {
                style.font.color = st.font.color;
            }
            style.font.bold |= st.font.bold;
            style.font.italic |= st.font.italic;
            style.font.strike |= st.font.strike;
            if st.font.underline != Underline::None {
                style.font.underline = st.font.underline;
            }
            if st.num_fmt.as_str() != "General" {
                style.num_fmt = st.num_fmt.clone();
            }
            for (to, from) in [
                (&mut style.borders.left, st.borders.left),
                (&mut style.borders.right, st.borders.right),
                (&mut style.borders.top, st.borders.top),
                (&mut style.borders.bottom, st.borders.bottom),
            ] {
                if !from.is_none() {
                    *to = from;
                }
            }
        }
        (style, look)
    }

    fn fill(style: &Style, wb: &Workbook) -> Option<[u8; 3]> {
        match style.fill.pattern {
            PatternType::None => None,
            PatternType::Solid => style.fill.fg.resolve(&wb.theme),
            _ => {
                let a = style.fill.fg.resolve(&wb.theme).unwrap_or([0; 3]);
                let b = style.fill.bg.resolve(&wb.theme).unwrap_or([255; 3]);
                Some(std::array::from_fn(|i| ((a[i] as u16 + b[i] as u16 * 3) / 4) as u8))
            }
        }
    }

    fn cell(cf: &mut CfCache, wb: &Workbook, si: usize, sh: &Sheet, c: CellRef, width: f32, spark: &HashMap<CellRef, usize>) -> Option<Value> {
        let v = sh.value(c);
        let (st, look) = Self::style(cf, wb, si, sh, c);
        let mut m = Map::new();
        let code = st.num_fmt.as_str();
        let hide = look.as_ref().is_some_and(|l| l.hide_value) || (!sh.show_zeros && v.as_f64() == Some(0.0));
        let formula = sh.show_formulas.then(|| sh.cell(c).and_then(|x| x.formula.as_ref())).flatten();
        if let Some(f) = formula {
            put(&mut m, "t", format!("={}", f.text));
        } else if code == "checkbox" && matches!(v, Cell::Bool(_) | Cell::Empty) {
            put(&mut m, "x", matches!(v, Cell::Bool(true)));
        } else if !v.is_empty() && !hide {
            let (t, k, number) = match &v {
                Cell::Number(n) if code == "General" => {
                    // General narrows to its column
                    let room = ((width - 8.0) / (st.font.size * 0.75)).floor().max(1.0) as usize;
                    let t = display::format(&v, code, wb).text;
                    let t = if t.len() > room { gridcraft_numfmt::format_general_fit_in(*n, room.min(11), wb.region).unwrap_or_else(|| "#".repeat(room)) } else { t };
                    (t, None, true)
                }
                _ => {
                    let f = display::format(&v, code, wb);
                    (f.text, f.color.and_then(|c| c.rgb()), f.numeric)
                }
            };
            put(&mut m, "t", t);
            if let Some(k) = k {
                put(&mut m, "k", hex(k));
            }
            let general = match v {
                Cell::Bool(_) | Cell::Error(_) => 1,
                _ if number => 2,
                _ => 0,
            };
            if number {
                put(&mut m, "n", true);
            }
            if general != 0 {
                put(&mut m, "a", general);
            }
        }
        match st.align.h {
            HAlign::General => {}
            HAlign::Left | HAlign::Justify | HAlign::Fill => put(&mut m, "a", 0),
            HAlign::Center | HAlign::CenterAcross | HAlign::Distributed => put(&mut m, "a", 1),
            HAlign::Right => put(&mut m, "a", 2),
        }
        let fill = look.as_ref().and_then(|l| l.scale_fill).or_else(|| Self::fill(&st, wb));
        if let Some(f) = fill {
            put(&mut m, "f", hex(f));
        }
        for (k, b) in [("bl", &st.borders.left), ("br", &st.borders.right), ("bt", &st.borders.top), ("bb", &st.borders.bottom)] {
            if let Some(b) = border(b, wb) {
                put(&mut m, k, b);
            }
        }
        if let Some(l) = &look {
            if let Some((part, rgb, _)) = l.bar {
                put(&mut m, "bar", json!([part, hex(rgb)]));
            }
            if let Some((set, i)) = &l.icon {
                put(&mut m, "ic", json!([set, i]));
            }
        }
        if let Some(i) = spark.get(&c) {
            put(&mut m, "sp", *i);
        }
        if sh.comments.contains_key(&c) {
            put(&mut m, "cm", true);
        }
        if sh.has_filter_button(c) {
            put(&mut m, "fb", true);
        }
        if m.is_empty() {
            return None;
        }
        if m.contains_key("t") {
            // black is what a file says for “the text color”: the window has its own
            if let Some(k) = st.font.color.resolve(&wb.theme).filter(|k| *k != [0; 3])
                && !m.contains_key("k")
            {
                put(&mut m, "k", hex(k));
            }
            let f = &st.font;
            for (k, on) in [("b", f.bold), ("i", f.italic), ("u", f.underline != Underline::None), ("s", f.strike), ("w", st.align.wrap), ("sf", st.align.shrink)] {
                if on {
                    put(&mut m, k, true);
                }
            }
            if f.vert != VertAlign::Baseline {
                put(&mut m, "vs", if f.vert == VertAlign::Superscript { 1 } else { -1 });
            }
            if (f.size - 11.0).abs() > 0.01 {
                put(&mut m, "z", f.size);
            }
            if !matches!(f.name.as_str(), "Calibri" | "Aptos Narrow" | "Aptos" | "Inter" | "") {
                put(&mut m, "fn", f.name.as_str());
            }
            match st.align.v {
                VAlign::Top => put(&mut m, "v", 0),
                VAlign::Center | VAlign::Distributed | VAlign::Justify => put(&mut m, "v", 1),
                VAlign::Bottom => {}
            }
            if st.align.indent > 0 {
                put(&mut m, "in", st.align.indent);
            }
            if st.align.rotation != 0 {
                put(&mut m, "ro", st.align.rotation);
            }
            if sh.hyperlinks.contains_key(&c) {
                put(&mut m, "l", true);
            }
        }
        put(&mut m, "r", c.row);
        put(&mut m, "c", c.col);
        Some(Value::Object(m))
    }

    /// The part of the sheet in view, half a screen more on every side, and the frozen rows and
    /// columns whatever is in view.
    fn window(&mut self) -> Value {
        let Ok(d) = self.s.doc() else { return Value::Null };
        let (wb, si) = (d.wb.clone(), d.wb.active_sheet());
        let Some(sh) = wb.sheet(si) else { return Value::Null };
        let [x, y, w, h] = self.view;
        let (fr, fc) = sh.freeze.unwrap_or((0, 0));
        let lines = |from: f64, len: f64, at: &dyn Fn(f64) -> u32, size: &dyn Fn(u32) -> f32, start: &dyn Fn(u32) -> f64, frozen: u32, all: u32, most: u32| {
            let a = at((from - len / 2.0).max(0.0)).min(all - 1);
            let end = from + len * 1.5;
            let mut out: Vec<Value> = vec![];
            for i in 0..frozen.min(most) {
                if size(i) > 0.0 {
                    out.push(json!([i, start(i), size(i)]));
                }
            }
            let mut p = start(a);
            let mut i = a;
            while p < end && i < all && out.len() < most as usize {
                let s = size(i);
                if s > 0.0 && i >= frozen {
                    out.push(json!([i, p, s]));
                }
                p += s as f64;
                i += 1;
            }
            out
        };
        let rows = lines(y, h, &|v| sh.row_at(v), &|i| sh.row_height(i), &|i| sh.row_top(i), fr, MAX_ROWS, MOST_ROWS);
        let cols = lines(x, w, &|v| sh.col_at(v), &|i| sh.col_width(i), &|i| sh.col_left(i), fc, MAX_COLS, MOST_COLS);
        let ids = |v: &[Value]| v.iter().filter_map(|l| l[0].as_u64()).map(|i| i as u32).collect::<Vec<_>>();
        let (ri, ci) = (ids(&rows), ids(&cols));

        let mut sparks = HashMap::new();
        let mut drawn = vec![];
        for sp in &sh.sparklines {
            let c = sp.cell;
            if ri.binary_search(&c.row).is_err() || ci.binary_search(&c.col).is_err() {
                continue;
            }
            let vals: Vec<Option<f64>> = match gridcraft_calc::evaluate(&wb, si, c, &sp.source) {
                Cell::Array(a) => a.data.iter().map(Cell::as_f64).collect(),
                v => vec![v.as_f64()],
            };
            let k = sp.color.resolve(&wb.theme).unwrap_or([0x2b, 0x7c, 0xd3]);
            let (w, h) = (sh.col_width(c.col) - 4.0, sh.row_height(c.row) - 4.0);
            sparks.insert(c, drawn.len());
            drawn.push(prims(&gridcraft_chart::render_sparkline(sp.kind, &vals, [k[0], k[1], k[2], 255], sp.markers, w, h)));
        }
        let mut merges = vec![];
        let mut extra = vec![];
        let (first, last) = (CellRef::new(ri.first().copied().unwrap_or(0), ci.first().copied().unwrap_or(0)), CellRef::new(ri.last().copied().unwrap_or(0), ci.last().copied().unwrap_or(0)));
        let seen = RangeRef::new(first, last);
        for m in sh.merges.iter().filter(|m| m.intersects(&seen)).take(2000) {
            let (x, y) = (sh.col_left(m.start.col), sh.row_top(m.start.row));
            merges.push(json!([m.start.row, m.start.col, m.end.row, m.end.col, x, y, sh.col_left(m.end.col + 1) - x, sh.row_top(m.end.row + 1) - y]));
            if ri.binary_search(&m.start.row).is_err() || ci.binary_search(&m.start.col).is_err() {
                extra.push(m.start);
            }
        }
        let mut cells = vec![];
        for r in &ri {
            for c in &ci {
                cells.extend(Self::cell(&mut self.cf, &wb, si, sh, CellRef::new(*r, *c), sh.col_width(*c), &sparks));
            }
        }
        for c in extra {
            cells.extend(Self::cell(&mut self.cf, &wb, si, sh, c, sh.col_width(c.col), &sparks));
        }
        let used = sh.used_range();
        let (mut right, mut bottom) = used.map_or((0.0, 0.0), |u| (sh.col_left(u.end.col + 1), sh.row_top(u.end.row + 1)));
        for a in sh.object_anchors() {
            right = right.max(sh.col_left(a.cell.col) + (a.dx + a.width) as f64);
            bottom = bottom.max(sh.row_top(a.cell.row) + (a.dy + a.height) as f64);
        }
        json!({
            "rows": rows, "cols": cols, "cells": cells, "merges": merges, "sparks": drawn, "right": right, "bottom": bottom,
            "freeze": [fr, fc, sh.row_top(fr), sh.col_left(fc)], "lines": sh.show_gridlines, "headings": sh.show_headings, "rtl": sh.right_to_left,
        })
    }

    fn range_rect(sh: &Sheet, r: &RangeRef) -> Value {
        let (x, y) = (sh.col_left(r.start.col), sh.row_top(r.start.row));
        json!([x, y, sh.col_left(r.end.col + 1) - x, sh.row_top(r.end.row + 1) - y])
    }

    /// The column of numbers around a cell: its table's, or what stands above and below it without a gap.
    fn column(sh: &Sheet, c: CellRef) -> Option<RangeRef> {
        if let Some(t) = sh.table_at(c) {
            let top = t.range.start.row + t.header_row as u32;
            let end = t.range.end.row.saturating_sub(t.totals_row as u32);
            return (top <= end).then(|| RangeRef::new(CellRef::new(top, c.col), CellRef::new(end, c.col)));
        }
        let used = sh.used_range()?;
        if c.col > used.end.col {
            return None;
        }
        let filled = |r: u32| !sh.value(CellRef::new(r, c.col)).is_empty();
        if !filled(c.row) {
            return None;
        }
        let (mut a, mut b) = (c.row, c.row);
        while a > 0 && filled(a - 1) {
            a -= 1;
        }
        while b < used.end.row && filled(b + 1) {
            b += 1;
        }
        Some(RangeRef::new(CellRef::new(a, c.col), CellRef::new(b, c.col)))
    }

    fn slow_parts(&mut self) -> Map<String, Value> {
        let mut m = Map::new();
        let Ok(d) = self.s.doc() else { return m };
        let (wb, si) = (d.wb.clone(), d.wb.active_sheet());
        let Some(sh) = wb.sheet(si) else { return m };
        let sheets: Vec<Value> = wb
            .sheets
            .iter()
            .enumerate()
            .map(|(i, s)| {
                let u = s.used_range();
                json!({ "name": s.name, "rows": u.map_or(0, |u| u.end.row + 1), "cols": u.map_or(0, |u| u.end.col + 1), "current": i == si, "index": i,
                        "hidden": s.visibility != gridcraft_model::Visibility::Visible, "color": s.tab_color.and_then(|c| color(c, &wb)) })
            })
            .collect();
        put(&mut m, "sheets", sheets);

        let mut objects = vec![];
        for t in &sh.tables {
            objects.push(json!({ "kind": "table", "name": t.name, "at": t.range.a1() }));
        }
        let place = |a: &gridcraft_model::Anchor| json!([sh.col_left(a.cell.col) + a.dx as f64, sh.row_top(a.cell.row) + a.dy as f64, a.width, a.height]);
        let mut charts = vec![];
        for c in &sh.charts {
            let data = gridcraft_chart::resolve(&wb, si, c);
            let mut plain = (**&c).clone();
            plain.title = Some(String::new()); // the card has it
            let title = c.title.clone().filter(|t| !t.is_empty());
            let name = title.clone().or_else(|| data.series.first().map(|s| s.name.clone())).unwrap_or_default();
            // ColumnStacked100: a column chart, stacked to 100%
            let all = format!("{:?}", c.kind).replace("Markers", "").replace("ScatterLines", "Scatter");
            let (kind, grouping) = [("Stacked100", "stacked100"), ("Stacked", "stacked"), ("Clustered", "clustered")]
                .into_iter()
                .find_map(|(end, g)| all.strip_suffix(end).map(|k| (k.to_string(), g)))
                .unwrap_or((all, "clustered"));
            let (w, h) = (c.anchor.width.max(60.0), (c.anchor.height - 30.0).max(40.0));
            let drawn = prims(&gridcraft_chart::render(&plain, &data, w, h, &ApproxMeasure));
            objects.push(json!({ "kind": "chart", "name": if name.is_empty() { "Chart".into() } else { name.clone() }, "at": c.anchor.cell.a1(), "id": c.id }));
            charts.push(json!({ "id": c.id, "type": kind, "grouping": grouping, "title": title, "name": name, "rect": place(&c.anchor), "prims": drawn, "source": c.source,
                                "legend": format!("{:?}", c.legend), "labels": c.data_labels, "grid": c.gridlines, "table": c.data_table.is_some(), "xTitle": c.x_title, "yTitle": c.y_title, "h": h, "w": w,
                                "palette": if c.series.iter().all(|s| s.color.is_none()) { "colorful" } else if c.series.iter().enumerate().all(|(i, s)| s.color == Some(Color::Theme(4, (-400 + (i as i16 * 200)).clamp(-800, 800)))) { "monochrome" } else { "" },
                                "trend": c.series.first().and_then(|s| s.trendlines.first()).map(|t| format!("{:?}", t.kind)),
                                "series": data.series.iter().map(|s| json!({ "name": s.name, "color": hex([s.color[0], s.color[1], s.color[2]]) })).collect::<Vec<_>>() }));
        }
        put(&mut m, "charts", charts);
        let mut images = vec![];
        for i in &sh.images {
            objects.push(json!({ "kind": "image", "name": if i.alt.is_empty() { "Picture" } else { &i.alt }, "at": i.anchor.cell.a1(), "id": i.id }));
            images.push(json!({ "id": i.id, "rect": place(&i.anchor), "alt": i.alt }));
        }
        put(&mut m, "images", images);
        for p in &sh.pivots {
            objects.push(json!({ "kind": "pivot", "name": p.name, "at": "" }));
        }
        let mut comments = vec![];
        for (c, n) in &sh.comments {
            objects.push(json!({ "kind": "comment", "name": n.author, "at": c.a1() }));
            comments.push(json!({ "at": c.a1(), "r": c.row, "c": c.col, "author": n.author, "text": n.text, "replies": n.replies, "resolved": n.resolved }));
        }
        put(&mut m, "comments", comments);
        put(&mut m, "objects", objects);
        // what the picture of the sheet leaves out, said rather than hidden
        put(&mut m, "undrawn", sh.shapes.len() + sh.slicers.len() + sh.controls.len());
        put(&mut m, "rules", sh.cond_formats.len());

        let mut names = vec![];
        for n in wb.names.iter().filter(|n| !n.hidden && n.scope.is_none_or(|s| s == si)) {
            let f = format!("={}", n.formula);
            let v = gridcraft_calc::evaluate(&wb, si, CellRef::new(0, 0), &n.formula);
            let v = match &v {
                Cell::Array(a) => format!("{} cells", a.data.len()),
                v => display::value_text_as(&wb, v, "General"),
            };
            names.push(json!({ "name": n.name, "formula": f, "value": v }));
        }
        put(&mut m, "names", names);
        m
    }

    fn pick(&mut self, a: &Value) -> Result<Value, String> {
        let (what, extend, add) = (text(a, "what").unwrap_or("cell"), yes(a, "extend"), yes(a, "add"));
        let d = self.s.doc().map_err(|e| e.to_string())?;
        let sh = d.wb.active().ok_or("no sheet")?;
        let mut c = CellRef::new((num(a, "r") as u32).min(MAX_ROWS - 1), (num(a, "c") as u32).min(MAX_COLS - 1));
        let sel = &d.selection;
        let from = if extend { sel.anchor } else { c };
        let r = match what {
            "col" => RangeRef::cols(from.col.min(c.col), from.col.max(c.col)),
            "row" => RangeRef::rows(from.row.min(c.row), from.row.max(c.row)),
            "all" => RangeRef::all(),
            _ => {
                let mut r = RangeRef::new(from, c);
                while let Some(m) = sh.merges.iter().find(|m| m.intersects(&r) && !r.contains_range(m)) {
                    r = r.union(m);
                }
                if !extend {
                    c = r.start;
                }
                r
            }
        };
        let active = if extend { sel.active } else if what == "cell" { c } else { r.start };
        let mut list: Vec<String> = if add { sel.ranges.iter().map(RangeRef::a1).collect() } else { vec![] };
        if extend && add {
            list.pop();
        }
        list.push(r.a1());
        self.run("selection.set", json!({ "range": list.join(","), "active": active.a1() }))
    }

    fn step(&mut self, key: &str, back: bool) -> Result<Value, String> {
        let many = self.s.doc().is_ok_and(|d| d.selection.ranges.len() > 1 || !d.selection.ranges[0].is_single());
        let across = key == "Tab";
        if many {
            return self.run("selection.next", json!({ "forward": !back, "byRow": across }));
        }
        let n = if back { -1 } else { 1 };
        self.run("selection.move", if across { json!({ "dr": 0, "dc": n }) } else { json!({ "dr": n, "dc": 0 }) })
    }

    fn key(&mut self, a: &Value) -> Result<Value, String> {
        let (key, ctrl, shift) = (text(a, "key").unwrap_or(""), yes(a, "ctrl"), yes(a, "shift"));
        let page = (self.view[3] / 24.0).max(1.0) as i64;
        let (dr, dc) = match key {
            "Up" => (-1, 0),
            "Down" => (1, 0),
            "Left" => (0, -1),
            "Right" => (0, 1),
            "PageUp" if ctrl => return self.run("sheet.previous", json!({})),
            "PageDown" if ctrl => return self.run("sheet.next", json!({})),
            "PageUp" => (-page, 0),
            "PageDown" => (page, 0),
            "Return" | "Tab" => return self.step(key, shift),
            "Delete" | "Backspace" => return self.run("edit.clearContents", json!({})),
            "Space" if ctrl && shift => return self.pick(&json!({ "what": "all" })),
            "Space" if ctrl => return self.run("selection.column", json!({})),
            "Space" if shift => return self.run("selection.row", json!({})),
            "Home" | "End" => {
                let d = self.s.doc().map_err(|e| e.to_string())?;
                let used = d.wb.active().and_then(Sheet::used_range);
                let at = d.selection.active;
                let to = match (key, ctrl) {
                    ("Home", false) => CellRef::new(at.row, 0),
                    ("Home", true) => CellRef::new(0, 0),
                    (_, false) => CellRef::new(at.row, used.map_or(0, |u| u.end.col)),
                    (_, true) => used.map_or(CellRef::new(0, 0), |u| u.end),
                };
                return self.pick(&json!({ "r": to.row, "c": to.col, "extend": shift }));
            }
            _ => return Ok(Value::Null),
        };
        self.run("selection.move", json!({ "dr": dr, "dc": dc, "extend": shift, "jump": ctrl }))
    }

    /// Whether a cell's rule takes what was typed. (A rule can also only warn: then it is taken.)
    fn allowed(&self, at: &str, input: &str) -> Result<(), String> {
        let Ok(d) = self.s.doc() else { return Ok(()) };
        let Some(at) = CellRef::parse(at) else { return Ok(()) };
        match gridcraft_engine::cmd::data::check_validation(&d.wb, d.wb.active_sheet(), at, input) {
            Some((rule, says)) if rule.error_style == gridcraft_model::ErrorStyle::Stop => Err(match rule.kind {
                _ if !says.contains("data validation") => says,
                gridcraft_model::ValidationKind::List => "That isn't one of the choices for this cell".into(),
                _ => "The rule for this cell doesn't allow that".into(),
            }),
            _ => Ok(()),
        }
    }

    fn commit(&mut self, a: &Value) -> Result<Value, String> {
        let input = text(a, "input").unwrap_or("").to_string();
        let ranges: Vec<RangeRef> = self.s.doc().map(|d| d.selection.ranges.clone()).unwrap_or_default();
        if yes(a, "fill") && ranges.iter().any(|r| !r.is_single()) {
            for r in ranges {
                self.allowed(&r.start.a1(), &input)?;
                self.run("range.fill", json!({ "range": r.a1(), "input": input }))?;
            }
        } else {
            let at = text(a, "cell").map(str::to_string).unwrap_or_else(|| self.active().0.a1());
            let mut p = json!({ "cell": at, "input": input });
            if let Some(sheet) = text(a, "sheet") {
                p["sheet"] = json!(sheet);
            }
            self.allowed(&at, &input)?;
            self.run("cell.set", p)?;
        }
        self.editing = None;
        match text(a, "move") {
            Some(k @ ("Return" | "Tab")) => {
                let k = k.to_string();
                self.step(&k, yes(a, "back"))
            }
            Some(k) => {
                let k = k.to_string();
                self.key(&json!({ "key": k }))
            }
            None => Ok(Value::Null),
        }
    }

    fn editing_state(&self) -> Value {
        let Ok(d) = self.s.doc() else { return Value::Null };
        let (c, si) = (d.selection.active, d.wb.active_sheet());
        let Some(sh) = d.wb.sheet(si) else { return Value::Null };
        let source = match &self.editing {
            Some(t) => t.clone(),
            None => display::edit_text(&d.wb, sh, c),
        };
        let refs: Vec<Value> = references(&source)
            .into_iter()
            .map(|(a, b, r, on, i)| {
                let here = on.as_deref().is_none_or(|n| n.trim_matches('\'').eq_ignore_ascii_case(&sh.name));
                json!({ "a": a, "b": b, "color": i, "rect": here.then(|| Self::range_rect(sh, &r)), "range": r.a1() })
            })
            .collect();
        let result = self.editing.as_ref().and_then(|t| t.strip_prefix('=')).filter(|t| !t.trim().is_empty()).map(|t| {
            let v = gridcraft_calc::evaluate(&d.wb, si, c, t);
            let v = if let Cell::Array(a) = &v { a.data.first().cloned().unwrap_or_default() } else { v };
            display::value_text_as(&d.wb, &v, "General")
        });
        json!({ "on": self.editing.is_some(), "input": source, "refs": refs, "result": result })
    }

    fn selection(&mut self) -> (Value, Value, Value) {
        let Ok(d) = self.s.doc() else { return Default::default() };
        let (wb, si, sel) = (d.wb.clone(), d.wb.active_sheet(), d.selection.clone());
        let Some(sh) = wb.sheet(si) else { return Default::default() };
        let c = sel.active;
        let cell = sh.merge_at(c).unwrap_or(RangeRef::cell(c));
        let (st, _) = Self::style(&mut self.cf, &wb, si, sh, c);
        let v = sh.value(c);
        let text = display::cell_text(&wb, sh, c);
        let pivot = sh.pivots.iter().find(|p| p.last_range.is_some_and(|r| r.contains(c)) || p.anchor == c).map(|p| json!({ "id": p.id, "name": p.name, "source": p.source, "layout": p.layout, "style": p.style, "totalRows": p.grand_totals_rows, "totalCols": p.grand_totals_cols, "subtotals": p.subtotals,
                "rows": p.rows.iter().map(|f| &f.source_col).collect::<Vec<_>>(), "columns": p.columns.iter().map(|f| &f.source_col).collect::<Vec<_>>(), "filters": p.filters.iter().map(|f| &f.source_col).collect::<Vec<_>>(),
                "values": p.values.iter().map(|f| json!({ "field": f.source_col, "func": f.func, "name": f.name, "as": f.show_as })).collect::<Vec<_>>() }));
        let s = json!({
            "cell": c.a1(), "r": c.row, "c": c.col, "col": col_to_letters(c.col), "rect": Self::range_rect(sh, &cell), "text": text,
            "range": sel.ranges.iter().map(RangeRef::a1).collect::<Vec<_>>().join(","),
            "ranges": sel.ranges.iter().map(|r| json!([r.start.row, r.start.col, r.end.row, r.end.col])).collect::<Vec<_>>(),
            "rects": sel.ranges.iter().map(|r| Self::range_rect(sh, r)).collect::<Vec<_>>(),
            "many": sel.ranges.len() > 1 || sel.ranges.iter().any(|r| !r.is_single() && Some(*r) != sh.merge_at(c)),
            "formula": sh.cell(c).is_some_and(|x| x.formula.is_some()), "error": matches!(v, Cell::Error(_)), "number": matches!(v, Cell::Number(_)),
            "table": sh.table_at(c).map(|t| json!({ "name": t.name, "range": t.range.a1(), "header": t.header_row, "arrows": t.filter_button, "totals": t.totals_row, "bandedRows": t.banded_rows, "style": t.style, "filters": !t.filter.is_empty(),
                    "bandedColumns": t.banded_cols, "firstColumn": t.first_col, "lastColumn": t.last_col,
                    "column": t.columns.get(c.col.saturating_sub(t.range.start.col) as usize).map(|k| &k.name),
                    "total": t.columns.get(c.col.saturating_sub(t.range.start.col) as usize).map(|k| &k.totals) })),
            "filter": sh.autofilter.as_ref().map(|f| f.range.a1()), "comment": sh.comments.contains_key(&c), "merged": sh.merge_at(c).is_some(), "link": sh.hyperlinks.get(&c).map(|l| l.target.clone()),
            "width": sh.col_width(c.col), "height": sh.row_height(c.row), "freeze": sh.freeze.unwrap_or((0, 0)),
            "print": { "sideways": sh.print.orientation == gridcraft_model::Orientation::Landscape, "paper": sh.print.paper, "margins": sh.print.margins, "gridlines": sh.print.gridlines, "headings": sh.print.headings,
                       "titleRows": sh.print.title_rows, "titleCols": sh.print.title_cols, "header": sh.print.header, "footer": sh.print.footer, "area": sh.print.print_area.map(|r| r.a1()), "fit": sh.print.fit_to, "scale": sh.print.scale },
            "view": { "formulas": sh.show_formulas, "zeros": sh.show_zeros, "rtl": sh.right_to_left }, "protected": sh.protection.is_some(),
            "groups": sh.rows.values().chain(sh.cols.values()).any(|l| l.outline > 0),
            "tab": sh.tab_color.and_then(|c| color(c, &wb)),
            "pivot": pivot,
            "allows": sh.validations.iter().rev().find(|v| v.ranges.iter().any(|r| r.contains(c))).filter(|v| v.kind != gridcraft_model::ValidationKind::Any)
                .map(|v| json!({ "kind": format!("{:?}", v.kind), "op": format!("{:?}", v.op), "a": v.f1, "b": v.f2 })),
        });

        let sample = if matches!(v, Cell::Number(_)) { v.clone() } else { Cell::Number(1234.5) };
        let shown = |code: &str| display::value_text_as(&wb, &sample, code);
        // what a kind can't show of this value is shown of another, and said to be an example
        let or = |name: &str, code: &str, bad: bool, eg: f64| json!([name, if bad { display::value_text_as(&wb, &Cell::Number(eg), code) } else { shown(code) }, bad]);
        let at = sample.as_f64().unwrap_or(0.0);
        let f = &st.font;
        let code = st.num_fmt.as_str();
        let look = json!({
            "font": f.name, "size": f.size, "bold": f.bold, "italic": f.italic, "underline": f.underline != Underline::None, "strike": f.strike, "sup": f.vert == VertAlign::Superscript,
            "sub": f.vert == VertAlign::Subscript, "color": color(f.color, &wb), "fill": Self::fill(&st, &wb).map(hex), "h": format!("{:?}", st.align.h), "v": format!("{:?}", st.align.v),
            "wrap": st.align.wrap, "shrink": st.align.shrink, "locked": st.protection.locked, "lines": Self::lines(sh, &sel.ranges, &wb), "style": Self::style_name(wb.styles.get(sh.style_id(c)), &wb), "indent": st.align.indent, "rotation": st.align.rotation, "code": code,
            "samples": [["General", shown("General")], ["Number", shown("0.00")], ["Scientific", shown("0.00E+00")], ["Percentage", shown("0.00%")], ["Currency", shown("$#,##0.00")], or("Fraction", "# ?/?", at != 0.0 && shown("# ?/?").trim() == "0", 1.5), or("Short Date", "m/d/yyyy", !(1.0..2_958_466.0).contains(&at), 46379.0),
                        ["Time", shown("h:mm AM/PM")], ["Text", if text.is_empty() { "Abc".into() } else { text.clone() }]],
        });

        let many = s["many"] == json!(true);
        let over: Vec<RangeRef> = if many { sel.ranges.clone() } else { Self::column(sh, c).into_iter().collect() };
        let all = display::stats(sh, &over);
        let stats = if all.numeric == 0 {
            json!({ "count": all.count, "numeric": 0, "many": many })
        } else {
            let find = |n: f64| -> Option<CellRef> {
                let used = sh.used_range()?;
                over.iter().filter_map(|r| r.intersection(&used)).filter(|r| r.count() < 200_000).find_map(|r| {
                    (r.start.row..=r.end.row).flat_map(|y| (r.start.col..=r.end.col).map(move |x| CellRef::new(y, x))).find(|c| sh.value(*c).as_f64() == Some(n) && !sh.is_row_hidden(c.row))
                })
            };
            let t = |n: f64| if code == "General" { display::value_text_as(&wb, &Cell::Number((n * 1e6).round() / 1e6), "General") } else { display::value_text_as(&wb, &Cell::Number(n), code) };
            json!({ "count": all.count, "numeric": all.numeric, "many": many, "range": over.first().map(RangeRef::a1), "max": t(all.max), "min": t(all.min), "sum": t(all.sum),
                    "mean": all.average.map(t), "maxAt": find(all.max).map(|c| c.a1()), "minAt": find(all.min).map(|c| c.a1()) })
        };
        (s, look, stats)
    }
}

impl Grid {
    /// The cell style a cell looks like, if it is one the panel offers.
    fn style_name(st: &Style, wb: &Workbook) -> Option<&'static str> {
        CELL_STYLE_NAMES.iter().copied().find(|n| {
            wb.cell_styles.iter().find(|(k, _)| k.eq_ignore_ascii_case(n)).map(|(_, s)| s.clone()).or_else(|| builtin_cell_style(n, &wb.theme)).is_some_and(|s| {
                s.font == st.font && s.fill == st.fill && s.borders == st.borders && (s.num_fmt.is_general() || s.num_fmt == st.num_fmt)
            })
        })
    }

    /// Which of the border buttons describes the lines round and in what is selected: "" for some other set.
    fn lines(sh: &Sheet, ranges: &[RangeRef], wb: &Workbook) -> &'static str {
        let Some(r) = ranges.last().filter(|r| ranges.len() == 1 && r.count() <= 4000) else { return "" };
        // [outer top, bottom, left, right] and what is inside: whether every one of them has a line, and any
        let (mut every, mut any, mut double) = ([true; 5], [false; 5], true);
        let of = |c: CellRef| wb.styles.get(sh.style_id(c)).borders;
        for c in r.iter() {
            let b = of(c);
            let near = |dr: i64, dc: i64| c.offset(dr, dc).map(of);
            for (i, own, next, edge) in [
                (0, b.top, near(-1, 0).map(|n| n.bottom), c.row == r.start.row),
                (1, b.bottom, near(1, 0).map(|n| n.top), c.row == r.end.row),
                (2, b.left, near(0, -1).map(|n| n.right), c.col == r.start.col),
                (3, b.right, near(0, 1).map(|n| n.left), c.col == r.end.col),
            ] {
                let k = if edge { i } else { 4 };
                let has = !own.is_none() || next.is_some_and(|n| !n.is_none());
                every[k] &= has;
                any[k] |= has;
                if i == 1 && edge {
                    double &= own.style == BorderStyle::Double;
                }
            }
        }
        match (every, any) {
            (_, [false, false, false, false, false]) => "none",
            ([_, true, ..], [false, true, false, false, false]) => if double { "doubleBottom" } else { "bottom" },
            ([true, ..], [true, false, false, false, false]) => "top",
            ([true, true, true, true, true], _) if any[4] || r.is_single() => "all",
            ([true, true, true, true, _], [.., false]) => "outside",
            _ => "",
        }
    }
}

impl App for Grid {
    const NAME: &'static str = "sheets";
    const EXT: &'static str = "xlsx";

    fn new() -> Self {
        let mut s = Session::new();
        s.new_workbook();
        if let Ok(me) = std::env::var("USER") {
            let mut c = me.chars();
            s.prefs.user_name = c.next().map(|f| f.to_uppercase().collect::<String>() + c.as_str()).unwrap_or_default();
        }
        let functions = s.execute("formulas.functions", json!({})).unwrap_or(Value::Null);
        Grid { s, title: "Untitled".into(), view: [0.0, 0.0, 1200.0, 800.0], cf: CfCache::default(), cf_of: 0, editing: None, find: Value::Null, slow: None, cells: None, functions, slid: None }
    }

    fn ask(&mut self, what: &str, a: &Value) -> Result<Value, String> {
        match what {
            "run" => {
                let id = text(a, "id").ok_or("no command")?.to_string();
                let p = if a.get("params").is_some_and(Value::is_object) { js(a, "params") } else { json!({}) };
                if a.get("again").is_none() {
                    return self.run(&id, p);
                }
                // one step of a drag on a slider, in place of the one before: all of it is undone at once
                let now = |s: &Session| s.doc().ok().map(|d| (d.revision, d.undo.len()));
                if yes(a, "again") && self.slid.is_some() && self.slid == now(&self.s).map(|n| n.0) {
                    self.run("edit.undo", json!({}))?;
                }
                let was = now(&self.s);
                let r = self.run(&id, p);
                let is = now(&self.s);
                self.slid = if is.map(|n| n.1) == was.map(|n| n.1) && is.map(|n| n.0) == was.map(|n| n.0) { None } else { is.map(|n| n.0) };
                r
            }
            // how the table and cell styles look, for the panel to draw them
            "looks" => {
                let wb = &self.s.doc().map_err(|e| e.to_string())?.wb;
                let c = |c: Color| color(c, wb);
                let table: Map<String, Value> = tables::gallery()
                    .into_iter()
                    .map(|n| {
                        let l = tables::look(&n);
                        let o = |x: Option<Color>| x.and_then(&c);
                        let v = json!({ "head": o(l.header_fill), "headInk": c(l.header_font), "one": o(l.band1), "two": o(l.band2), "ink": c(l.body_font), "line": o(l.inner_h).or(o(l.header_bottom)), "edge": o(l.sides).or(o(l.bottom)) });
                        (n, v)
                    })
                    .collect();
                let cell: Map<String, Value> = CELL_STYLE_NAMES
                    .iter()
                    .filter_map(|n| {
                        let s = builtin_cell_style(n, &wb.theme)?;
                        let fill = if s.fill.pattern == PatternType::None { None } else { c(s.fill.fg) };
                        let under = if s.borders.bottom == Default::default() { None } else { c(s.borders.bottom.color).or(Some("#000000".into())) };
                        Some((n.to_string(), json!({ "fill": fill, "ink": c(s.font.color), "bold": s.font.bold, "italic": s.font.italic, "size": s.font.size, "under": under })))
                    })
                    .collect();
                Ok(json!({ "table": table, "cell": cell }))
            }
            "view" => {
                let v = ["x", "y", "w", "h"].map(|k| num(a, k).clamp(0.0, 1e9));
                self.view = [v[0], v[1], v[2].min(8000.0), v[3].min(6000.0)];
                Ok(Value::Null)
            }
            "pick" | "drag" => self.pick(a),
            "key" => self.key(a),
            "commit" => self.commit(a),
            "editing" => {
                self.editing = text(a, "text").map(str::to_string);
                Ok(Value::Null)
            }
            "functions" => Ok(self.functions.clone()),
            "go" => {
                let to = text(a, "reference").unwrap_or("").to_string();
                self.run("edit.goTo", json!({ "reference": to }))
            }
            "find" => {
                self.find = a.clone();
                if text(a, "what").is_none_or(str::is_empty) {
                    return Ok(json!({ "count": 0 }));
                }
                let mut p = a.clone();
                p["all"] = json!(true);
                let all = self.run("edit.find", p).unwrap_or(Value::Null);
                let n = num(&all, "count") as u64;
                if n > 0 && !yes(a, "count") {
                    let mut p = a.clone();
                    p["backwards"] = js(a, "back");
                    self.run("edit.find", p)?;
                }
                Ok(json!({ "count": n }))
            }
            "copy" => self.run(if yes(a, "cut") { "edit.cut" } else { "edit.copy" }, json!({ "html": true })),
            // the same change to every cell chosen, whichever part of a style it is
            "style" => self.run("home.formatCells", json!({ "style": js(a, "style") })),
            _ => Err(format!("sheets doesn't know “{what}”")),
        }
    }

    fn state(&mut self) -> Map<String, Value> {
        let Ok(d) = self.s.doc() else { return Map::new() };
        let key = (d.uid, d.revision, d.wb.active_sheet());
        let doc = json!({
            "title": self.title(), "path": d.path, "dirty": d.is_dirty(), "canUndo": !d.undo.is_empty(), "canRedo": !d.redo.is_empty(),
            "undo": d.undo.last().map(|u| u.label.clone()), "redo": d.redo.last().map(|u| u.label.clone()), "author": self.s.prefs.user_name,
        });
        if self.slow.as_ref().is_none_or(|s| s.0 != key) {
            let parts = self.slow_parts();
            self.slow = Some((key, parts));
        }
        let mut m = self.slow.as_ref().map(|s| s.1.clone()).unwrap_or_default();
        let of = hash((key, self.s.doc().map(|d| Arc::as_ptr(&d.wb) as usize).unwrap_or(0)));
        if self.cf_of != of {
            self.cf = CfCache::default();
            self.cf_of = of;
        }
        let stamp = hash((of, self.view.map(f64::to_bits)));
        if self.cells.as_ref().is_none_or(|c| c.0 != stamp) {
            let w = self.window();
            self.cells = Some((stamp, w));
        }
        let (sel, look, stats) = self.selection();
        put(&mut m, "doc", doc);
        put(&mut m, "sel", sel);
        put(&mut m, "look", look);
        put(&mut m, "stats", stats);
        put(&mut m, "editing", self.editing_state());
        put(&mut m, "window", self.cells.as_ref().map(|c| c.1.clone()).unwrap_or(Value::Null));
        m
    }

    fn stamp(&mut self, w: &Want) -> Option<u64> {
        let d = self.s.doc().ok()?;
        let id = num(&w.arg, "id") as u32;
        let i = d.wb.active()?.images.iter().find(|i| i.id == id)?;
        Some(hash((Arc::as_ptr(&i.data) as usize, i.data.len())))
    }

    fn draw(&mut self, wants: &[&Want]) -> Vec<Option<Picture>> {
        let Ok(d) = self.s.doc() else { return wants.iter().map(|_| None).collect() };
        let Some(sh) = d.wb.active() else { return wants.iter().map(|_| None).collect() };
        wants
            .iter()
            .map(|w| {
                let id = num(&w.arg, "id") as u32;
                let data = &sh.images.iter().find(|i| i.id == id)?.data;
                let mut r = image::ImageReader::new(std::io::Cursor::new(data.as_slice())).with_guessed_format().ok()?;
                let mut most = image::Limits::default();
                most.max_alloc = Some(512 << 20);
                r.limits(most);
                let mut img = r.decode().ok()?.thumbnail(2400, 2400).into_rgba8();
                for p in img.pixels_mut() {
                    let a = p.0[3] as u16;
                    for c in &mut p.0[..3] {
                        *c = ((*c as u16 * a + 127) / 255) as u8;
                    }
                }
                Some(Picture { w: img.width(), h: img.height(), rgba: img.into_raw() })
            })
            .collect()
    }

    fn create(&mut self, a: &Value) -> Result<Value, String> {
        let r = self.run("file.new", a.get("sample").map(|s| json!({ "sample": s })).unwrap_or(json!({})))?;
        self.only_this();
        self.title = "Untitled".into();
        Ok(r)
    }

    fn open(&mut self, path: &str, a: &Value) -> Result<Value, String> {
        let mut p = json!({ "path": path });
        if let Some(pw) = text(a, "password") {
            p["password"] = json!(pw);
        }
        let r = match self.run("file.open", p.clone()) {
            // only changing it needs a password: it opens to read, and saves as another file
            Err(e) if e.contains("reserved by its author") => {
                p["readOnly"] = json!(true);
                self.run("file.open", p)?
            }
            r => r?,
        };
        self.only_this();
        Ok(r)
    }

    fn save(&mut self, path: Option<&str>, a: &Value) -> Result<Value, String> {
        match path {
            Some(p) if yes(a, "copy") => self.run("file.export", json!({ "path": p })),
            Some(p) => self.run("file.saveAs", json!({ "path": p })),
            None => self.run("file.save", json!({})),
        }
    }

    fn copy_to(&mut self, path: &Path) -> Result<(), String> {
        let r = self.run("file.saveBytes", json!({ "format": "xlsx" }))?;
        let b64 = r.get("base64").and_then(Value::as_str).ok_or("no copy")?;
        let bytes = gridcraft_model::b64::decode(b64).ok_or("no copy")?;
        std::fs::write(path, bytes).map_err(|e| e.to_string())
    }

    fn adopt(&mut self, path: Option<&str>, title: &str) {
        self.title = title.into();
        if let Ok(d) = self.s.doc_mut() {
            d.path = path.map(Into::into);
            d.title = title.into();
            // nothing on disk matches it yet
            d.saved = Arc::new(Workbook::new());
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

impl Grid {
    /// One workbook a window: whatever was open before the newest one goes.
    fn only_this(&mut self) {
        let keep = self.s.doc().map(|d| d.uid).unwrap_or(0);
        while let Some(i) = self.s.documents().iter().position(|d| d.uid != keep) {
            self.s.close_document(i);
        }
        self.editing = None;
        self.view[0] = 0.0;
        self.view[1] = 0.0;
    }
}
