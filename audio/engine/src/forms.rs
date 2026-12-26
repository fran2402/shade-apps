//! Every command SoundCraft has says what it takes in a line of its own notation:
//! `{name?: 'Untitled', format?: wav|aiff|flac, db: -144..12 | delta_db}`. Read here into fields the
//! window can ask for.

use serde_json::{Value, json};

/// The fields of the first form in `doc`, in order.
pub fn fields(doc: &str) -> Vec<Value> {
    let Some(body) = first_object(doc) else { return vec![] };
    split(body, ',').into_iter().filter_map(field).collect()
}

fn first_object(s: &str) -> Option<&str> {
    let start = s.find('{')?;
    let mut depth = 0i32;
    for (i, c) in s[start..].char_indices() {
        match c {
            '{' | '[' | '(' => depth += 1,
            '}' | ']' | ')' => {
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
    let (mut depth, mut from, mut out) = (0i32, 0, vec![]);
    for (i, c) in s.char_indices() {
        match c {
            '{' | '[' | '(' | '<' => depth += 1,
            '}' | ']' | ')' | '>' => depth -= 1,
            _ if c == at && depth == 0 => {
                out.push(&s[from..i]);
                from = i + c.len_utf8();
            }
            _ => {}
        }
    }
    out.push(&s[from..]);
    out
}

fn field(s: &str) -> Option<Value> {
    let (name, kind) = s.split_once(':').unwrap_or((s, ""));
    // "a | b": either of them; the first is asked for
    let name = name.split('|').next()?.trim();
    let (name, need) = name.strip_suffix('?').map_or((name, true), |n| (n, false));
    if name.is_empty() || !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
        return None;
    }
    let kind = kind.split(" (").next().unwrap_or("").trim().trim_matches('\'');
    let parts: Vec<&str> = split(kind, '|').into_iter().map(|p| p.trim().trim_matches('\'')).collect();
    let word = |p: &&str| !p.is_empty() && !p.contains("..") && p.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, ' ' | '_' | '-' | '/' | '.')) && !matches!(*p, "id" | "null" | "name" | "samples" | "number" | "bus name");
    let choices: Vec<&str> = if parts.len() > 1 && parts.iter().all(|p| word(p)) { parts.clone() } else { vec![] };
    let first = parts[0];
    let what = match first {
        _ if !choices.is_empty() => "choice",
        "bool" | "true" | "false" => "switch",
        _ if matches!(name, "at" | "start" | "end" | "from" | "to" | "length" | "position") || first.starts_with("position") || first.starts_with("samples") => "time",
        _ if matches!(name, "tracks" | "track" | "clip" | "clips" | "sources") || first == "id" || first.starts_with("[id") => "id",
        _ if first.contains("..") || first.parse::<f64>().is_ok() || first == "n" || matches!(name, "count" | "db" | "delta_db" | "ratio" | "bpm" | "numerator" | "denominator" | "slot" | "number") => "number",
        _ if first.starts_with(['[', '{']) => "other",
        _ => "text",
    };
    let default = match what {
        "number" => first.parse::<f64>().ok().map(|_| first.to_string()),
        "switch" => matches!(first, "true" | "false").then(|| first.to_string()),
        "choice" if !need => Some(first.to_string()),
        _ => None,
    };
    Some(json!({ "id": name, "name": words(name), "kind": what, "need": need && default.is_none(), "choices": choices, "default": default }))
}

/// A command's name with the submenu it is in: "All Automation" alone could be cut, copied or cleared.
pub fn label(own: &str, menu: &[&str]) -> String {
    let own = own.trim_end_matches(['…', '.']);
    match menu.get(1) {
        Some(sub) if !own.starts_with(sub) => format!("{}: {own}", sub.trim_end_matches(['…', '.'])),
        _ => own.to_string(),
    }
}

/// `sample_rate` as it is said: "Sample rate".
pub fn words(id: &str) -> String {
    let t = id.replace('_', " ").replace("db", "dB").replace(" ms", " (ms)");
    let mut c = t.chars();
    c.next().map_or(String::new(), |f| f.to_uppercase().chain(c).collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_a_command_s_own_words() {
        let f = fields("{shape?: linear|equal power|s-curve, db: -144..12 | delta_db, tracks?, start?, count?: 1, dither?: true, path | paths: [..], name?: 'Untitled', side: in|out, by: samples|{seconds}} (and more)");
        let get = |id: &str| f.iter().find(|x| x["id"] == id).unwrap_or_else(|| panic!("{id}"));
        assert_eq!(get("shape")["choices"].as_array().unwrap().len(), 3);
        assert_eq!((get("db")["kind"].as_str(), get("db")["need"].as_bool()), (Some("number"), Some(true)));
        assert_eq!((get("tracks")["kind"].as_str(), get("start")["kind"].as_str()), (Some("id"), Some("time")));
        assert_eq!((get("count")["default"].as_str(), get("dither")["kind"].as_str()), (Some("1"), Some("switch")));
        assert_eq!((get("path")["need"].as_bool(), get("name")["kind"].as_str()), (Some(true), Some("text")));
        assert_eq!((get("side")["need"].as_bool(), get("by")["kind"].as_str()), (Some(true), Some("time")));
        assert!(fields("").is_empty() && fields("{}").is_empty() && fields("{a").is_empty());
    }
}
