use std::io::BufRead;
fn main() {
    let mut s = gridcraft_engine::Session::new();
    s.new_workbook();
    for l in std::io::stdin().lock().lines().map_while(Result::ok) {
        let (id, p) = l.split_once(' ').unwrap_or((&l, "{}"));
        let t = std::time::Instant::now();
        let r = match s.execute(id, serde_json::from_str(p).unwrap()) { Ok(v) => serde_json::to_string(&v).unwrap(), Err(e) => format!("ERR {e}") };
        println!("── {l} [{:.1}]\n   {}", t.elapsed().as_secs_f64() * 1e3, r.chars().take(500).collect::<String>());
    }
}
