//! Playing and recording: the sound card on SoundCraft's player, and a thread that tells the window
//! where it is and how loud.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::JoinHandle;
use std::time::Duration;

use serde_json::{Map, Value, json};
use soundcraft_engine::Engine;
use soundcraft_engine::io::{self, Recording, Take};
use soundcraft_model::{TrackId, TrackKind};
use soundcraft_playback::record::{Recorder, TakeFiles, Trouble};
use soundcraft_playback::{AudioConfig, MeterSnapshot, OutputTrouble, Player};
use soundcraft_time::{Range, Samples};

use crate::{voice, waves};

type Shared = Arc<Mutex<Option<Player>>>;

fn lock(p: &Shared) -> MutexGuard<'_, Option<Player>> {
    p.lock().unwrap_or_else(|e| e.into_inner())
}

pub struct Deck {
    player: Shared,
    pub config: AudioConfig,
    recorder: Option<Recorder>,
    /// Why there is no input, so that it isn't tried again and again.
    no_input: Option<String>,
    pub recording: Option<Recording>,
    playing: bool,
    /// Where playing began, to go back to.
    from: Samples,
    /// Counts what moves the clock, so that the window knows an old time from a new one.
    run: Arc<AtomicU64>,
    /// The session the player has.
    seen: u64,
    quit: Arc<AtomicBool>,
    clock: Option<JoinHandle<()>>,
}

impl Deck {
    pub fn new() -> Deck {
        let (player, run, quit): (Shared, Arc<AtomicU64>, Arc<AtomicBool>) = Default::default();
        let (p, r, q) = (player.clone(), run.clone(), quit.clone());
        let clock = std::thread::Builder::new().name("clock".into()).spawn(move || clock(&p, &r, &q)).ok();
        Deck { player, config: AudioConfig::default(), recorder: None, no_input: None, recording: None, playing: false, from: 0, run, seen: 0, quit, clock }
    }

    fn wake(&self) {
        if let Some(c) = &self.clock {
            c.thread().unpark();
        }
    }

    pub fn is_playing(&self) -> bool {
        self.playing
    }

    fn open(&self, e: &mut Engine) {
        let mut p = lock(&self.player);
        if p.is_none() {
            *p = Some(Player::with_generations(e.session_arc(), e.state_generations(), &self.config));
        }
        e.live_audio = p.as_ref().is_some_and(|p| !p.silent);
    }

    /// Another card, rate or buffer: opened anew the next time it is needed.
    pub fn reopen(&mut self, e: &mut Engine, c: AudioConfig) {
        self.stop(e, true);
        self.config = c;
        *lock(&self.player) = None;
        self.recorder = None;
        self.no_input = None;
    }

    /// Another document.
    pub fn reset(&mut self) {
        let _ = self.recorder.take();
        self.recording = None;
        self.playing = false;
        *lock(&self.player) = None;
        self.run.fetch_add(1, Ordering::Relaxed);
    }

    pub fn play(&mut self, e: &mut Engine, from: Samples, end: Option<Samples>, looped: Option<Range>) {
        self.open(e);
        if let Some(p) = lock(&self.player).as_ref() {
            p.update_session(e.session_arc(), e.state_generations());
            self.seen = e.revision;
            match looped {
                Some(l) => soundcraft_mix::cue_streams(e.session(), &[from, l.start]),
                None => soundcraft_mix::cue_streams(e.session(), &[from]),
            }
            p.play(from, end, looped);
        }
        self.from = from;
        self.playing = true;
        self.run.fetch_add(1, Ordering::Relaxed);
        e.transport.playing = true;
        e.transport.position = from;
        self.wake();
    }

    pub fn speed(&self, s: f32) {
        if let Some(p) = lock(&self.player).as_ref() {
            p.set_speed(s);
        }
    }

    pub fn position(&self, e: &Engine) -> Samples {
        if !self.playing {
            return e.transport.position;
        }
        lock(&self.player).as_ref().map_or(e.transport.position, Player::position)
    }

    pub fn locate(&mut self, e: &mut Engine, at: Samples) {
        if self.recording.is_some() {
            return;
        }
        let at = at.max(0);
        if self.playing && let Some(p) = lock(&self.player).as_ref() {
            soundcraft_mix::cue_streams(e.session(), &[at]);
            p.locate(at);
            self.from = at;
        }
        self.run.fetch_add(1, Ordering::Relaxed);
        e.transport.position = at;
    }

