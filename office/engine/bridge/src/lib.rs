//! What the three office engines have in common: a thread of their own for the document, a small C
//! interface to ask it things, and the care for what isn't saved yet.
//!
//! The window asks (`so_ask`, a word and JSON) and never waits. Per round of asks the thread sends
//! back, in this order: the pictures being watched that changed, the parts of the state that
//! changed, then the answers. So a caret never runs ahead of the page it stands on.
//!
//! Handled here: watch, unwatch, new, open, save, copy, recovered, recover, forget. Everything else
//! goes to the app's own `ask`.

use std::collections::HashMap;
use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

pub mod client;
pub mod spell;

pub use serde_json;
use serde_json::{Map, Value, json};

/// Pixels, RGBA, premultiplied, row by row.
pub struct Picture {
    pub w: u32,
    pub h: u32,
    pub rgba: Vec<u8>,
}

pub struct Want {
    pub key: String,
    pub arg: Value,
}

pub type Copier = Box<dyn FnOnce(&Path) -> Result<(), String> + Send>;

pub trait App: Sized {
    /// Where recovery copies go, and the extension they get (the engine's own full format).
    const NAME: &'static str;
    const EXT: &'static str;

    fn new() -> Self;
    fn ask(&mut self, what: &str, arg: &Value) -> Result<Value, String>;
    /// Everything the window shows, by part. Only parts that changed are sent.
    fn state(&mut self) -> Map<String, Value>;
    /// Something that changes whenever the picture would come out differently. `None`: no such picture.
    fn stamp(&mut self, want: &Want) -> Option<u64>;
    fn draw(&mut self, wants: &[&Want]) -> Vec<Option<Picture>>;

    fn create(&mut self, arg: &Value) -> Result<Value, String>;
    fn open(&mut self, path: &str, arg: &Value) -> Result<Value, String>;
    /// `None`: to the file it came from.
    fn save(&mut self, path: Option<&str>, arg: &Value) -> Result<Value, String>;
    /// A copy in the app's own format; the document stays unsaved and keeps its name.
    fn copy_to(&mut self, path: &Path) -> Result<(), String>;
    /// The same as a job for another thread, so that a large document's copy holds nothing up.
    fn copier(&mut self) -> Option<Copier> {
        None
    }
    /// Whether a picture is waited for. The others are drawn one by one when nothing is asked.
    fn urgent(&self, _key: &str) -> bool {
        true
    }
    /// A recovered copy is open: it belongs to `path` (if any) and is not saved yet.
    fn adopt(&mut self, path: Option<&str>, title: &str);
    fn path(&self) -> Option<String>;
    fn title(&self) -> String;
    fn dirty(&self) -> bool;
    /// Changes with every edit.
    fn rev(&self) -> u64;
}

pub type Hear = extern "C" fn(user: *mut c_void, kind: c_int, id: u64, json: *const c_char, pixels: *const u8, w: c_int, h: c_int);
pub const ANSWER: c_int = 0;
pub const STATE: c_int = 1;
pub const PICTURE: c_int = 2;

struct Ask {
    id: u64,
    what: String,
    arg: Value,
}

/// The window's end of it.
pub struct Handle {
    asks: Option<Sender<Ask>>,
    thread: Option<std::thread::JoinHandle<()>>,
}

struct User(Hear, *mut c_void);
// The window's callback only hands what it gets on to its own thread, and outlives the worker:
// so_free joins it.
unsafe impl Send for User {}

impl User {
    fn tell(&self, kind: c_int, id: u64, v: &Value) {
        let Ok(s) = CString::new(v.to_string()) else { return };
        (self.0)(self.1, kind, id, s.as_ptr(), std::ptr::null(), 0, 0);
    }
    fn picture(&self, key: &str, p: &Picture) {
        if p.rgba.len() != p.w as usize * p.h as usize * 4 {
            return;
        }
        let Ok(s) = CString::new(key) else { return };
        (self.0)(self.1, PICTURE, 0, s.as_ptr(), p.rgba.as_ptr(), p.w as c_int, p.h as c_int);
    }
}

