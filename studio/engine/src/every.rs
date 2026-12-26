//! Everything both engines can do, to be found by its name. What a command can be set to is read from
//! the engines' own descriptions, so that nothing has to be kept up to date here.

use shade_office_bridge::serde_json::{Value, json};

use crate::Studio;

/// Menus with things that belong to the engines' own windows, or that this window does by itself.
const NOT: [&str; 34] = [
    "File", "Help", "View", "Window > Layers", "Window > Artboards", "Window > Variables", "Window > Document Info", "Window > Swatch Libraries",
    "Window > Graphic Style Libraries", "Window > Symbol Libraries", "Window > Brush Libraries", "Window > Brushes", "Window > Color Themes", "Window > Swatches",
    "Window > Graphic Styles", "Window > Magic Wand", "Window > Symbols", "Window > Tabs", "Window > Pattern Options", "Window > Gradient",
    "Edit > Preferences", "Edit > Purge", "Edit > Presets", "Edit > Paste Special", "Image > Analysis", "Image > Variables", "Layer > Video Layers",
    "Filter > Plug-ins", "Filter > Video", "Object > Artboards", "Object > Slice", "Object > Collect for Export", "Object > Graph", "Type > Dynamic Text Presets",
];

/// One by one: they need a place, a file or another window to say what they are for.
const NOR: &str = include_str!("every.not");

/// `{"a":…,"b":…}` or `{a?: …, b: …}` into its entries, whatever is inside them.
fn entries(s: &str) -> Vec<&str> {
    let Some(start) = s.find('{') else { return vec![] };
    let (mut deep, mut from, mut quoted, mut out) = (0i32, start + 1, false, vec![]);
    for (i, c) in s.char_indices().skip_while(|(i, _)| *i < start) {
        match c {
            '"' => quoted = !quoted,
            _ if quoted => {}
            '{' | '[' | '(' => deep += 1,
            '}' | ']' | ')' => {
                deep -= 1;
                if deep == 0 {
                    out.push(&s[from..i]);
                    return out;
                }
            }
            ',' if deep == 1 => {
                out.push(&s[from..i]);
                from = i + 1;
            }
            _ => {}
        }
    }
    vec![]
}

fn number(s: &str) -> Option<(f64, &str)> {
    let s = s.trim_start();
    let end = s.char_indices().find(|(i, c)| !(c.is_ascii_digit() || *c == '.' && !s[*i..].starts_with("..") || *i == 0 && matches!(c, '-' | '−' | '+'))).map_or(s.len(), |(i, _)| i);
    s[..end].replace('−', "-").trim_start_matches('+').parse().ok().map(|n| (n, &s[end..]))
}

/// `lo..hi` somewhere near the start.
fn range(s: &str) -> Option<(f64, f64, &str)> {
    let s = s.trim_start_matches(|c: char| !(c.is_ascii_digit() || matches!(c, '-' | '−')));
    let (a, rest) = number(s)?;
    let (b, rest) = number(rest.strip_prefix("..").or_else(|| rest.strip_prefix('…'))?)?;
    (a < b).then_some((a, b, rest))
}

/// surfaceBlur → Surface Blur
fn words(key: &str) -> String {
    let mut out = String::new();
    for (i, c) in key.chars().enumerate() {
        if c.is_uppercase() && i > 0 {
            out.push(' ');
        }
        if i == 0 { out.extend(c.to_uppercase()) } else { out.push(c) }
    }
    out
}

