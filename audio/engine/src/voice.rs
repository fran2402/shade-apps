//! The window's ear, open to every thread of the engine: finished pictures and the running clock go
//! straight there, without waiting for the document's own thread.

use std::ffi::{CString, c_int, c_void};
use std::sync::{Mutex, RwLock};

use serde_json::Value;
use shade_office_bridge::{Hear, PICTURE, Picture, STATE};

struct Ear(Hear, *mut c_void);
// The callback only copies what it gets and queues it for the window's thread. `close` waits for
// calls under way, and the window outlives the engine.
unsafe impl Send for Ear {}
unsafe impl Sync for Ear {}

static EAR: RwLock<Option<Ear>> = RwLock::new(None);
/// Pictures the window stopped watching since the engine last looked.
static DROPPED: Mutex<Vec<String>> = Mutex::new(vec![]);

pub fn open(hear: Hear, user: *mut c_void) {
    *EAR.write().unwrap_or_else(|e| e.into_inner()) = Some(Ear(hear, user));
}

/// Nothing is heard after this returns.
pub fn close() {
    *EAR.write().unwrap_or_else(|e| e.into_inner()) = None;
}

pub fn state(patch: &Value) {
    let ear = EAR.read().unwrap_or_else(|e| e.into_inner());
    if let (Some(e), Ok(s)) = (ear.as_ref(), CString::new(patch.to_string())) {
        (e.0)(e.1, STATE, 0, s.as_ptr(), std::ptr::null(), 0, 0);
    }
}

pub fn picture(key: &str, p: &Picture) {
    if p.w == 0 || p.h == 0 || p.rgba.len() != p.w as usize * p.h as usize * 4 {
        return;
    }
    let ear = EAR.read().unwrap_or_else(|e| e.into_inner());
    if let (Some(e), Ok(s)) = (ear.as_ref(), CString::new(key)) {
        (e.0)(e.1, PICTURE, 0, s.as_ptr(), p.rgba.as_ptr(), p.w as c_int, p.h as c_int);
    }
}

pub fn dropped(key: String) {
    DROPPED.lock().unwrap_or_else(|e| e.into_inner()).push(key);
}

pub fn take_dropped() -> Vec<String> {
    std::mem::take(&mut *DROPPED.lock().unwrap_or_else(|e| e.into_inner()))
}
