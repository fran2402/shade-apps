//! What FilmCraft can't write or read itself, by way of the `ffmpeg` on this computer: H.265, AV1 and
//! AVI are made of a ProRes master from FilmCraft's own export queue; old DivX, Xvid and DV files
//! become ProRes before they are brought in. Both work on files beside the finished one, which gets
//! its name only when it is whole.

use std::io::{BufRead, BufReader, Read};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread::JoinHandle;

use filmcraft_engine::Session;
use serde_json::{Value, json};
use shade_office_bridge::{text, yes};

/// Ours are numbered far above FilmCraft's jobs and queue.
const FIRST: u64 = 1 << 40;

#[derive(Default)]
struct Step {
    progress: Mutex<f64>,
    end: Mutex<Option<Result<(), String>>>,
    stop: AtomicBool,
}

enum At {
    /// FilmCraft makes the master: the number in its queue.
    Master(u64),
    Turning(Arc<Step>, Option<JoinHandle<()>>),
    Done,
    Stopped,
    Failed(String),
}

enum For {
    /// What was asked for, to try again.
    Film(Value),
    /// Where it goes, and in which document.
    Media { bin: Option<u64>, epoch: u64, from: String },
}

struct Work {
    id: u64,
    what: For,
    to: &'static str,
    quality: String,
    /// What it is made of; ours to delete when it is a master.
    source: PathBuf,
    out: PathBuf,
    at: At,
    master: f64,
}

#[derive(Default)]
pub struct Outside {
    work: Vec<Work>,
    last: u64,
}

/// What came in through a conversion: the item, and the old file it was.
pub struct Came {
    pub item: u64,
    pub from: String,
}

fn tool(name: &str) -> Command {
    let mut c = Command::new("nice");
    c.args(["-n", "10", name]).stdin(Stdio::null());
    c
}

/// The formats this computer's ffmpeg can write.
pub fn can() -> Value {
    static CAN: OnceLock<Value> = OnceLock::new();
    CAN.get_or_init(|| {
        let l = Command::new("ffmpeg").args(["-hide_banner", "-encoders"]).stdin(Stdio::null()).output().map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
        let has = |n: &str| l.split_whitespace().any(|w| w == n);
        json!({ "hevc": has("libx265"), "av1": has("libsvtav1"), "avi": has("mjpeg") })
    })
    .clone()
}

fn known(to: &str) -> Option<&'static str> {
    ["hevc", "av1", "avi", "encode"].into_iter().find(|k| *k == to)
}

/// The arguments between the input and the output.
fn recipe(to: &str, quality: &str) -> Vec<String> {
    let pick = |small, middle, best| match quality {
        "small" => small,
        "best" => best,
        _ => middle,
    };
    let s = match to {
        "hevc" => format!("-vf crop=trunc(iw/2)*2:trunc(ih/2)*2 -c:v libx265 -preset medium -crf {} -pix_fmt yuv420p -tag:v hvc1 -x265-params log-level=error {HD} -c:a aac -b:a 320k -movflags +faststart", pick("26", "21", "17")),
        "av1" => format!("-vf crop=trunc(iw/2)*2:trunc(ih/2)*2 -c:v libsvtav1 -preset 6 -crf {} -pix_fmt yuv420p10le {HD} -c:a aac -b:a 320k -movflags +faststart", pick("40", "30", "22")),
        // what reads AVI expects Motion JPEG in JPEG's own colors: full range, the older matrix
        "avi" => format!("-vf scale=in_color_matrix=bt709:out_color_matrix=bt601:in_range=tv:out_range=pc -c:v mjpeg -q:v {} -pix_fmt yuvj422p -c:a pcm_s16le", pick("8", "4", "2")),
        "whole" => "-vf bwdif=mode=send_frame:deint=interlaced -c:v prores_ks -profile:v 4 -vendor apl0 -pix_fmt yuv444p10le -c:a pcm_s16le".to_string(),
        _ => "-vf bwdif=mode=send_frame:deint=interlaced -c:v prores_ks -profile:v 2 -vendor apl0 -pix_fmt yuv422p10le -c:a pcm_s16le".to_string(),
    };
    s.split(' ').map(String::from).collect()
}
const HD: &str = "-color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv";

