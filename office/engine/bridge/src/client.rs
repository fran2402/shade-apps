//! The window's side of the C interface, for the engines' tests and probes.

use std::collections::HashMap;
use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::Duration;

use serde_json::{Map, Value};

use crate::{ANSWER, App, Handle, STATE};

enum Heard {
    Answer(u64, Value),
    State(Value),
    Picture(String, u32, u32, Vec<u8>),
}

pub struct Client {
    handle: Handle,
    heard: Receiver<Heard>,
    _tx: Box<Sender<Heard>>,
    next: u64,
    pub state: Map<String, Value>,
    pub pictures: HashMap<String, (u32, u32, Vec<u8>)>,
}

extern "C" fn hear(user: *mut c_void, kind: c_int, id: u64, json: *const c_char, pixels: *const u8, w: c_int, h: c_int) {
    let tx = unsafe { &*(user as *const Sender<Heard>) };
    let text = unsafe { CStr::from_ptr(json) }.to_string_lossy();
    let _ = tx.send(match kind {
        ANSWER => Heard::Answer(id, serde_json::from_str(&text).unwrap_or_default()),
        STATE => Heard::State(serde_json::from_str(&text).unwrap_or_default()),
        _ => Heard::Picture(text.into_owned(), w as u32, h as u32, unsafe { std::slice::from_raw_parts(pixels, (w * h * 4) as usize) }.to_vec()),
    });
}

impl Client {
    pub fn new<A: App + 'static>() -> Client {
        let (tx, heard) = channel();
        let tx = Box::new(tx);
        let user = &*tx as *const Sender<Heard> as *mut c_void;
        Client { handle: Handle::new::<A>(hear, user), heard, _tx: tx, next: 1, state: Map::new(), pictures: HashMap::new() }
    }

    pub fn ask(&mut self, what: &str, arg: Value) -> Result<Value, String> {
        let id = self.next;
        self.next += 1;
        let (w, a) = (CString::new(what).unwrap(), CString::new(arg.to_string()).unwrap());
        unsafe { self.handle.ask(id, w.as_ptr(), a.as_ptr()) };
        loop {
            match self.heard.recv_timeout(Duration::from_secs(60)).map_err(|e| e.to_string())? {
                Heard::Answer(i, v) if i == id => {
                    return match v.get("error") {
                        Some(e) => Err(e.as_str().unwrap_or("").to_string()),
                        None => Ok(v["value"].clone()),
                    };
                }
                Heard::Answer(..) => {}
                Heard::State(Value::Object(m)) => self.state.extend(m),
                Heard::State(_) => {}
                Heard::Picture(k, w, h, p) => {
                    self.pictures.insert(k, (w, h, p));
                }
            }
        }
    }

    pub fn run(&mut self, id: &str, params: Value) -> Result<Value, String> {
        self.ask("run", serde_json::json!({ "id": id, "params": params }))
    }

    /// Asks from standard input, a line each (`run {"id": …}`), with the answers and what changed.
    pub fn probe<A: App + 'static>() {
        let mut c = Client::new::<A>();
        for l in std::io::stdin().lines().map_while(Result::ok).filter(|l| !l.trim().is_empty()) {
            let (what, arg) = l.split_once(' ').unwrap_or((&l, "{}"));
            let (what, arg) = if what.contains('.') { ("run", format!(r#"{{"id":"{what}","params":{arg}}}"#)) } else { (what, arg.to_string()) };
            let before = c.state.clone();
            let t = std::time::Instant::now();
            let r = c.ask(what, serde_json::from_str(&arg).expect("JSON"));
            println!("── {l} [{:.1} ms]", t.elapsed().as_secs_f64() * 1e3);
            let short = |s: String| s.chars().take(std::env::var("CUT").ok().and_then(|c| c.parse().ok()).unwrap_or(700)).collect::<String>();
            println!("   {}", short(format!("{r:?}")));
            for (k, v) in &c.state {
                if before.get(k) != Some(v) {
                    println!("   {k}: {}", short(v.to_string()));
                }
            }
        }
    }
}
