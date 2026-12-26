//! The C interface shade-develop's Qt side calls (`engine.h`). Every string is UTF-8 JSON or a path.

mod core;
mod view;
#[cfg(test)]
mod tests;

use core::{Ask, Job, Tell};
use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::sync::mpsc::Sender;

/// kind 0: a picture (`pixels`, w × h RGBA8, valid during the call; `json`: its facts); 1: state; 2: exported; 4: what there is
/// to choose from; 5: a preset's small picture (`json`: its id as plain text); 3: an error message in `json` as plain text. Called on the worker's thread.
type Hear = extern "C" fn(user: *mut c_void, kind: c_int, json: *const c_char, pixels: *const u8, w: c_int, h: c_int);

struct User(*mut c_void);
// SAFETY: the pointer is only handed back to `Hear`, whose C++ side posts to its own thread.
unsafe impl Send for User {}
impl User {
    fn get(&self) -> *mut c_void {
        self.0
    }
}

pub struct Engine {
    asks: Sender<Ask>,
    thread: Option<std::thread::JoinHandle<()>>,
}

fn text(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    // SAFETY: C++ passes a NUL-terminated string that lives through the call.
    unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
}

#[unsafe(no_mangle)]
pub extern "C" fn sd_new(hear: Hear, user: *mut c_void) -> *mut Engine {
    let user = User(user);
    let (asks, thread) = core::start(move |t| {
        let say = |kind, s: String| {
            let s = CString::new(s.replace('\0', " ")).unwrap_or_default();
            hear(user.get(), kind, s.as_ptr(), std::ptr::null(), 0, 0);
        };
        match t {
            Tell::Picture { w, h, rgba, facts } => {
                let facts = CString::new(facts.to_string()).unwrap_or_default();
                hear(user.get(), 0, facts.as_ptr(), rgba.as_ptr().cast(), w as c_int, h as c_int);
            }
            Tell::Glimpse { preset, w, h, rgba } => {
                let id = CString::new(preset).unwrap_or_default();
                hear(user.get(), 5, id.as_ptr(), rgba.as_ptr().cast(), w as c_int, h as c_int);
            }
            Tell::State(v) => say(1, v.to_string()),
            Tell::Exported(v) => say(2, v.to_string()),
            Tell::Failed(e) => say(3, e),
            Tell::Lists(v) => say(4, v.to_string()),
        }
    });
    Box::into_raw(Box::new(Engine { asks, thread: Some(thread) }))
}

/// Stops the worker and waits for it: no `Hear` call comes after this returns.
///
/// # Safety
/// `e` is from [`sd_new`] and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sd_free(e: *mut Engine) {
    if e.is_null() {
        return;
    }
    // SAFETY: see above.
    let mut e = unsafe { Box::from_raw(e) };
    let _ = e.asks.send(Ask::Quit);
    if let Some(t) = e.thread.take() {
        let _ = t.join();
    }
}

/// `what`: open (a path, b where its edits are kept), view (x × y, b: null or the part to draw, [x, y, w, h] in 0 … 1), set (a control, x value), begin (a label), end,
/// run (a command, b JSON params), before (x: 1 or 0), look (b: see `Ask::Look`), glimpses (b: preset ids, x: amount, y: long edge in pixels), tracks (b: control ids, x × y pixels each), copy, paste (b: `{ groups }`),
/// export (b: `{ jobs: [[photo, edits, file], …], params }`), stopExport.
///
/// # Safety
/// `e` is a live engine from [`sd_new`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sd_ask(e: *const Engine, what: *const c_char, a: *const c_char, b: *const c_char, x: f64, y: f64) {
    // SAFETY: see above.
    let Some(e) = (unsafe { e.as_ref() }) else { return };
    let (a, b) = (text(a), text(b));
    let params = || serde_json::from_str(&b).unwrap_or_else(|_| serde_json::json!({}));
    let ask = match text(what).as_str() {
        "open" => Ask::Open { path: a, edits: b.into() },
        "view" => Ask::View { w: x as usize, h: y as usize, part: serde_json::from_str(&b).ok() },
        "set" => Ask::Set { control: a, value: x },
        "begin" => Ask::Begin { label: a },
        "end" => Ask::End,
        "run" => Ask::Run { params: params(), command: a },
        "before" => Ask::Before(x != 0.0),
        "look" => Ask::Look(params()),
        "glimpses" => Ask::Glimpses { presets: serde_json::from_str(&b).unwrap_or_default(), amount: x, edge: y.max(0.0) as usize },
        "tracks" => Ask::Tracks { controls: serde_json::from_str(&b).unwrap_or_default(), w: x.max(0.0) as usize, h: y.max(0.0) as usize },
        "copy" => Ask::Copy,
        "paste" => Ask::Paste { groups: serde_json::from_value(params()["groups"].take()).unwrap_or_default() },
        "export" => {
            let mut p = params();
            let jobs: Vec<[String; 3]> = serde_json::from_value(p["jobs"].take()).unwrap_or_default();
            Ask::Export { jobs: jobs.into_iter().map(|[path, edits, to]| Job { path, edits: edits.into(), to }).collect(), params: p["params"].take() }
        }
        "stopExport" => Ask::StopExport,
        _ => return,
    };
    let _ = e.asks.send(ask);
}

/// A small RGBA8 picture of `path`; free it with [`sd_thumb_free`]. Null when it has none. Any thread.
///
/// # Safety
/// `w` and `h` point to writable ints.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sd_thumb(path: *const c_char, edits: *const c_char, edge: c_int, w: *mut c_int, h: *mut c_int) -> *mut u8 {
    let (path, edits) = (text(path), text(edits));
    let made = std::panic::catch_unwind(|| core::thumb(&path, edits.as_ref(), edge.max(16) as usize)).ok().flatten();
    let Some((pw, ph, px)) = made else { return std::ptr::null_mut() };
    // SAFETY: see above.
    unsafe {
        *w = pw as c_int;
        *h = ph as c_int;
    }
    Box::into_raw(px.into_boxed_slice()).cast()
}

/// # Safety
/// `p` is from [`sd_thumb`], with the size it gave.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sd_thumb_free(p: *mut u8, w: c_int, h: c_int) {
    if !p.is_null() {
        // SAFETY: see above.
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(p.cast::<[u8; 4]>(), w as usize * h as usize)) });
    }
}