/// Seconds and height, whether it says what its colors are, and whether these are whole (4:4:4 or RGB).
fn probe(p: &Path) -> Option<(f64, u64, bool, bool)> {
    let o = Command::new("ffprobe").args(["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=height,color_space,pix_fmt:format=duration", "-of", "json"]).arg(p).stdin(Stdio::null()).output().ok()?;
    let v: Value = serde_json::from_slice(&o.stdout).ok()?;
    let s = &v["streams"][0];
    Some((v["format"]["duration"].as_str()?.parse().ok()?, s["height"].as_u64()?, s["color_space"].as_str().is_some_and(|c| c != "unknown"), s["pix_fmt"].as_str().is_some_and(|f| f.contains("444") || f.contains("rgb") || f.contains("gbr"))))
}

fn turn(source: &Path, part: &Path, args: Vec<String>, seconds: f64, step: &Step) -> Result<(), String> {
    let mut c = tool("ffmpeg")
        .args(["-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-progress", "pipe:1", "-i"])
        .arg(source)
        .args(["-map", "0:v:0", "-map", "0:a?"])
        .args(args)
        .arg(part)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("ffmpeg didn't start: {e}"))?;
    let mut err = c.stderr.take().ok_or("ffmpeg can't be heard")?;
    let said = std::thread::spawn(move || {
        let mut b = vec![];
        let _ = err.read_to_end(&mut b);
        String::from_utf8_lossy(&b).into_owned()
    });
    for l in BufReader::new(c.stdout.take().ok_or("ffmpeg can't be heard")?).lines().map_while(Result::ok) {
        if step.stop.load(Ordering::Relaxed) {
            let _ = c.kill();
            break;
        }
        if let Some(us) = l.strip_prefix("out_time_us=").and_then(|n| n.parse::<f64>().ok()) {
            *step.progress.lock().unwrap_or_else(|e| e.into_inner()) = (us / 1e6 / seconds.max(0.01)).clamp(0.0, 1.0);
        }
    }
    let ok = c.wait().map_err(|e| e.to_string())?.success();
    let said = said.join().unwrap_or_default();
    if step.stop.load(Ordering::Relaxed) {
        return Err(String::new());
    }
    if ok { Ok(()) } else { Err(format!("ffmpeg failed: {}", said.lines().last().unwrap_or("it gave no reason"))) }
}

/// A hidden neighbor of `out`.
fn beside(out: &Path, id: u64, ext: &str) -> PathBuf {
    let stem = out.file_stem().unwrap_or_default().to_string_lossy();
    out.with_file_name(format!(".{stem}.{}-{}.{ext}", std::process::id(), id - FIRST))
}

fn start(id: u64, to: &'static str, quality: &str, source: &Path, out: &Path) -> At {
    let step = Arc::new(Step::default());
    let (s, source, out, quality) = (step.clone(), source.to_path_buf(), out.to_path_buf(), quality.to_string());
    let t = std::thread::spawn(move || {
        let part = beside(&out, id, out.extension().and_then(|e| e.to_str()).unwrap_or("mov"));
        let end = probe(&source).ok_or_else(|| "ffmpeg can't read the source file".to_string()).and_then(|(seconds, height, says, whole)| {
            let mut args = recipe(if to == "old" && whole { "whole" } else { to }, &quality);
            if to == "old" && !says {
                args.extend((if height < 720 { "-color_primaries smpte170m -color_trc bt709 -colorspace smpte170m" } else { "-color_primaries bt709 -color_trc bt709 -colorspace bt709" }).split(' ').map(String::from));
            }
            turn(&source, &part, args, seconds, &s)?;
            std::fs::rename(&part, &out).map_err(|e| e.to_string())
        });
        if end.is_err() {
            let _ = std::fs::remove_file(&part);
        }
        *s.end.lock().unwrap_or_else(|e| e.into_inner()) = Some(end);
    });
    At::Turning(step, Some(t))
}

fn free(dir: &Path) -> Option<f64> {
    let o = Command::new("df").args(["--output=avail", "-B1", "--"]).arg(dir).stdin(Stdio::null()).output().ok()?;
    String::from_utf8_lossy(&o.stdout).lines().nth(1)?.trim().parse().ok()
}

/// A new file among those shade-encode takes over.
fn for_encoder(name: &str) -> Result<PathBuf, String> {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_default();
    let dir = std::env::var_os("XDG_CACHE_HOME").map(PathBuf::from).unwrap_or_else(|| home.join(".cache")).join("shade-encode/from-film");
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    // (HandBrake takes several subtitle files with commas between)
    let name = name.replace(['/', ','], "-");
    Ok((1..).map(|n| dir.join(if n == 1 { format!("{name}.mov") } else { format!("{name} {n}.mov") })).find(|p| !p.exists()).unwrap_or(dir.join("film.mov")))
}

