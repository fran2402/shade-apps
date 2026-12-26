use filmcraft_engine::{commands::command_specs, Session};
fn main() {
    let mut s = Session::default();
    let out = std::env::args().nth(1).unwrap();
    let mut t = String::new();
    for c in command_specs() {
        t += &format!("{} | {} | {} | {} | {} | {}\n", c.id, c.label, c.menu.join(">"), c.shortcut.unwrap_or(""), if c.journal { "cmd" } else { "query" }, c.params.replace('\n', " "));
    }
    std::fs::write(format!("{out}/registry.txt"), t).unwrap();
    s.execute("file.openDemoProject", serde_json::json!({})).unwrap();
    let mut run = |id: &str, p: serde_json::Value| {
        let r = s.execute(id, p);
        let v = match r { Ok(v) => serde_json::to_string_pretty(&v).unwrap(), Err(e) => format!("ERR {e}") };
        std::fs::write(format!("{out}/{id}.json"), v).unwrap();
    };
    for id in std::env::args().skip(2) { run(&id, serde_json::json!({})) }
}
