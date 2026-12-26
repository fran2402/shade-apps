//! Finished files: the mix, or a file per track, written on a thread of their own.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;

use craft_audio::{BitDepth, EncodeFormat, EncodeOptions, RateControl};
use serde_json::{Value, json};
use shade_office_bridge::{num, text, yes};
use soundcraft_engine::io::{Bounce, BounceDelivery, LoudnessOutcome, LoudnessTarget};
use soundcraft_model::{Session, TrackId, TrackKind};
use soundcraft_time::{Range, SampleRate};

struct Job {
    id: u64,
    path: PathBuf,
    progress: Arc<AtomicU32>,
    stop: Arc<AtomicBool>,
    done: Arc<Mutex<Option<Result<String, String>>>>,
    told: bool,
    thread: Option<JoinHandle<()>>,
}

#[derive(Default)]
pub struct Export {
    jobs: Vec<Job>,
    last: u64,
}

fn options(a: &Value, rate: u32) -> Result<(EncodeOptions, &'static str), String> {
    let (format, ext) = match text(a, "format").unwrap_or("wav") {
        "wav" => (EncodeFormat::Wav, "wav"),
        "aiff" => (EncodeFormat::Aiff, "aiff"),
        "flac" => (EncodeFormat::Flac, "flac"),
        "alac" => (EncodeFormat::Alac, "m4a"),
        "aac" => (EncodeFormat::Aac, "m4a"),
        "mp3" => (EncodeFormat::Mp3, "mp3"),
        f => return Err(format!("There is no format “{f}”")),
    };
    if format == EncodeFormat::Mp3 && rate > 48_000 {
        return Err("MP3 supports sample rates up to 48 kHz".into());
    }
    let depth = match (text(a, "depth").unwrap_or("24"), format) {
        ("16", _) => BitDepth::Int16,
        ("32f", EncodeFormat::Wav | EncodeFormat::Aiff) => BitDepth::Float32,
        _ => BitDepth::Int24,
    };
    let mut o = EncodeOptions::new(format).with_bit_depth(depth).with_dither(yes(a, "dither") && depth != BitDepth::Float32);
    if matches!(format, EncodeFormat::Aac | EncodeFormat::Mp3) {
        o.rate_control = Some(RateControl::Bitrate((num(a, "kbps").clamp(32.0, 512.0) * 1000.0) as u32));
    }
    Ok((o, ext))
}