/// Gives a master to shade-encode, with what was chosen for it: `{ name, preset, folder, encode }`.
/// With `encode` it starts at once and the master goes when it is done; else it waits there.
fn hand_over(master: &Path, a: &Value) -> std::io::Result<()> {
    let mut c = Command::new("shade-encode");
    for k in ["preset", "name", "folder"] {
        if let Some(v) = text(a, k).filter(|v| !v.is_empty()) {
            c.arg(format!("--{k}={v}"));
        }
    }
    let captions = master.with_extension("srt");
    if captions.exists() {
        c.arg("--subtitles").arg(captions);
    }
    if yes(a, "encode") {
        c.args(["--start", "--once"]);
    }
    let mut child = c.arg("--").arg(master).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn()?;
    // it ends at once when a window of it is open already
    std::thread::spawn(move || child.wait());
    Ok(())
}

fn queue(s: &mut Session) -> Vec<Value> {
    s.execute("export.queue.list", json!({})).ok().and_then(|v| v["items"].as_array().cloned()).unwrap_or_default()
}

impl Outside {
    /// Exports the film: `{ to, quality, path, start, params }`, `params` as `export.queue.add` takes them.
    /// To "encode" it has no path but what `hand_over` takes.
    pub fn export(&mut self, s: &mut Session, a: &Value) -> Result<Value, String> {
        let to = text(a, "to").and_then(known).filter(|k| *k == "encode" || yes(&can(), k)).ok_or("ffmpeg on this computer can't write that")?;
        // for shade-encode the master is what is wanted: it lies where that app may delete it again
        let out = if to == "encode" { for_encoder(text(a, "name").unwrap_or("film"))? } else { PathBuf::from(text(a, "path").ok_or("No destination chosen")?) };
        if to != "encode" && s.active_sequence().is_some_and(|q| q.settings.working_space.contains("2100")) {
            return Err("HDR isn't supported for H.265, AV1 or AVI export. Set the color to Normal in sequence settings, or export ProRes".into());
        }
        self.last += 1;
        let id = FIRST + self.last;
        let master = beside(&out, id, "mov");
        let mut p = a.get("params").cloned().filter(Value::is_object).unwrap_or(json!({}));
        p["preset"] = json!("Apple ProRes 422 HQ");
        let est = s.execute("export.resolve", p.clone()).map_err(|e| e.to_string())?["summary"]["estimated_bytes"].as_f64().unwrap_or(0.0);
        let dir = out.parent().unwrap_or(Path::new("/"));
        if free(dir).is_some_and(|f| f < est * 1.15) {
            return Err(format!("Not enough free space in that folder. The export needs about {:.1} GB", est * 1.15 / 1e9));
        }
        p["path"] = json!(master);
        p["wait"] = json!(false);
        p["start"] = json!(a.get("start").and_then(Value::as_bool).unwrap_or(true));
        let n = s.execute("export.queue.add", p).map_err(|e| e.to_string())?["added"][0].as_u64().ok_or("The export couldn't start")?;
        self.work.push(Work { id, what: For::Film(a.clone()), to, quality: text(a, "quality").unwrap_or("middle").into(), source: master, out, at: At::Master(n), master: 0.0 });
        Ok(json!({ "id": id }))
    }

    /// Turns an old file into one FilmCraft reads, and brings that in: `{ path, bin }`.
    pub fn bring(&mut self, s: &mut Session, a: &Value, elsewhere: &Path) -> Result<Value, String> {
        let from = PathBuf::from(text(a, "path").ok_or("no file")?);
        let name = format!("{} (converted)", from.file_stem().unwrap_or_default().to_string_lossy());
        let time = |p: &Path| p.metadata().and_then(|m| m.modified()).ok();
        self.last += 1;
        let id = FIRST + self.last;
        // beside the old one, or among our own files where that can't be written
        let mut dir = from.parent().unwrap_or(Path::new("/")).to_path_buf();
        let trial = beside(&dir.join("x"), id, "trial");
        if std::fs::write(&trial, "").is_err() {
            dir = elsewhere.join("Converted");
            std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
        }
        let _ = std::fs::remove_file(&trial);
        let mut out = dir.join(format!("{name}.mov"));
        let mut n = 1;
        let what = For::Media { bin: a.get("bin").and_then(Value::as_u64), epoch: s.document_epoch, from: from.to_string_lossy().into() };
        let busy = |w: &Work, o: &Path| w.out == o && matches!(w.at, At::Turning(..));
        while out.exists() || self.work.iter().any(|w| busy(w, &out)) {
            if out.exists() && time(&out) >= time(&from) {
                // it was converted before
                self.work.push(Work { id, what, to: "old", quality: String::new(), source: from, out, at: At::Turning(Arc::new(Step { end: Mutex::new(Some(Ok(()))), ..Step::default() }), None), master: 0.0 });
                return Ok(json!({ "id": id, "again": true }));
            }
            n += 1;
            out = dir.join(format!("{name} {n}.mov"));
        }
        let at = start(id, "old", "", &from, &out);
        self.work.push(Work { id, what, to: "old", quality: String::new(), source: from, out, at, master: 0.0 });
        Ok(json!({ "id": id }))
    }