impl Handle {
    pub fn new<A: App + 'static>(hear: Hear, user: *mut c_void) -> Handle {
        let (tx, rx) = channel();
        let user = User(hear, user);
        let thread = std::thread::Builder::new()
            .name(format!("office-{}", A::NAME))
            .stack_size(32 << 20) // deep documents nest deep
            .spawn(move || {
                let user = user;
                Worker::<A>::new().run(rx, &user)
            })
            .ok();
        Handle { asks: Some(tx), thread }
    }
    /// # Safety
    /// `what` and `arg` are NUL-terminated or null.
    pub unsafe fn ask(&self, id: u64, what: *const c_char, arg: *const c_char) {
        let text = |p: *const c_char| if p.is_null() { String::new() } else { unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned() };
        let arg = serde_json::from_str(&text(arg)).unwrap_or(Value::Null);
        if let Some(tx) = &self.asks {
            let _ = tx.send(Ask { id, what: text(what), arg });
        }
    }
}

impl Drop for Handle {
    fn drop(&mut self) {
        self.asks = None;
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

/// How a file on disk looked when it was read or written, to see whether something else wrote it since.
fn seen(path: &str) -> Option<(SystemTime, u64)> {
    let m = std::fs::metadata(path).ok()?;
    Some((m.modified().ok()?, m.len()))
}

const KEEP_EVERY: Duration = Duration::from_secs(20);

struct Worker<A> {
    app: A,
    sent: Map<String, Value>,
    watched: Vec<Want>,
    drawn: HashMap<String, u64>,
    disk: Option<(String, (SystemTime, u64))>,
    keep: Keep,
}

impl<A: App> Worker<A> {
    fn new() -> Self {
        Worker { app: A::new(), sent: Map::new(), watched: vec![], drawn: HashMap::new(), disk: None, keep: Keep::new(A::NAME, A::EXT) }
    }

    fn run(mut self, rx: Receiver<Ask>, user: &User) {
        let mut more = self.show(user);
        loop {
            let first = match rx.recv_timeout(if more { Duration::ZERO } else { KEEP_EVERY }) {
                Ok(a) => Some(a),
                Err(RecvTimeoutError::Timeout) => None,
                Err(RecvTimeoutError::Disconnected) => break,
            };
            let mut round: Vec<Ask> = first.into_iter().collect();
            while let Ok(a) = rx.try_recv() {
                // of a pointer's moves (or a view's) waiting in a row only the last counts
                if matches!(a.what.as_str(), "drag" | "hover" | "view")
                    && let Some(last) = round.last_mut()
                    && last.what == a.what
                    && last.id == 0
                {
                    *last = a;
                    continue;
                }
                round.push(a);
            }
            let mut answers = vec![];
            for a in round {
                let r = catch_unwind(AssertUnwindSafe(|| self.handle(&a.what, &a.arg)))
                    .unwrap_or_else(|_| Err("Something in the document engine went wrong; nothing was changed".into()));
                match r {
                    Ok(v) if a.id != 0 => answers.push((a.id, json!({ "value": v }))),
                    Ok(_) => {}
                    Err(e) => answers.push((a.id, json!({ "error": e, "what": a.what }))),
                }
            }
            more = self.show(user);
            for (id, v) in answers {
                user.tell(ANSWER, id, &v);
            }
            self.keep_copy();
        }
        // closed by the window, which has asked about unsaved work: nothing to recover
        self.keep.forget();
    }

    fn handle(&mut self, what: &str, arg: &Value) -> Result<Value, String> {
        let text = |k: &str| arg.get(k).and_then(Value::as_str);
        match what {
            "watch" => {
                let key = text("key").ok_or("no key")?.to_string();
                self.watched.retain(|w| w.key != key);
                self.watched.push(Want { key, arg: arg.clone() });
                Ok(Value::Null)
            }
            "unwatch" => {
                let key = text("key").unwrap_or("");
                self.watched.retain(|w| w.key != key);
                self.drawn.remove(key);
                Ok(Value::Null)
            }
            "new" => {
                let v = self.app.create(arg)?;
                self.disk = None;
                self.keep.forget();
                Ok(v)
            }
            "open" => {
                let path = text("path").ok_or("No file was named")?.to_string();
                let was = seen(&path);
                let v = self.app.open(&path, arg)?;
                self.disk = was.map(|s| (path, s));
                self.keep.forget();
                Ok(v)
            }
            "save" => {
                let to = text("path").map(str::to_string).or_else(|| self.app.path()).ok_or("The document has no file yet")?;
                let force = arg.get("force").and_then(Value::as_bool).unwrap_or(false);
                if !force
                    && let Some((path, was)) = &self.disk
                    && *path == to
                    && seen(&to).is_some_and(|now| now != *was)
                {
                    return Err("changed-on-disk".into());
                }
                let own = self.app.path().as_deref() == Some(to.as_str());
                let v = self.app.save((!own).then_some(to.as_str()), arg)?;
                self.disk = seen(&to).map(|s| (to, s));
                self.keep.forget();
                Ok(v)
            }
            "recovered" => Ok(self.keep.left_behind()),
            "recover" => {
                let id = text("id").ok_or("no id")?;
                let (file, about) = self.keep.entry(id).ok_or("That copy is gone")?;
                self.app.open(&file.to_string_lossy(), &Value::Null)?;
                let of = about.get("path").and_then(Value::as_str).filter(|p| !p.is_empty());
                self.app.adopt(of, about.get("title").and_then(Value::as_str).unwrap_or("Recovered"));
                self.disk = None;
                // the old copy stays until this one is kept under its own name
                self.keep.replaces = Some(id.to_string());
                self.keep_copy();
                Ok(Value::Null)
            }
            "forget" => {
                match text("id") {
                    Some(id) => self.keep.remove(id),
                    None => self.keep.forget(),
                }
                Ok(Value::Null)
            }
            _ => self.app.ask(what, arg),
        }
    }

    /// Whether pictures are left to draw.
    fn show(&mut self, user: &User) -> bool {
        let app = &mut self.app;
        let drawn = &self.drawn;
        let watched = &self.watched;
        let new = catch_unwind(AssertUnwindSafe(|| {
            let mut stamps = vec![];
            let mut wants: Vec<&Want> = vec![];
            let mut left = 0;
            for w in watched {
                let Some(s) = app.stamp(w) else { continue };
                if drawn.get(&w.key) != Some(&s) {
                    if !app.urgent(&w.key) {
                        left += 1;
                        if left > 1 {
                            continue;
                        }
                    }
                    stamps.push(s);
                    wants.push(w);
                }
            }
            let pics = if wants.is_empty() { vec![] } else { app.draw(&wants) };
            (wants.iter().map(|w| w.key.clone()).zip(stamps).zip(pics).collect::<Vec<_>>(), left > 1)
        }));
        let (new, more) = new.unwrap_or_default();
        for ((key, stamp), pic) in new {
            if let Some(p) = pic {
                user.picture(&key, &p);
            }
            self.drawn.insert(key, stamp);
        }
        let Ok(now) = catch_unwind(AssertUnwindSafe(|| self.app.state())) else { return false };
        let mut patch = Map::new();
        for (k, v) in &now {
            if self.sent.get(k) != Some(v) {
                patch.insert(k.clone(), v.clone());
            }
        }
        if !patch.is_empty() {
            user.tell(STATE, 0, &Value::Object(patch));
        }
        self.sent = now;
        more
    }

    fn keep_copy(&mut self) {
        if !self.app.dirty() {
            self.keep.forget();
            return;
        }
        let rev = self.app.rev();
        if self.keep.writing.as_ref().is_some_and(|w| !w.is_finished()) {
            return;
        }
        if self.keep.rev == Some(rev) || (self.keep.rev.is_some() && self.keep.at.elapsed() < KEEP_EVERY) {
            return;
        }
        let file = self.keep.file();
        if std::fs::create_dir_all(&self.keep.dir).is_err() {
            return;
        }
        private(&self.keep.dir);
        let part = file.with_extension(format!("part.{}", A::EXT));
        let about = json!({ "path": self.app.path(), "title": self.app.title(), "time": secs(), "pid": std::process::id() });
        let old = self.keep.replaces.take().and_then(|id| self.keep.entry(&id)).map(|(f, _)| f);
        let app = &mut self.app;
        let Ok(job) = catch_unwind(AssertUnwindSafe(|| match app.copier() {
            Some(job) => Ok(job),
            None => app.copy_to(&part).map(|()| Box::new(|_: &Path| Ok(())) as Copier),
        })) else {
            return;
        };
        self.keep.at = Instant::now();
        self.keep.rev = Some(rev);
        let write = move || {
            if job.and_then(|job| job(&part)).is_err() || std::fs::rename(&part, &file).is_err() {
                let _ = std::fs::remove_file(&part);
                return;
            }
            let _ = std::fs::write(file.with_extension("json"), about.to_string());
            if let Some(old) = old {
                let _ = std::fs::remove_file(old.with_extension("json"));
                let _ = std::fs::remove_file(old);
            }
        };
        self.keep.writing = std::thread::Builder::new().name("office-keep".into()).spawn(write).ok();
    }
}

fn secs() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

/// Unsaved documents are nobody else's to read.
fn private(dir: &Path) {
    use std::os::unix::fs::PermissionsExt;
    let _ = std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700));
}