    /// Stops, there or where playing began; places what was recorded. Returns what is to be said about that.
    pub fn stop(&mut self, e: &mut Engine, stay: bool) -> Option<Result<String, String>> {
        if !self.playing {
            return None;
        }
        let at = {
            let p = lock(&self.player);
            p.as_ref().map(|p| {
                if self.recording.is_some() {
                    p.set_recording(false);
                }
                p.set_speed(1.0);
                let at = p.position();
                p.stop();
                at
            })
        };
        if let Some(r) = &self.recorder {
            r.stop_capture();
        }
        self.playing = false;
        e.transport.playing = false;
        e.transport.position = if stay || self.recording.is_some() { at.unwrap_or(e.transport.position) } else { self.from };
        let said = self.recording.take().map(|plan| self.place(e, plan));
        self.run.fetch_add(1, Ordering::Relaxed);
        said
    }

    fn place(&mut self, e: &mut Engine, plan: Recording) -> Result<String, String> {
        e.transport.recording = false;
        if let Some(p) = lock(&self.player).as_ref() {
            p.set_punch(None);
        }
        let (takes, problem) = self.recorder.as_mut().map_or_else(Default::default, Recorder::finish);
        let (placed, _) = io::finish_recording_keeping(e, &plan, takes);
        match (placed.clips.len(), placed.load_errors.first().cloned().or(problem)) {
            (0, Some(why)) => Err(format!("The recording couldn't be placed: {why}")),
            (0, None) => Err("Nothing was recorded".into()),
            (_, Some(why)) => Err(format!("The recording has a gap or is incomplete: {why}")),
            (n, None) => Ok(if n == 1 { "Recorded 1 clip".into() } else { format!("Recorded {n} clips") }),
        }
    }

    fn input(&mut self, e: &mut Engine) -> Result<(), String> {
        if self.recorder.is_none() {
            if let Some(why) = &self.no_input {
                return Err(why.clone());
            }
            match Recorder::open_with(&self.config) {
                Ok(r) => {
                    self.open(e);
                    if let Some(p) = lock(&self.player).as_ref() {
                        p.set_input(r.monitor.clone());
                    }
                    self.recorder = Some(r);
                }
                Err(why) => {
                    self.no_input = Some(why.clone());
                    return Err(why);
                }
            }
        }
        Ok(())
    }