    /// Goes on with what is finished; what came into the project, and what is to be said.
    pub fn poll(&mut self, s: &mut Session) -> (Vec<Came>, Vec<String>) {
        let (mut came, mut ready) = (vec![], vec![]);
        if self.work.iter().any(|w| matches!(w.at, At::Master(_))) {
            let q = queue(s);
            for w in &mut self.work {
                let At::Master(n) = w.at else { continue };
                let it = q.iter().find(|i| i["id"].as_u64() == Some(n));
                w.master = it.and_then(|i| i["progress"].as_f64()).unwrap_or(w.master);
                match it.and_then(|i| i["status"].as_str()) {
                    Some("done") => {
                        // captions written beside the master belong beside the film
                        for e in ["srt", "vtt", "scc", "mcc", "stl", "ttml", "dfxp"] {
                            let c = w.source.with_extension(e);
                            if c.exists() {
                                let _ = std::fs::rename(c, w.out.with_extension(e));
                            }
                        }
                        w.at = if w.to == "encode" {
                            match std::fs::rename(&w.source, &w.out).and_then(|()| hand_over(&w.out, if let For::Film(a) = &w.what { a } else { &Value::Null })) {
                                Ok(()) => {
                                    ready.push(format!("{} was sent to Encoder", w.out.file_stem().unwrap_or_default().to_string_lossy()));
                                    At::Done
                                }
                                Err(e) => {
                                    let _ = std::fs::remove_file(&w.out);
                                    let _ = std::fs::remove_file(w.out.with_extension("srt"));
                                    At::Failed(format!("Encoder couldn't be opened: {e}"))
                                }
                            }
                        } else {
                            start(w.id, w.to, &w.quality, &w.source, &w.out)
                        };
                    }
                    Some("failed") => w.at = At::Failed(it.and_then(|i| i["error"].as_str()).unwrap_or("The sequence couldn't be rendered").into()),
                    None | Some("cancelled") => w.at = At::Stopped,
                    _ => continue,
                }
                let _ = s.execute("export.queue.remove", json!({ "id": n }));
                if !matches!(w.at, At::Turning(..)) {
                    let _ = std::fs::remove_file(&w.source);
                }
            }
        }
        for w in &mut self.work {
            let At::Turning(step, _) = &w.at else { continue };
            let Some(end) = step.end.lock().unwrap_or_else(|e| e.into_inner()).take() else { continue };
            w.at = match end {
                Ok(()) => At::Done,
                Err(e) if e.is_empty() => At::Stopped,
                Err(e) => At::Failed(e),
            };
            match &w.what {
                For::Film(_) => {
                    let _ = std::fs::remove_file(&w.source);
                    let name = w.out.file_name().unwrap_or_default().to_string_lossy();
                    match &w.at {
                        At::Done => ready.push(format!("{name} is ready")),
                        At::Failed(e) => s.error_toast("export", format!("{name}: {e}")),
                        _ => {}
                    }
                }
                For::Media { bin, epoch, from } => match &w.at {
                    At::Done if *epoch == s.document_epoch => {
                        let mut p = json!({ "paths": [w.out] });
                        if let Some(b) = bin {
                            p["bin"] = json!(b);
                        }
                        match s.execute("file.import", p) {
                            Ok(v) if v["items"][0].is_u64() => came.push(Came { item: v["items"][0].as_u64().unwrap_or(0), from: from.clone() }),
                            Ok(v) => s.error_toast("import", format!("Couldn't import the converted file: {}", v["errors"])),
                            Err(e) => s.error_toast("import", e.to_string()),
                        }
                    }
                    At::Failed(e) => s.error_toast("import", format!("{}: {e}", Path::new(from).file_name().unwrap_or_default().to_string_lossy())),
                    _ => {}
                },
            }
        }
        // media that came in, or didn't, needs no list
        self.work.retain(|w| matches!(w.what, For::Film(_)) || matches!(w.at, At::Turning(..)));
        (came, ready)
    }