static NTH: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);

/// Copies of unsaved work, for after a crash or a power cut.
struct Keep {
    dir: PathBuf,
    ext: &'static str,
    id: String,
    rev: Option<u64>,
    at: Instant,
    replaces: Option<String>,
    /// The copy on its way to the disk.
    writing: Option<std::thread::JoinHandle<()>>,
}

impl Keep {
    fn new(name: &str, ext: &'static str) -> Keep {
        let data = std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).filter(|p| p.is_absolute());
        let data = data.unwrap_or_else(|| PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".local/share"));
        Keep { dir: data.join("shade-office").join(name), ext, id: format!("{}-{}-{}", std::process::id(), secs(), NTH.fetch_add(1, std::sync::atomic::Ordering::Relaxed)), rev: None, at: Instant::now(), replaces: None, writing: None }
    }
    fn file(&self) -> PathBuf {
        self.dir.join(format!("{}.{}", self.id, self.ext))
    }
    fn forget(&mut self) {
        if self.rev.take().is_some() {
            // (else it would appear after it was forgotten)
            if let Some(w) = self.writing.take() {
                let _ = w.join();
            }
            let id = self.id.clone();
            self.remove(&id);
        }
    }
    fn remove(&self, id: &str) {
        if let Some((file, _)) = self.entry(id) {
            let _ = std::fs::remove_file(file.with_extension("json"));
            let _ = std::fs::remove_file(file);
        }
    }
    fn entry(&self, id: &str) -> Option<(PathBuf, Value)> {
        if id.is_empty() || !id.bytes().all(|b| b.is_ascii_digit() || b == b'-') {
            return None;
        }
        let file = self.dir.join(format!("{id}.{}", self.ext));
        let about = serde_json::from_str(&std::fs::read_to_string(file.with_extension("json")).ok()?).ok()?;
        file.exists().then_some((file, about))
    }
    /// Copies whose window is no longer there, newest first.
    fn left_behind(&self) -> Value {
        let mut all: Vec<Value> = vec![];
        for e in std::fs::read_dir(&self.dir).into_iter().flatten().flatten() {
            let p = e.path();
            if p.extension().is_none_or(|x| x != "json") {
                continue;
            }
            let Some(id) = p.file_stem().and_then(|s| s.to_str()) else { continue };
            let Some((_, mut about)) = self.entry(id) else { continue };
            let pid = about.get("pid").and_then(Value::as_u64).unwrap_or(0);
            let alive = std::fs::read_to_string(format!("/proc/{pid}/comm")).is_ok_and(|c| c.starts_with("shade-"));
            if id != self.id && !alive {
                about["id"] = json!(id);
                all.push(about);
            }
        }
        all.sort_by_key(|a| std::cmp::Reverse(a.get("time").and_then(Value::as_u64)));
        Value::Array(all)
    }
}