impl Export {
    /// { path, format, depth, dither, kbps, rate, mono, normalize: ""|peak|loudness, lufs, ceiling, start, end, stems }
    pub fn start(&mut self, s: &Arc<Session>, a: &Value) -> Result<Value, String> {
        let path = PathBuf::from(text(a, "path").ok_or("Choose where to save the file")?);
        let (from, to) = (num(a, "start") as i64, a.get("end").and_then(Value::as_i64).unwrap_or_else(|| s.content_end()));
        if to <= from {
            return Err("There is nothing to export".into());
        }
        let hz = match num(a, "rate") as u32 {
            0 => s.sample_rate.hz(),
            hz => hz,
        };
        let rate = SampleRate::new(hz).map_err(|_| "That sample rate isn’t supported")?;
        let (o, ext) = options(a, hz)?;
        let delivery = BounceDelivery { sample_rate: rate, normalize: text(a, "normalize") == Some("peak"), fold_stereo: yes(a, "stereo") };
        let target = (text(a, "normalize") == Some("loudness")).then(|| LoudnessTarget { lufs: num(a, "lufs").clamp(-60.0, 0.0) as f32, true_peak_ceiling_db: num(a, "ceiling").clamp(-20.0, 0.0) as f32 });
        let all: Vec<(PathBuf, Arc<Session>)> = if yes(a, "stems") {
            let stem = path.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
            let mut taken = std::collections::HashSet::new();
            s.tracks.iter().filter(|t| matches!(t.kind, TrackKind::Audio | TrackKind::Instrument) && !t.inactive && !t.clips().is_empty()).map(|t| {
                let name = soundcraft_engine::io::sanitize_name(&t.name);
                let mut file = format!("{stem} - {name}");
                let mut n = 2;
                while !taken.insert(file.to_lowercase()) {
                    file = format!("{stem} - {name} {n}");
                    n += 1;
                }
                (path.with_file_name(format!("{file}.{ext}")), alone(s, t.id))
            }).collect()
        } else {
            vec![(path.clone(), s.clone())]
        };
        if all.is_empty() {
            return Err("There are no tracks to export".into());
        }
        // the save dialog asked about one name only
        if yes(a, "stems") && !yes(a, "force") && all.iter().any(|(p, _)| p.exists()) {
            return Err("exists".into());
        }
        self.last += 1;
        let (progress, stop, done): (Arc<AtomicU32>, Arc<AtomicBool>, Arc<Mutex<Option<Result<String, String>>>>) = Default::default();
        let (p, q, d) = (progress.clone(), stop.clone(), done.clone());
        let first = all[0].0.clone();
        let thread = std::thread::Builder::new()
            .name("export".into())
            .spawn(move || {
                let r = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| run(&all, Range::new(from, to), &o, delivery, target, &p, &q)));
                *d.lock().unwrap_or_else(|e| e.into_inner()) = Some(r.unwrap_or_else(|_| Err("The export stopped because of an internal error".into())));
            })
            .map_err(|e| e.to_string())?;
        self.jobs.push(Job { id: self.last, path: first, progress, stop, done, told: false, thread: Some(thread) });
        Ok(json!(self.last))
    }

    pub fn cancel(&mut self, id: u64) {
        if let Some(j) = self.jobs.iter().find(|j| j.id == id) {
            j.stop.store(true, Ordering::Relaxed);
        }
    }

    pub fn list(&self) -> Value {
        self.jobs
            .iter()
            .map(|j| {
                let d = j.done.lock().unwrap_or_else(|e| e.into_inner());
                json!({ "id": j.id, "name": j.path.file_name().map(|n| n.to_string_lossy().into_owned()), "path": j.path.to_string_lossy(), "progress": j.progress.load(Ordering::Relaxed) as f32 / 1000.0,
                    "finished": d.is_some(), "error": d.as_ref().and_then(|r| r.as_ref().err()) })
            })
            .collect()
    }

    /// What was finished since the last time.
    pub fn poll(&mut self) -> Vec<Result<String, String>> {
        let mut out = vec![];
        for j in &mut self.jobs {
            if j.told {
                continue;
            }
            let d = j.done.lock().unwrap_or_else(|e| e.into_inner()).clone();
            if let Some(r) = d {
                j.told = true;
                if let Some(t) = j.thread.take() {
                    let _ = t.join();
                }
                out.push(r);
            }
        }
        // only the newest few that are over stay in the list
        let over = self.jobs.iter().filter(|j| j.told).count().saturating_sub(5);
        let mut n = 0;
        self.jobs.retain(|j| !(j.told && { n += 1; n <= over }));
        out
    }
}

impl Drop for Export {
    fn drop(&mut self) {
        for j in &mut self.jobs {
            j.stop.store(true, Ordering::Relaxed);
            if let Some(t) = j.thread.take() {
                let _ = t.join();
            }
        }
    }
}

/// The session with one track to be heard.
fn alone(s: &Arc<Session>, id: TrackId) -> Arc<Session> {
    let mut s = Session::clone(s);
    for t in &mut s.tracks {
        t.mixer.solo = t.id == id;
        if t.id == id {
            t.mixer.mute = false;
        }
    }
    Arc::new(s)
}

fn run(all: &[(PathBuf, Arc<Session>)], r: Range, o: &EncodeOptions, d: BounceDelivery, target: Option<LoudnessTarget>, progress: &AtomicU32, stop: &AtomicBool) -> Result<String, String> {
    let name = |p: &Path| p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let mut notes = vec![];
    for (i, (path, s)) in all.iter().enumerate() {
        let mut b = Bounce::new_at_rate(s.clone(), path, r, o, None, d).map_err(|e| e.to_string())?;
        if let Some(t) = target {
            b = b.with_loudness(t);
        }
        let out = loop {
            if stop.load(Ordering::Relaxed) {
                return Err("Export canceled".into());
            }
            let mut left = 64;
            let step = b.step(|| {
                left -= 1;
                left > 0
            });
            match step.map_err(|e| e.to_string())? {
                Some(out) => break out,
                None => progress.store(((i as f32 + b.progress()) / all.len() as f32 * 1000.0) as u32, Ordering::Relaxed),
            }
        };
        if let Some(m) = out.missing_audio.first() {
            notes.push(format!("{} was exported without missing audio: {m:?}", name(path)));
        }
        match out.loudness {
            Some(LoudnessOutcome::CeilingHeld) => notes.push(format!("the true peak limit held the level at {:.1} LUFS", out.lufs)),
            Some(LoudnessOutcome::Unmeasured | LoudnessOutcome::TooQuiet) => notes.push("it is too short or quiet to measure its loudness".into()),
            _ => {}
        }
    }
    progress.store(1000, Ordering::Relaxed);
    let what = if all.len() == 1 { format!("Exported {}", name(&all[0].0)) } else { format!("Exported {} files", all.len()) };
    Ok(if notes.is_empty() { what } else { format!("{what}; {}", notes.join("; ")) })
}
