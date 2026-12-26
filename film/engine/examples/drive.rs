//! Works the engine as the window does. Each line of the script: `what {json}` (waits for the answer),
//! `wait seconds`, `shot key file.ppm {watch arg}` (watches until a picture comes), `show statekey`.
use shade_film_engine::{so_ask, so_free, so_new};
use std::collections::HashMap;
use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::sync::{Condvar, Mutex};
use std::time::{Duration, Instant};

type Pictures = HashMap<String, (u32, i32, i32, Vec<u8>)>;
#[derive(Default)]
struct Heard {
    answers: HashMap<u64, String>,
    state: serde_json::Map<String, serde_json::Value>,
    pictures: Pictures,
}
static HEARD: Mutex<Option<Heard>> = Mutex::new(None);
static NEWS: Condvar = Condvar::new();

extern "C" fn hear(_: *mut c_void, kind: c_int, id: u64, json: *const c_char, px: *const u8, w: c_int, h: c_int) {
    let t = unsafe { CStr::from_ptr(json) }.to_string_lossy().into_owned();
    let mut g = HEARD.lock().unwrap();
    let g = g.get_or_insert_with(Heard::default);
    match kind {
        0 => { g.answers.insert(id, t); }
        1 => { if let Ok(serde_json::Value::Object(o)) = serde_json::from_str(&t) { g.state.extend(o); } }
        _ => {
            let v = if px.is_null() { vec![] } else { unsafe { std::slice::from_raw_parts(px, (w * h * 4) as usize) }.to_vec() };
            let e = g.pictures.entry(t).or_default();
            *e = (e.0 + 1, w, h, v);
        }
    }
    NEWS.notify_all();
}

fn main() {
    let script = std::fs::read_to_string(std::env::args().nth(1).unwrap()).unwrap();
    let h = so_new(hear, std::ptr::null_mut());
    let mut n = 0;
    let mut ask = |what: &str, arg: &str| -> u64 {
        n += 1;
        unsafe { so_ask(h, n, CString::new(what).unwrap().as_ptr(), CString::new(arg).unwrap().as_ptr()) };
        n
    };
    for line in script.lines().filter(|l| !l.trim().is_empty() && !l.starts_with('#')) {
        let (what, rest) = line.split_once(' ').unwrap_or((line, "{}"));
        let t = Instant::now();
        match what {
            "wait" => {
                let end = Instant::now() + Duration::from_secs_f64(rest.parse().unwrap());
                while Instant::now() < end { std::thread::sleep(Duration::from_millis(30)); ask("tick", "{}"); }
                let g = HEARD.lock().unwrap();
                println!("waited; pictures so far: {:?}", g.as_ref().unwrap().pictures.iter().map(|(k, p)| format!("{k}×{}", p.0)).collect::<Vec<_>>());
            }
            "show" => { let g = HEARD.lock().unwrap(); println!("{rest} = {}", g.as_ref().unwrap().state.get(rest).map_or("(none)".into(), |v| v.to_string())); }
            "shot" => {
                let mut p = rest.splitn(3, ' ');
                let (key, file, arg) = (p.next().unwrap(), p.next().unwrap(), p.next().unwrap_or("{}"));
                let was = HEARD.lock().unwrap().as_ref().and_then(|g| g.pictures.get(key).map(|p| p.0)).unwrap_or(0);
                let mut a: serde_json::Value = serde_json::from_str(arg).unwrap();
                a["key"] = key.into();
                ask("watch", &a.to_string());
                let end = Instant::now() + Duration::from_secs(6);
                loop {
                    let g = HEARD.lock().unwrap();
                    if let Some((c, w, h, v)) = g.as_ref().and_then(|g| g.pictures.get(key)) && *c > was {
                        println!("shot {key}: {w}×{h} after {:.0} ms", t.elapsed().as_secs_f64() * 1000.0);
                        let rgb: Vec<u8> = v.chunks_exact(4).flat_map(|p| [p[0], p[1], p[2]]).collect();
                        std::fs::write(file, [format!("P6 {w} {h} 255\n").into_bytes(), rgb].concat()).unwrap();
                        break;
                    }
                    if Instant::now() > end { println!("shot {key}: NOTHING CAME"); break; }
                    drop(NEWS.wait_timeout(g, Duration::from_millis(50)).unwrap());
                    ask("tick", "{}");
                }
            }
            _ => {
                let id = ask(what, rest);
                let a = loop {
                    let mut g = HEARD.lock().unwrap();
                    if let Some(a) = g.as_mut().and_then(|g| g.answers.remove(&id)) { break a; }
                    if t.elapsed() > Duration::from_secs(30) { break "TIMEOUT".into(); }
                    drop(NEWS.wait_timeout(g, Duration::from_millis(50)).unwrap());
                };
                println!("{what} {} → {} ({:.0} ms)", rest.chars().take(90).collect::<String>(), a.chars().take(std::env::var("LONG").ok().and_then(|v| v.parse().ok()).unwrap_or(700)).collect::<String>(), t.elapsed().as_secs_f64() * 1000.0);
            }
        }
    }
    unsafe { so_free(h) };
}