/// The C interface of an engine library: `office!(Word);`
#[macro_export]
macro_rules! office {
    ($app:ty) => {
        #[unsafe(no_mangle)]
        pub extern "C" fn so_new(hear: $crate::Hear, user: *mut std::ffi::c_void) -> *mut $crate::Handle {
            Box::into_raw(Box::new($crate::Handle::new::<$app>(hear, user)))
        }
        /// # Safety
        /// `h` came from `so_new` and is not used again.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn so_free(h: *mut $crate::Handle) {
            if !h.is_null() {
                drop(unsafe { Box::from_raw(h) });
            }
        }
        /// # Safety
        /// `h` came from `so_new`; the texts are NUL-terminated.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn so_ask(h: *const $crate::Handle, id: u64, what: *const std::ffi::c_char, arg: *const std::ffi::c_char) {
            if let Some(h) = unsafe { h.as_ref() } {
                unsafe { h.ask(id, what, arg) };
            }
        }
    };
}

// ── small helpers the adapters share

pub fn text<'a>(v: &'a Value, k: &str) -> Option<&'a str> {
    v.get(k).and_then(Value::as_str)
}
pub fn num(v: &Value, k: &str) -> f64 {
    v.get(k).and_then(Value::as_f64).unwrap_or(0.0)
}
pub fn yes(v: &Value, k: &str) -> bool {
    v.get(k).and_then(Value::as_bool).unwrap_or(false)
}
pub fn hash(parts: impl std::hash::Hash) -> u64 {
    use std::hash::{DefaultHasher, Hasher};
    let mut h = DefaultHasher::new();
    parts.hash(&mut h);
    h.finish()
}