    /// Records onto the armed tracks: over the selection when there is one, else from the playhead on.
    /// `unsaved`: the folder for a document without one.
    pub fn record(&mut self, e: &mut Engine, unsaved: &Path) -> Result<(), String> {
        if self.recording.is_some() {
            return Ok(());
        }
        self.stop(e, true);
        self.no_input = None;
        self.input(e).map_err(|w| format!("No audio input: {w}"))?;
        let Some(r) = self.recorder.as_mut() else { return Err("No audio input".into()) };
        let plan = io::plan_takes(e, unsaved, r.channels).map_err(|e| e.to_string())?;
        if plan.is_empty() {
            return Err("Arm a track for recording first".into());
        }
        if e.path.is_none() {
            for dir in plan.iter().filter_map(|(_, _, p)| p.parent()) {
                soundcraft_engine::autosave::create_folder(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
            }
        }
        let takes: Vec<Take> = plan.iter().map(|(t, inputs, path)| Take { track: *t, path: path.clone(), channels: inputs.len() }).collect();
        let files = TakeFiles { create_parent: true, samples: io::take_file_samples(r.sample_rate, e.session().sample_rate.hz()), part: io::take_part, header: io::take_header };
        r.arm(plan, files)?;
        let rate = r.sample_rate;
        let edit = &e.session().edit;
        let (sel, at) = (edit.selection, e.transport.position);
        let (pre, post) = if edit.pre_post_roll { (edit.pre_roll, edit.post_roll) } else { (0, 0) };
        let punch = (!sel.is_empty()).then_some(sel);
        let looped = punch.filter(|s| edit.loop_record && soundcraft_playback::loops(*s));
        let start = (punch.map_or(at, |s| s.start) - pre).max(0);
        self.open(e);
        if let Some(p) = lock(&self.player).as_ref() {
            p.set_recording(true);
            p.set_punch(punch);
        }
        e.transport.recording = true;
        self.play(e, start, punch.filter(|_| looped.is_none()).map(|s| s.end + post), looped);
        // without a selection the new clip begins at the playhead, whatever ran before it
        let keep = punch.or_else(|| (pre > 0).then(|| Range::new(at, soundcraft_time::MAX_POSITION)));
        self.recording = Some(Recording { start, pass: looped.map(|l| l.len()), punch: keep, rate, takes });
        Ok(())
    }

    /// Hands the player what was changed, and opens or closes the input as tracks need it.
    pub fn sync(&mut self, e: &mut Engine) {
        if e.revision == self.seen {
            return;
        }
        self.seen = e.revision;
        let wanted = e.session().tracks.iter().any(|t| t.kind == TrackKind::Audio && (t.mixer.record_arm || t.mixer.input_monitor));
        if wanted {
            let _ = self.input(e);
        } else if self.recording.is_none() {
            self.recorder = None;
            self.no_input = None;
        }
        if let Some(p) = lock(&self.player).as_ref() {
            p.update_session(e.session_arc(), e.state_generations());
        }
        self.wake();
    }

    /// What went on by itself: the end was reached, a device went away.
    pub fn tick(&mut self, e: &mut Engine, stay: bool) -> Option<Result<String, String>> {
        let (mut ended, mut wrong) = (false, None);
        {
            let mut p = lock(&self.player);
            if let Some(q) = p.as_ref() {
                if q.output_pending() && let Some(new) = q.late_output(e.session_arc(), e.state_generations()) {
                    *p = Some(new);
                }
            }
            if let Some(q) = p.as_ref() {
                ended = self.playing && !q.is_playing();
                if self.playing {
                    e.transport.position = q.position();
                }
                wrong = q.trouble().map(|t| match t {
                    OutputTrouble::Bug => "Playback stopped because of an internal error",
                    OutputTrouble::Gone => "The audio output was disconnected",
                    OutputTrouble::Stalled => "The audio output stopped responding",
                });
            }
        }
        let lost = self.recorder.as_mut().and_then(Recorder::trouble).map(|t| match t {
            Trouble::Device(w) | Trouble::Disk(w) | Trouble::Bug(w) => w,
        });
        if let Some(why) = wrong {
            let said = self.stop(e, true);
            *lock(&self.player) = None;
            return Some(match said {
                Some(Err(s)) => Err(format!("{why}. {s}")),
                _ => Err(why.into()),
            });
        }
        if let Some(why) = lost {
            let said = if self.recording.is_some() { self.stop(e, true) } else { None };
            self.recorder = None;
            self.no_input = Some(why.clone());
            return Some(match said {
                Some(Err(s)) => Err(format!("{why}. {s}")),
                _ => Err(format!("Recording stopped: {why}")),
            });
        }
        self.live();
        if ended { self.stop(e, stay) } else { None }
    }

    /// The wave of what is being recorded, so far.
    fn live(&self) {
        let (Some(plan), Some(r)) = (&self.recording, &self.recorder) else { return };
        for t in &plan.takes {
            let Some(take) = r.live_take(t.track) else { continue };
            for (ch, blocks) in take.iter().enumerate() {
                let pairs: Vec<(f32, f32)> = blocks.chunks(2).map(|c| c.iter().fold((0.0f32, 0.0f32), |(l, h), b| (l.min(b.0), h.max(b.1)))).collect();
                voice::picture(&format!("take/{}/{ch}", t.track.0), &waves::picture(&pairs));
            }
        }
    }

    pub fn state(&self) -> Value {
        let p = lock(&self.player);
        json!({
            "recording": self.recording.as_ref().map(|r| json!({
                "start": r.start, "rate": r.rate, "from": r.punch.map_or(r.start, |p| p.start), "to": r.punch.map(|p| p.end).filter(|e| *e < soundcraft_time::MAX_POSITION), "loops": r.pass.is_some(),
                "tracks": r.takes.iter().map(|t| t.track.0).collect::<Vec<_>>() })),
            "output": p.as_ref().map(|p| p.device_name.clone()), "silent": p.as_ref().is_some_and(|p| p.silent),
            "input": self.recorder.as_ref().map(|r| r.device_name.clone()), "noInput": self.no_input,
            "rate": p.as_ref().map(|p| p.device_rate), "buffer": p.as_ref().and_then(|p| p.device_buffer_running.or(p.device_buffer)),
        })
    }

    pub fn clock(&self, e: &Engine) -> Value {
        json!({ "t": e.transport.position, "playing": false, "run": self.run.load(Ordering::Relaxed) })
    }

    pub fn reset_loudness(&self) {
        if let Some(p) = lock(&self.player).as_ref() {
            p.reset_loudness();
        }
        self.wake();
    }

    pub fn devices(&self) -> Value {
        json!({
            "systems": soundcraft_playback::devices::audio_systems(),
            "config": { "system": self.config.system, "output": self.config.output, "input": self.config.input, "rate": self.config.sample_rate, "buffer": self.config.buffer_size },
        })
    }
}

impl Drop for Deck {
    fn drop(&mut self) {
        self.quit.store(true, Ordering::Relaxed);
        self.wake();
        if let Some(c) = self.clock.take() {
            let _ = c.join();
        }
    }
}

/// Sixty times a second while there is something to tell, else ten times to see whether there is.
fn clock(player: &Shared, run: &AtomicU64, quit: &AtomicBool) {
    let mut snap = MeterSnapshot::default();
    let (mut was, mut quiet) = (false, 0);
    while !quit.load(Ordering::Relaxed) {
        let mut patch = Map::new();
        let mut live = false;
        {
            let p = lock(player);
            if let Some(p) = p.as_ref() {
                live = p.is_playing();
                let fresh = p.take_meters(&mut snap);
                if live {
                    patch.insert("clock".into(), json!({ "t": p.position(), "playing": true, "run": run.load(Ordering::Relaxed) }));
                }
                let loud = snap.main.peak[0] > 0.0 || snap.tracks.values().any(|m| m.peak[0] > 1e-5 || m.peak[1] > 1e-5);
                quiet = if fresh && (live || loud) { 0 } else { quiet + 1 };
                if quiet == 0 {
                    patch.insert("meters".into(), meters(&snap));
                }
            }
        }
        // silence once, and then nothing
        if quiet == 6 || was && !live {
            snap.clear_levels();
            patch.insert("meters".into(), meters(&snap));
        }
        if !patch.is_empty() {
            voice::state(&Value::Object(patch));
        }
        was = live;
        std::thread::park_timeout(Duration::from_millis(if live || quiet < 6 { 16 } else { 100 }));
    }
}

fn meters(m: &MeterSnapshot) -> Value {
    let two = |v: [f32; 2]| json!([(v[0] * 1e4).round() / 1e4, (v[1] * 1e4).round() / 1e4]);
    let l = &m.loudness;
    let lu = |v: f32| if v.is_finite() && v > -70.0 { json!((v * 10.0).round() / 10.0) } else { Value::Null };
    json!({
        "tracks": m.tracks.iter().map(|(t, s)| (t.0.to_string(), two(s.peak))).collect::<Map<_, _>>(),
        "reduction": m.tracks.iter().filter(|(_, s)| s.gain_reduction_db.abs() > 0.05).map(|(t, s)| (t.0.to_string(), json!((s.gain_reduction_db * 10.0).round() / 10.0))).collect::<Map<_, _>>(),
        "main": two(m.main.peak),
        "loudness": { "momentary": lu(l.momentary_lufs), "short": lu(l.short_term_lufs), "integrated": lu(l.integrated_lufs), "peak": lu(l.true_peak_db) },
    })
}

/// Makes sure there is a track to record on: the armed ones, else `named`, the chosen, the first or a new one.
pub fn arm(e: &mut Engine, named: Option<u64>) -> Result<(), String> {
    if e.session().tracks.iter().any(|t| t.mixer.record_arm && t.kind == TrackKind::Audio && !t.inactive) {
        return Ok(());
    }
    let audio = |id: TrackId| e.session().track(id).is_some_and(|t| t.kind == TrackKind::Audio && !t.inactive);
    let id = named.map(TrackId).filter(|t| audio(*t)).or_else(|| e.session().edit.selected_tracks.iter().copied().find(|t| audio(*t))).or_else(|| e.session().tracks.iter().map(|t| t.id).find(|t| audio(*t)));
    let id = match id {
        Some(id) => id,
        None => {
            e.execute("track.new", &json!({ "name": "Recording", "format": "mono" })).map_err(|e| e.to_string())?;
            e.session().tracks.last().map(|t| t.id).ok_or("No track to record on")?
        }
    };
    e.execute("mix.record_arm", &json!({ "tracks": [id.0], "value": true })).map(|_| ()).map_err(|e| e.to_string())
}

pub fn unsaved_folder(root: &Path, e: &Engine) -> PathBuf {
    root.join(io::sanitize_name(&e.session().name))
}
