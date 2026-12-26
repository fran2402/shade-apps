use std::io::BufRead;
fn main() {
    let mut s = deckcraft_engine::Session::with_new();
    let cut: usize = std::env::var("CUT").ok().and_then(|c| c.parse().ok()).unwrap_or(900);
    for l in std::io::stdin().lock().lines().map_while(Result::ok) {
        let (id, p) = l.split_once(' ').unwrap_or((&l, "{}"));
        let t = std::time::Instant::now();
        let r = match s.execute(id, &serde_json::from_str(p).unwrap()) { Ok(v) => v.to_string(), Err(e) => format!("ERR {e}") };
        println!("── {l} [{:.1}]\n   {}", t.elapsed().as_secs_f64() * 1e3, r.chars().take(cut).collect::<String>());
    }
}