    /// FilmCraft's queue and ours as one list.
    pub fn list(&self, s: &mut Session) -> Value {
        let q = queue(s);
        let mine = |i: &Value| self.work.iter().any(|w| matches!(w.at, At::Master(n) if i["id"].as_u64() == Some(n)));
        let ours = self.work.iter().filter(|w| matches!(w.what, For::Film(_))).map(|w| {
            let (status, progress, error, eta) = match &w.at {
                At::Master(n) => {
                    let st = q.iter().find(|i| i["id"].as_u64() == Some(*n)).and_then(|i| i["status"].as_str()).unwrap_or("queued").to_string();
                    (if st == "done" { "encoding".into() } else { st }, w.master * if w.to == "encode" { 1.0 } else { 0.5 }, None, Value::Null)
                }
                At::Turning(st, _) => ("encoding".into(), 0.5 + 0.5 * *st.progress.lock().unwrap_or_else(|e| e.into_inner()), None, Value::Null),
                At::Done => ("done".to_string(), 1.0, None, Value::Null),
                At::Stopped => ("cancelled".into(), 0.0, None, Value::Null),
                At::Failed(e) => ("failed".into(), 0.0, Some(e.clone()), Value::Null),
            };
            json!({ "id": w.id, "outside": true, "to": w.to, "name": if let For::Film(a) = &w.what { text(a, "name") } else { None }, "path": w.out, "status": status, "progress": progress, "error": error, "etaSeconds": eta })
        });
        Value::Array(q.iter().filter(|i| !mine(i)).cloned().chain(ours).collect())
    }

    /// `stop`, `again` or `forget` one of ours; `clear` those that ended.
    pub fn act(&mut self, s: &mut Session, a: &Value) -> Result<Value, String> {
        let id = a.get("id").and_then(Value::as_u64).unwrap_or(0);
        let on = |w: &Work| matches!(w.at, At::Master(_) | At::Turning(..));
        match text(a, "do") {
            Some("clear") => self.work.retain(on),
            Some("stop") => {
                if let Some(w) = self.work.iter().find(|w| w.id == id) {
                    match &w.at {
                        At::Master(n) => {
                            s.execute("export.queue.cancel", json!({ "id": n })).map_err(|e| e.to_string())?;
                        }
                        At::Turning(st, _) => st.stop.store(true, Ordering::Relaxed),
                        _ => {}
                    }
                }
            }
            Some("again") => {
                let i = self.work.iter().position(|w| w.id == id && !on(w)).ok_or("That export is no longer in the queue")?;
                if let For::Film(mut p) = self.work.remove(i).what {
                    p["start"] = json!(true);
                    return self.export(s, &p);
                }
            }
            Some("forget") => self.work.retain(|w| w.id != id || on(w)),
            _ => return Err("Do what?".into()),
        }
        Ok(Value::Null)
    }

    pub fn busy(&self) -> bool {
        self.work.iter().any(|w| matches!(w.what, For::Film(_)) && matches!(w.at, At::Master(_) | At::Turning(..)))
    }

    /// FilmCraft's job for a master, under the name of the film.
    pub fn named(&self, mut job: Value) -> Value {
        let file = |p: &Path| p.file_name().unwrap_or_default().to_string_lossy().into_owned();
        if let Some(l) = job["label"].as_str()
            && let Some(w) = self.work.iter().find(|w| matches!(w.what, For::Film(_)) && l.contains(&file(&w.source)))
        {
            job["label"] = json!(l.replace(&file(&w.source), &file(&w.out)));
        }
        job
    }

    /// What ffmpeg is at, as FilmCraft's jobs are told.
    pub fn jobs(&self) -> impl Iterator<Item = Value> + '_ {
        self.work.iter().filter_map(|w| match &w.at {
            At::Turning(st, _) => {
                let name = match &w.what {
                    For::Film(_) => &w.out,
                    For::Media { .. } => &w.source,
                };
                Some(json!({ "id": w.id, "outside": true, "kind": "outside", "label": format!("Converting {}", name.file_name().unwrap_or_default().to_string_lossy()), "progress": *st.progress.lock().unwrap_or_else(|e| e.into_inner()), "finished": false }))
            }
            _ => None,
        })
    }
}

/// Nothing half made stays behind.
impl Drop for Outside {
    fn drop(&mut self) {
        for w in &mut self.work {
            if let At::Turning(st, t) = &mut w.at {
                st.stop.store(true, Ordering::Relaxed);
                if let Some(t) = t.take() {
                    let _ = t.join();
                }
            }
            if matches!(w.what, For::Film(_)) {
                let _ = std::fs::remove_file(&w.source);
            }
        }
    }
}