/// The control for one value; None when it is of a kind that can't be set by hand.
fn control(entry: &str) -> Option<Value> {
    let (key, spec) = entry.split_once(':')?;
    let key = key.trim().trim_end_matches('?').trim_matches('"');
    let spec = spec.trim();
    if key.is_empty() || !key.chars().all(char::is_alphanumeric) || matches!(key, "seed" | "layer" | "target" | "precision" | "version" | "stops" | "ids" | "id" | "item") {
        return None;
    }
    // what it is before anything is chosen: after "=", or in the brackets that follow
    let tail = |rest: &str| {
        let r = rest.trim_start().trim_start_matches('?').trim_start_matches('%').trim_start();
        r.strip_prefix('=').or_else(|| r.strip_prefix('(')).map(str::to_string)
    };
    let mut out = json!({ "key": key, "name": words(key) });
    let head = spec.split(['=', '(', ',']).next().unwrap_or("").trim().trim_end_matches('?').trim();
    if head == "bool" {
        let said = tail(&spec[4..]);
        out["kind"] = json!("switch");
        // (one that says nothing about itself is only sent when it is used)
        out["rest"] = said.filter(|t| t.starts_with("true") || t.starts_with("false")).map_or(Value::Null, |t| json!(t.starts_with("true")));
        return Some(out);
    }
    if head.contains('|') && !head.contains("..") && !head.contains('[') && !head.contains('{') && !head.contains('#') {
        let options: Vec<&str> = head.split('|').map(|o| o.trim().trim_matches('"')).collect();
        if options.iter().any(|o| o.is_empty() || !o.chars().all(char::is_alphanumeric) || matches!(*o, "null" | "bool" | "id" | "name" | "deg" | "text" | "str" | "json" | "path" | "index" | "n")) {
            return None;
        }
        let at = spec.find(head).unwrap_or(0) + head.len();
        let rest = tail(&spec[at..]).map(|t| t.trim_start_matches('"').chars().take_while(|c| c.is_alphanumeric()).collect::<String>());
        let rest = rest.filter(|r| options.contains(&r.as_str()));
        out["kind"] = json!(if options.len() > 3 { "list" } else { "choice" });
        out["options"] = options.iter().map(|o| json!({ "value": o, "text": words(o) })).collect();
        out["rest"] = json!(rest);
        return Some(out);
    }
    if head.starts_with("color") || head.starts_with("\"#rrggbb") {
        out["kind"] = json!("color");
        return Some(out);
    }
    let unit = ["px", "pt", "deg", "%"].into_iter().find(|u| head.contains(u) || spec.starts_with(u));
    if let Some(u) = unit {
        out["unit"] = json!(match u { "deg" => "°", "%" => "%", "px" => " px", _ => " pt" });
    }
    if let Some((lo, hi, rest)) = range(head).map(|(a, b, _)| (a, b, spec.split_once('=').map(|x| x.1).or_else(|| spec.split_once('(').map(|x| x.1)).unwrap_or(""))) {
        let rest = number(rest).map_or(lo.max(0.0_f64.min(hi)), |n| n.0).clamp(lo, hi);
        // a slider that ends at 5000 can't be aimed: these are typed
        let whole = lo.fract() == 0.0 && hi.fract() == 0.0 && hi - lo > 4.0 && rest.fract() == 0.0;
        out["rest"] = json!(rest);
        (out["from"], out["to"], out["step"]) = (json!(lo), json!(hi), json!(if whole { 1.0 } else if hi - lo > 20.0 { 0.1 } else { 0.01 }));
        if hi - lo > 1200.0 {
            out["kind"] = json!("number");
        }
        return Some(out);
    }
    if unit.is_some() || head == "n" || head == "number" || head == "int" {
        let rest = tail(&spec[head.len().min(spec.len())..]).or_else(|| spec.split_once('=').map(|x| x.1.to_string())).and_then(|t| number(&t).map(|n| n.0));
        if unit == Some("deg") {
            (out["from"], out["to"], out["step"]) = (json!(-180), json!(180), json!(1));
        } else {
            out["kind"] = json!("number");
        }
        out["rest"] = json!(rest);
        return Some(out);
    }
    None
}

pub fn controls(params: &str) -> Vec<Value> {
    entries(params).into_iter().filter_map(control).take(16).collect()
}

fn plain(label: &str) -> String {
    label.trim_end_matches(['…', '.']).to_string()
}

impl Studio {
    /// [{ id, text, sub, set, can, why }]: `id` as the window asks for it, `vec:` before VectorCraft's.
    pub fn every(&mut self) -> Vec<Value> {
        let nor: std::collections::HashSet<&str> = NOR.split_whitespace().collect();
        let mut out = vec![];
        let ours = self.p.execute("command.list", json!({})).unwrap_or(Value::Null);
        let ours = ours.as_array().or_else(|| ours.as_object()?.values().find_map(Value::as_array)).cloned().unwrap_or_default();
        let theirs = self.v.s.commands().into_iter().map(|c| json!({ "id": c.id, "label": c.label, "menu": c.menu, "params": c.params, "enabled": c.enabled, "disabledReason": c.disabled_reason }));
        for (before, c) in ours.into_iter().map(|c| ("", c)).chain(theirs.map(|c| ("vec:", c))) {
            let menu: Vec<&str> = c["menu"].as_array().into_iter().flatten().filter_map(Value::as_str).collect();
            let id = format!("{before}{}", c["id"].as_str().unwrap_or(""));
            let path = menu.join(" > ");
            // (PhotoCraft's own type and shape layers aren't made here: letters and shapes are vectors)
            if menu.is_empty() || nor.contains(id.as_str()) || NOT.iter().any(|n| path == *n || path.starts_with(n) && path[n.len()..].starts_with(" >")) || before.is_empty() && menu[0] == "Type" {
                continue;
            }
            // a command that needs what no control gives is left out, not offered to fail
            let sub: Vec<String> = menu.iter().filter(|m| **m != "Window").map(|m| plain(m)).collect();
            out.push(json!({ "id": id, "text": plain(c["label"].as_str().unwrap_or("")), "sub": sub.join(" › "), "set": controls(c["params"].as_str().unwrap_or("")), "can": c["enabled"], "why": c["disabledReason"] }));
        }
        // VectorCraft's effects, which are one command there
        let catalog = self.v.s.execute("effect.list", &json!({})).unwrap_or(Value::Null);
        let can = self.picked_art();
        for e in catalog["catalog"].as_array().into_iter().flatten() {
            let (Some(id), Some(label)) = (e["id"].as_str(), e["label"].as_str()) else { continue };
            if id.starts_with("plugin.") || nor.contains(format!("fx:{id}").as_str()) {
                continue;
            }
            let mut set = controls(e["params"].as_str().unwrap_or(""));
            for c in &mut set {
                if let Some(d) = e["defaults"].get(c["key"].as_str().unwrap_or("")) {
                    c["rest"] = d.clone();
                }
            }
            out.push(json!({ "id": format!("fx:{id}"), "text": plain(label), "sub": "Effect", "set": set, "can": can, "why": (!can).then_some("Select an object first") }));
        }
        out
    }
}
