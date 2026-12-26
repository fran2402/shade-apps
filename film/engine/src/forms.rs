//! Every command FilmCraft has says what it takes in a line of its own notation:
//! `{"name":str?,"fps":f64=23.976,"mix":"Stereo|Mono"?}`. Read here into fields the window can ask for.

use serde_json::{Value, json};

/// The fields of the first form in `doc`, in order.
pub fn fields(doc: &str) -> Vec<Value> {
    let Some(body) = first_object(doc) else { return vec![] };
    split(body, ',').into_iter().filter_map(field).collect()
}

fn first_object(s: &str) -> Option<&str> {
    let start = s.find('{')?;
    let (mut depth, mut quoted) = (0i32, false);
    for (i, c) in s[start..].char_indices() {
        match c {
            '"' => quoted = !quoted,
            '{' | '[' | '(' if !quoted => depth += 1,
            '}' | ']' | ')' if !quoted => {
                depth -= 1;
                if depth == 0 {
                    return s.get(start + 1..start + i);
                }
            }
            _ => {}
        }
    }
    None
}

fn split(s: &str, at: char) -> Vec<&str> {
    let (mut depth, mut quoted, mut from, mut out) = (0i32, false, 0, vec![]);
    for (i, c) in s.char_indices() {
        match c {
            '"' => quoted = !quoted,
            '{' | '[' | '(' if !quoted => depth += 1,
            '}' | ']' | ')' if !quoted => depth -= 1,
            _ if c == at && depth == 0 && !quoted => {
                out.push(&s[from..i]);
                from = i + 1;
            }
            _ => {}
        }
    }
    out.push(&s[from..]);
    out
}

fn field(s: &str) -> Option<Value> {
    let (name, kind) = s.trim().strip_prefix('"')?.split_once("\":")?;
    let kind = kind.split(" (").next().unwrap_or(kind).trim();
    let (kind, default) = split_default(kind);
    let need = default.is_none() && !kind.ends_with('?');
    let kind = kind.trim_end_matches('?');
    let choices = choices(kind);
    let first = split(kind, '|')[0].trim_end_matches('?');
    let what = match first {
        _ if !choices.is_empty() => "choice",
        "bool" => "switch",
        "str" | "path" => "text",
        "ticks" | "tick" => "time",
        "id" | "binId" | "clip" | "item" | "index" => "id",
        f if f.starts_with('[') && f.contains("id") => "id",
        f if f == "n" || f == "int" || f == "f" || f == "percent" || f == "frames" || f == "dB" || f.starts_with(['i', 'u', 'f']) && f[1..].chars().all(|c| c.is_ascii_digit()) => "number",
        "hex" | "label_or_hex" => "color",
        _ => "other",
    };
    Some(json!({ "id": name, "name": words(name), "kind": what, "need": need, "choices": choices, "default": default, "whole": matches!(first, "n" | "int" | "frames") || first.starts_with(['i', 'u']) && first != "id" }))
}

fn split_default(s: &str) -> (&str, Option<String>) {
    match split(s, '=').as_slice() {
        [k, d] => (k.trim(), Some(d.trim().trim_matches('"').to_string())),
        _ => (s, None),
    }
}

/// `"a|b"`, or `"a"|"b"`.
fn choices(s: &str) -> Vec<String> {
    let parts = split(s, '|');
    if !parts.iter().all(|p| p.trim_end_matches('?').starts_with('"')) {
        return vec![];
    }
    let all: Vec<String> = parts.iter().flat_map(|p| p.trim_end_matches('?').trim_matches('"').split('|')).filter(|c| !c.is_empty() && *c != "…").map(str::to_string).collect();
    // one example is no choice
    if all.len() > 1 { all } else { vec![] }
}

/// `maintainPitch` as it is said: "Maintain pitch".
pub fn words(id: &str) -> String {
    let mut out = String::new();
    for (i, c) in id.chars().enumerate() {
        if i == 0 {
            out.extend(c.to_uppercase());
        } else if c.is_uppercase() {
            out.push(' ');
            out.extend(c.to_lowercase());
        } else {
            out.push(c);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_a_command_s_own_words() {
        let f = fields(r#"{"name":str,"fps":f64=23.976,"mix":"Stereo|Mono|5.1"?,"items":[id]?,"ripple":bool,"maintainPitch":bool? (kept, when left out),"range":{"start":tick,"end":tick}?} or {"other":str}"#);
        let get = |id: &str| f.iter().find(|x| x["id"] == id).unwrap_or_else(|| panic!("{id}"));
        assert_eq!(f.len(), 7);
        assert_eq!((get("name")["kind"].as_str(), get("name")["need"].as_bool()), (Some("text"), Some(true)));
        assert_eq!((get("fps")["kind"].as_str(), get("fps")["default"].as_str()), (Some("number"), Some("23.976")));
        assert_eq!(get("mix")["choices"].as_array().map(Vec::len), Some(3));
        assert_eq!(get("items")["kind"], "id");
        assert_eq!(get("maintainPitch")["name"], "Maintain pitch");
        assert_eq!(get("range")["kind"], "other");
    }

    #[test]
    fn odd_notation_is_no_form() {
        assert!(fields("").is_empty() && fields("as graphics.template.export").is_empty() && fields("{\"a").is_empty());
    }
}
