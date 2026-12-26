//! shade-audio's engine: SoundCraft's on a thread of its own behind the office bridge, with waves,
//! spectra, playback and exports on theirs, and restoration and analysis of our own.

mod deck;
mod edit;
mod export;
mod forms;
mod lane;
mod restore;
mod spectrum;
mod state;
mod voice;
mod waves;

use std::collections::HashMap;
use std::ffi::{CStr, c_char, c_void};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use serde_json::{Map, Value, json};
use shade_office_bridge::{App, Handle, Hear, Picture, Want, hash, num, text, yes};
use soundcraft_engine::autosave::{self, Autosaver, Leftover};
use soundcraft_engine::{Engine, TransportRequest, command_specs, find_command};
use soundcraft_model::{AutoParam, ClipContent, ClipId, Session, SourceId, TrackId, TrackKind};
use soundcraft_playback::AudioConfig;
use soundcraft_time::{Range, SampleRate};

use deck::Deck;
use edit::Hold;
use export::Export;
use lane::Lane;
use restore::{Denoise, Print, Spot};
use spectrum::Look;

pub struct Audio {
    e: Engine,
    deck: Deck,
    hold: Hold,
    export: Export,
    lane: Lane,
    /// Counts the documents: a source's number means another sound in the next one.
    epoch: u64,
    /// The stamp each watched picture was last asked for with.
    asked: HashMap<String, u64>,
    print: Option<Print>,
    analysis: Arc<AtomicU64>,
    saver: Autosaver,
    /// The revision that was last handed to it.
    kept: u64,
    dir: PathBuf,
    /// Stopping leaves the playhead where it is.
    stay: bool,
    says: Vec<Value>,
    said: u64,
    parts: HashMap<&'static str, (u64, Value)>,
    /// What an effect on the selection was called, by its place among the steps: the engine calls every one the same.
    named: HashMap<usize, String>,
}

const PROCESSED: &str = "AudioSuite Process";

fn data_dir() -> PathBuf {
    let data = std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).filter(|p| p.is_absolute());
    data.unwrap_or_else(|| PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".local/share")).join("shade-audio")
}

fn plain(e: soundcraft_engine::EngineError) -> String {
    use soundcraft_engine::EngineError as E;
    match e {
        E::Disabled(_, why) | E::BadParams(_, why) => why,
        e => e.to_string(),
    }
}

fn ids(a: &Value, k: &str) -> Vec<u64> {
    a.get(k).and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_u64).collect()
}

/// Not for this window: its views and tools, and what it does itself.
fn hidden(id: &str) -> bool {
    let (group, name) = id.split_once('.').unwrap_or((id, ""));
    matches!(group, "app" | "view" | "engine" | "setup" | "session" | "transport" | "midi" | "video" | "audiosuite")
        || matches!(id, "file.import_audio" | "file.bounce_mix" | "file.bounce_stems" | "edit.undo" | "edit.redo" | "edit.select" | "edit.tool" | "edit.mode" | "edit.move_clips" | "edit.trim_clip" | "edit.strip_silence_preview")
        || name.contains("midi") || name.contains("sibelius") || name.contains("score") || name.contains("_window") || name.contains("inspect") || name.contains("folder") || name.contains("vca") || name.contains("playlist") || name.contains("marker_lane") || name.contains("_members")
        || name.contains("clip_effects") || name.contains("aaf") || name.contains("video") || name.contains("trim_automation") || name.contains("coalesce") || name.ends_with("_ae") || name.ends_with("_fj")
        || matches!(id, "edit.selection_to_timeline" | "edit.timeline_to_selection" | "edit.tce_to_timeline" | "edit.snap_next" | "edit.snap_previous" | "track.scroll_to" | "track.clear_clip_indicators" | "clip.effects_bypass" | "clip.effects_render" | "file.import_session_data" | "file.get_info")
        || group == "options" && !matches!(name, "loop_playback" | "loop_record" | "click" | "countoff" | "pre_post_roll" | "automation_follows_edit" | "markers_follow_edit")
        || group == "event" && !matches!(name, "tempo" | "meter" | "insert_time" | "cut_time")
}

impl Audio {
    fn exec(&mut self, id: &str, p: &Value) -> Result<Value, String> {
        let total = self.e.messages_total();
        let r = self.e.execute(id, p).map_err(plain);
        self.after(total);
        r
    }

    /// What a command wants played or said.
    fn after(&mut self, total: u64) {
        for m in self.e.messages_since(total).to_vec() {
            self.say(&m, true);
        }
        for r in std::mem::take(&mut self.e.transport_requests) {
            use TransportRequest as T;
            match r {
                T::Play | T::TogglePlay => {
                    if self.deck.is_playing() { self.stop(None) } else { self.play(&Value::Null) }
                }
                T::PlaySelection => self.play(&json!({ "selection": true })),
                T::PlayRange(r) => self.play(&json!({ "from": r.start, "to": r.end })),
                T::PlayFrom(t) => self.play(&json!({ "from": t })),
                T::HalfSpeed => {
                    self.play(&Value::Null);
                    self.deck.speed(0.5);
                }
                T::Stop => self.stop(None),
                T::Pause => self.stop(Some(true)),
                T::Record | T::RecordInto(_) => {
                    if let Err(w) = self.record(None) {
                        self.say(&w, true);
                    }
                }
                T::ReturnToZero => self.deck.locate(&mut self.e, 0),
                T::Locate(t) | T::Step(t) | T::GoToEnd(t) | T::Cue(t) | T::Scrub(t) => self.deck.locate(&mut self.e, t),
                T::ResetSession | T::AllNotesOff | T::Audition { .. } => {}
            }
        }
    }

    fn say(&mut self, text: &str, error: bool) {
        self.said += 1;
        self.says.push(json!({ "n": self.said, "text": text, "error": error }));
        let n = self.says.len().saturating_sub(12);
        self.says.drain(..n);
    }

    fn tell(&mut self, r: Option<Result<String, String>>) {
        match r {
            Some(Ok(t)) => self.say(&t, false),
            Some(Err(t)) => self.say(&t, true),
            None => {}
        }
    }

    /// { from, to, loop, selection }: without a range, from the playhead on, or round the selection when looping.
    fn play(&mut self, a: &Value) {
        let edit = &self.e.session().edit;
        let (sel, looping) = (edit.selection, edit.loop_playback);
        let n = |k: &str| a.get(k).and_then(Value::as_f64).map(|v| v as i64);
        let here = self.deck.position(&self.e);
        let range = match (n("from"), n("to")) {
            (Some(f), Some(t)) if t > f => Some(Range::new(f, t)),
            _ if (yes(a, "selection") || looping) && !sel.is_empty() => Some(sel),
            // inside the selection: up to its end
            (None, _) if here >= sel.start && here < sel.end => Some(Range::new(here, sel.end)),
            _ => None,
        };
        let done = self.deck.stop(&mut self.e, true);
        self.tell(done);
        match range {
            Some(r) if looping && soundcraft_playback::loops(r) => {
                let from = if n("from").is_none() && !yes(a, "selection") && here >= r.start && here < r.end { here } else { r.start };
                self.deck.play(&mut self.e, from, None, Some(r));
            }
            Some(r) => self.deck.play(&mut self.e, r.start, Some(r.end), None),
            None => {
                let end = self.e.session().content_end();
                let from = n("from").unwrap_or(here);
                // at the end of everything it begins anew
                let from = if from >= end && end > 0 { 0 } else { from };
                let whole = Range::new(0, end);
                if looping && soundcraft_playback::loops(whole) {
                    self.deck.play(&mut self.e, from, None, Some(whole));
                } else {
                    self.deck.play(&mut self.e, from, None, None);
                }
            }
        }
        if let Some(s) = a.get("speed").and_then(Value::as_f64) {
            self.deck.speed(s.clamp(0.25, 4.0) as f32);
        }
    }

    fn stop(&mut self, stay: Option<bool>) {
        let r = self.deck.stop(&mut self.e, stay.unwrap_or(self.stay));
        self.tell(r);
    }

    fn record(&mut self, track: Option<u64>) -> Result<(), String> {
        deck::arm(&mut self.e, track)?;
        self.e.transport_requests.clear();
        let dir = deck::unsaved_folder(&self.dir.join("recordings"), &self.e);
        self.deck.record(&mut self.e, &dir)?;
        self.keep(true);
        Ok(())
    }

    /// A copy of unsaved work, written by a thread of its own.
    fn keep(&mut self, now: bool) {
        if !now && self.kept == self.e.revision {
            return;
        }
        self.kept = self.e.revision;
        if self.e.is_dirty() || self.deck.recording.is_some() {
            self.saver.write(self.e.session_arc(), self.e.path.clone(), self.deck.recording.clone());
        }
    }

    /// Another document is open.
    fn came(&mut self) {
        self.saver.close(false);
        self.deck.reset();
        self.e.transport_requests.clear();
        self.e.transport = Default::default();
        self.hold = Hold::default();
        self.epoch += 1;
        self.named.clear();
        self.asked.clear();
        self.kept = self.e.revision;
        voice::state(&json!({ "analysis": null }));
    }

    /// What is open counts as saved, with nothing to undo.
    fn fresh(&mut self) {
        let s = self.e.session().clone();
        self.e.replace_session(s);
        self.e.transport_requests.clear();
    }

    fn range(&self, a: &Value) -> Range {
        let sel = self.e.session().edit.selection;
        match (a.get("start").and_then(Value::as_i64), a.get("end").and_then(Value::as_i64)) {
            (Some(f), Some(t)) => Range::new(f, t.max(f)),
            _ if !sel.is_empty() => sel,
            _ => Range::new(0, self.e.session().content_end()),
        }
    }

    // ── effects and restoration on what is selected

    /// An offline process on the selected range (the clips are cut at its ends), or on whole clips: { process, params }.
    fn process(&mut self, a: &Value) -> Result<Value, String> {
        let process = text(a, "process").ok_or("no process")?.to_string();
        let s = self.e.session();
        let sel = s.edit.selection;
        let tracks = edit::tracks(s, &ids(a, "tracks"));
        let mut p = json!({ "process": process, "params": a.get("params").cloned().unwrap_or(json!({})) });
        let key = format!("process{}", self.said + self.e.revision);
        let total = self.e.messages_total();
        let inside = |s: &Session| -> Vec<u64> {
            let all = tracks.iter().filter_map(|t| s.track(*t)).flat_map(|t| t.clips());
            if sel.is_empty() { all.filter(|c| c.is_audio()).map(|c| c.id.0).collect() } else { all.filter(|c| c.is_audio() && c.start >= sel.start && c.end() <= sel.end).map(|c| c.id.0).collect() }
        };
        let picked: Vec<u64> = s.edit.selected_clips.iter().map(|c| c.0).collect();
        // clips picked as such are done whole
        let whole = !picked.is_empty() && s.edit.selected_clips.iter().filter_map(|c| s.find_clip(*c)).all(|(_, c)| sel.is_empty() || c.start >= sel.start && c.end() <= sel.end);
        let depth = self.e.undo_history().len();
        let r = (|| {
            if soundcraft_dsp::is_generator(&process) {
                if sel.is_empty() || tracks.is_empty() {
                    return Err("Select a time range on a track first".to_string());
                }
                p["tracks"] = json!(tracks.iter().map(|t| t.0).collect::<Vec<_>>());
                p["start"] = json!(sel.start);
                p["end"] = json!(sel.end);
            } else if whole {
                p["clips"] = json!(picked);
            } else {
                if tracks.is_empty() {
                    return Err("Select the audio to process first".into());
                }
                if !sel.is_empty() {
                    let names: Vec<u64> = tracks.iter().map(|t| t.0).collect();
                    // (nothing to cut is no reason to stop)
                    let _ = self.e.execute_merged("edit.separate", &json!({ "tracks": names, "start": sel.start, "end": sel.end }), &key);
                }
                let clips = inside(self.e.session());
                if clips.is_empty() {
                    return Err("There is no audio in the selection".into());
                }
                p["clips"] = json!(clips);
            }
            self.e.execute_merged("audiosuite.process", &p, &key).map_err(plain)
        })();
        self.e.end_merge();
        self.e.transport_requests.clear();
        self.after(total);
        if r.is_ok() {
            let now = self.e.undo_history().len();
            if now <= depth {
                // the oldest steps were let go: the places no longer hold
                self.named.clear();
            }
            self.named.insert(now, text(a, "name").unwrap_or("Effect").to_string());
        }
        r
    }

    /// What the step at a place is called.
    fn step_name(&self, at: usize, label: &str) -> String {
        if label == PROCESSED { self.named.get(&at).cloned().unwrap_or_else(|| "Effect".into()) } else { label.to_string() }
    }

    /// { kind: noise | hum | clicks | gain | heal, … } on the selected range, or on everything.
    fn restore(&mut self, a: &Value) -> Result<Value, String> {
        let s = self.e.session();
        let (rate, tracks, mut r) = (s.sample_rate.hz(), edit::tracks(s, &ids(a, "tracks")), self.range(a));
        if tracks.is_empty() {
            return Err("Select an audio track first".into());
        }
        // clips picked without a range: those
        if a.get("start").is_none() && s.edit.selection.is_empty() {
            let picked: Vec<Range> = s.edit.selected_clips.iter().filter_map(|c| s.find_clip(*c)).map(|(_, c)| c.range()).collect();
            if let (Some(f), Some(t)) = (picked.iter().map(|r| r.start).min(), picked.iter().map(|r| r.end).max()) {
                r = Range::new(f, t);
            }
        }
        let hz = rate as f32;
        let get = |k: &str, d: f64| a.get(k).and_then(Value::as_f64).filter(|v| v.is_finite()).unwrap_or(d) as f32;
        let mut found = 0;
        let kind = text(a, "kind").unwrap_or("").to_string();
        let clips = match kind.as_str() {
            "noise" => {
                let print = self.print.clone().ok_or("Capture a noise print first")?;
                if print.rate != rate {
                    return Err("The noise print was captured at another sample rate".into());
                }
                let d = Denoise { amount: get("amount", 18.0).clamp(0.0, 60.0), sensitivity: get("sensitivity", 6.0).clamp(-12.0, 24.0), smoothing: get("smoothing", 3.0).clamp(0.0, 40.0) as usize, noise_only: yes(a, "noiseOnly") };
                edit::restore(&mut self.e, "Noise Reduction", &tracks, r, |x, ch, _| restore::denoise(x, print.power.get(ch).unwrap_or(&print.power[0]), &d))
            }
            "hum" => {
                let (base, n, q, depth) = (get("base", 50.0).clamp(20.0, 1000.0), get("harmonics", 8.0).clamp(1.0, 64.0) as usize, get("q", 30.0).clamp(1.0, 200.0), get("depth", 40.0).clamp(0.0, 80.0));
                edit::restore(&mut self.e, "Hum Removal", &tracks, r, |x, _, _| restore::dehum(x, hz, base, n, q, depth))
            }
            "clicks" => {
                let (much, longest) = (get("sensitivity", 50.0), (get("longest", 2.0).clamp(0.1, 20.0) * hz / 1000.0) as usize);
                edit::restore(&mut self.e, "Click Removal", &tracks, r, |x, _, _| {
                    let (y, n) = restore::declick(x, much, longest);
                    found += n;
                    y
                })
            }
            "gain" | "heal" => {
                if r.is_empty() || r.len() > i64::from(rate) * 600 {
                    return Err("Mark an area of the spectrum of up to ten minutes".into());
                }
                let (low, high) = (get("low", 0.0), get("high", f64::from(hz) / 2.0));
                if high <= low {
                    return Err("Mark an area of the spectrum first".into());
                }
                let spot = |lead: usize| Spot { from: lead as i64, to: lead as i64 + r.len(), low, high };
                // some of what is around the spot is changed too, so that the edges are soft
                if kind == "heal" {
                    edit::restore(&mut self.e, "Spectral Repair", &tracks, r, |x, _, lead| restore::heal(x, hz, spot(lead)))
                } else {
                    let db = a.get("db").and_then(Value::as_f64).map(|d| d.clamp(-96.0, 48.0) as f32);
                    edit::restore(&mut self.e, if db.is_none() { "Spectral Delete" } else { "Spectral Gain" }, &tracks, r, |x, _, lead| restore::spectral_gain(x, hz, spot(lead), db))
                }
            }
            _ => return Err("no such repair".into()),
        }?;
        Ok(json!({ "clips": clips, "clicks": found }))
    }

    /// The nearest places where the sound crosses zero, for both ends of the selection.
    fn zero(&mut self) -> Result<Value, String> {
        let s = self.e.session();
        let (sel, tracks) = (s.edit.selection, edit::tracks(s, &[]));
        let reach = i64::from(s.sample_rate.hz()) / 50;
        let near = |t: i64| -> i64 {
            let from = (t - reach).max(0);
            let Ok(x) = edit::samples(s, &tracks, Range::new(from, t + reach)) else { return t };
            let Some(x) = x.first() else { return t };
            (1..x.len()).filter(|i| x[i - 1] <= 0.0 && x[*i] > 0.0).map(|i| from + i as i64).min_by_key(|p| (p - t).abs()).unwrap_or(t)
        };
        let (a, b) = (near(sel.start), if sel.is_empty() { near(sel.start) } else { near(sel.end) });
        self.exec("edit.select", &json!({ "start": a, "end": b.max(a) }))
    }

    /// Edits while something is dragged: { do, key, last, … }.
    fn tweak(&mut self, a: &Value) -> Result<Value, String> {
        let (what, key, last) = (text(a, "do").unwrap_or("").to_string(), text(a, "key").unwrap_or("").to_string(), yes(a, "last"));
        let points = |k: &str| -> Vec<(i64, f32)> {
            let mut l: Vec<(i64, f32)> = a.get(k).and_then(Value::as_array).into_iter().flatten().filter_map(|p| Some((p.get(0)?.as_f64()? as i64, p.get(1)?.as_f64()? as f32))).filter(|p| p.1.is_finite()).collect();
            l.sort_by_key(|p| p.0);
            l.dedup_by_key(|p| p.0);
            l
        };
        let clip = ClipId(num(a, "clip") as u64);
        match what.as_str() {
            // the gain line of a clip: points in samples from its start, dB
            "env" => self.hold.change(&mut self.e, "Clip Gain", &key, last, |s| {
                let c = s.find_clip_mut(clip).ok_or("That clip is gone")?;
                c.gain_env = points("points").into_iter().filter(|p| p.0 >= 0 && p.0 <= c.length).map(|(t, v)| (t, v.clamp(-60.0, 24.0))).collect();
                Ok(())
            }),
            // an automation lane as a whole
            "lane" => {
                let param = AutoParam::parse(text(a, "param").unwrap_or("volume")).ok_or("no such lane")?;
                self.hold.change(&mut self.e, "Automation", &key, last, |s| {
                    let t = s.track_mut(TrackId(num(a, "track") as u64)).ok_or("That track is gone")?;
                    let l = t.lane_mut(&param);
                    l.points.clear();
                    l.enabled = true;
                    for (at, value) in points("points") {
                        l.set_point(at.max(0), value);
                    }
                    Ok(())
                })
            }
            // which part of its file a clip shows
            "slip" => self.hold.change(&mut self.e, "Slip Clip", &key, last, |s| {
                let to = num(a, "offset") as i64;
                let c = s.find_clip(clip).map(|(_, c)| c.clone()).ok_or("That clip is gone")?;
                let all = c.source().and_then(|i| s.source(i)).map_or(0, |x| x.frames as i64);
                let need = (c.length as f64 / c.stretch.max(0.01)) as i64;
                if let Some(c) = s.find_clip_mut(clip) && let ClipContent::Audio { offset, .. } = &mut c.content {
                    *offset = to.clamp(0, (all - need).max(0));
                }
                Ok(())
            }),
            _ => Err("no such edit".into()),
        }
        .map(|()| Value::Null)
    }

    // ── pictures

    fn source(&self, a: &Value) -> Option<(Arc<soundcraft_model::SourceAudio>, u64, usize)> {
        let id = num(a, "source") as u64;
        Some((self.e.session().pool.get(SourceId(id))?.clone(), id, num(a, "ch") as usize))
    }

    fn picture(&mut self, w: &Want) {
        let a = &w.arg;
        let kind = text(a, "draw").unwrap_or("");
        // (a wave being recorded comes from the recorder)
        let Some((audio, id, ch)) = self.source(a) else { return };
        let stamp = hash((self.epoch, id, ch, a.to_string()));
        if self.asked.insert(w.key.clone(), stamp) == Some(stamp) {
            return;
        }
        let (key, tile) = (w.key.clone(), num(a, "tile") as usize);
        let draw: Box<dyn FnOnce() -> Option<Picture> + Send> = match kind {
            "wave" => Box::new(move || waves::whole(&audio, ch)),
            "fine" => {
                let block = (num(a, "block") as usize).clamp(1, 256);
                Box::new(move || waves::fine(&audio, ch, block, tile))
            }
            "spectrum" => {
                let stops: Vec<[f32; 3]> = a.get("stops").and_then(Value::as_array).into_iter().flatten().filter_map(|c| {
                    let c = u32::from_str_radix(c.as_str()?.trim_start_matches('#'), 16).ok()?;
                    Some([16, 8, 0].map(|s| ((c >> s) & 255) as f32 / 255.0))
                }).collect();
                let look = Look { stops, floor: num(a, "floor").clamp(20.0, 180.0) as f32, log: yes(a, "log"), window: (num(a, "window") as usize).clamp(256, 16384).next_power_of_two() };
                let (step, h, rate) = ((num(a, "step") as usize).max(1), (num(a, "h") as usize).clamp(8, 2048), self.e.session().sample_rate.as_f64() as f32);
                Box::new(move || spectrum::tile(&audio, ch, rate, step, tile, h, &look))
            }
            _ => return,
        };
        self.lane.submit(&key.clone(), move || {
            if let Some(p) = draw() {
                voice::picture(&key, &p);
            }
        });
    }

    fn part(&mut self, name: &'static str, on: u64, make: impl FnOnce(&Session) -> Value) -> Value {
        if let Some((was, v)) = self.parts.get(name)
            && *was == on
        {
            return v.clone();
        }
        let v = make(self.e.session());
        self.parts.insert(name, (on, v.clone()));
        v
    }

    fn leftovers(&self) -> Vec<Leftover> {
        autosave::leftovers(&self.dir.join("autosave"))
    }

    fn open_audio(&mut self, paths: &[&str]) -> Result<Value, String> {
        let first = paths.first().ok_or("no file")?;
        let ext = Path::new(first).extension().and_then(|e| e.to_str());
        let rate = std::fs::File::open(first).map_err(|e| e.to_string()).and_then(|f| craft_audio::Decoder::open(f, ext, &Default::default()).map_err(|e| e.to_string()))?.info().sample_rate;
        // (a rate no session can have: the file is converted)
        let rate = SampleRate::new(rate).map_or(48_000, |r| r.hz());
        let name = Path::new(first).file_stem().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let mut new = Engine::new(Session::new(name, SampleRate::new(rate).unwrap_or_default()));
        new.execute("file.import_audio", &json!({ "paths": paths, "at": 0, "new_tracks": true })).map_err(plain)?;
        // a sound on its own is edited as one: what is deleted leaves no gap
        new.execute("edit.mode", &json!({ "mode": if paths.len() == 1 { "shuffle" } else { "slip" } })).map_err(plain)?;
        if new.session().all_clips().next().is_none() {
            return Err(new.messages_since(0).last().cloned().unwrap_or_else(|| "There is no audio in that file".into()));
        }
        self.e.replace_session(new.session().clone());
        self.came();
        self.fresh();
        Ok(json!({ "tracks": self.e.session().tracks.len() }))
    }
}

impl App for Audio {
    const NAME: &'static str = "audio";
    const EXT: &'static str = "scraft";

    fn new() -> Self {
        let dir = data_dir();
        let _ = autosave::create_folder(&dir);
        let mut e = Engine::new(Session::default());
        e.set_settings_dir(&dir);
        let threads = std::thread::available_parallelism().map_or(2, |n| (n.get() / 2).clamp(2, 6));
        Audio {
            kept: e.revision,
            e,
            deck: Deck::new(),
            hold: Hold::default(),
            export: Export::default(),
            lane: Lane::new("wave", threads),
            epoch: 1,
            asked: HashMap::new(),
            print: None,
            analysis: Arc::default(),
            saver: Autosaver::new(dir.join("autosave")),
            dir,
            stay: false,
            says: vec![],
            said: 0,
            named: HashMap::new(),
            parts: HashMap::new(),
        }
    }

    fn ask(&mut self, what: &str, a: &Value) -> Result<Value, String> {
        match what {
            // a command of SoundCraft's: { id, params, key: one of many while something is dragged, last }
            "run" | "drag" => {
                let id = text(a, "id").ok_or("no command")?.to_string();
                let none = json!({});
                let p = a.get("params").unwrap_or(&none);
                if self.deck.recording.is_some() && self.e.blocked_while_recording(&id) {
                    return Err("Stop recording first".into());
                }
                let r = match text(a, "key") {
                    Some(key) => {
                        let total = self.e.messages_total();
                        let r = self.e.execute_merged(&id, p, key).map_err(plain);
                        if yes(a, "last") {
                            self.e.end_merge();
                        }
                        self.after(total);
                        r
                    }
                    None => self.exec(&id, p),
                };
                self.deck.sync(&mut self.e);
                self.keep(false);
                r
            }
            // several as one step back: { list: [{ id, params }] }
            "all" => {
                let key = format!("all{}", self.e.revision);
                let total = self.e.messages_total();
                let mut r = Ok(Value::Null);
                for c in a.get("list").and_then(Value::as_array).into_iter().flatten() {
                    r = self.e.execute_merged(text(c, "id").unwrap_or(""), c.get("params").unwrap_or(&json!({})), &key).map_err(plain);
                    if r.is_err() {
                        break;
                    }
                }
                self.e.end_merge();
                self.after(total);
                self.deck.sync(&mut self.e);
                self.keep(false);
                r
            }
            "process" | "restore" | "tweak" | "zero" => {
                if self.deck.recording.is_some() {
                    return Err("Stop recording first".into());
                }
                let r = match what {
                    "process" => self.process(a),
                    "restore" => self.restore(a),
                    "tweak" => self.tweak(a),
                    _ => self.zero(),
                };
                self.deck.sync(&mut self.e);
                self.keep(false);
                r
            }
            "play" => {
                self.play(a);
                Ok(Value::Null)
            }
            "stop" => {
                self.stop(a.get("stay").and_then(Value::as_bool));
                self.keep(false);
                Ok(Value::Null)
            }
            "record" => self.record(a.get("track").and_then(Value::as_u64)).map(|()| Value::Null),
            "view" => {
                self.deck.locate(&mut self.e, num(a, "t") as i64);
                Ok(Value::Null)
            }
            // from time to time: what goes on by itself
            "tick" => {
                let r = self.deck.tick(&mut self.e, self.stay);
                self.tell(r);
                for r in self.export.poll() {
                    self.tell(Some(r));
                }
                if let Some(why) = self.saver.failure() {
                    self.say(&format!("Couldn't save a recovery copy: {why}"), true);
                }
                self.deck.sync(&mut self.e);
                self.keep(false);
                Ok(Value::Null)
            }
            "options" => {
                if let Some(s) = a.get("stay").and_then(Value::as_bool) {
                    self.stay = s;
                }
                Ok(Value::Null)
            }
            "loudness.reset" => {
                self.deck.reset_loudness();
                Ok(Value::Null)
            }
            "devices" => Ok(self.deck.devices()),
            "device" => {
                let t = |k: &str| text(a, k).filter(|t| !t.is_empty()).map(str::to_string);
                let n = |k: &str| a.get(k).and_then(Value::as_u64).filter(|n| *n > 0).map(|n| n as u32);
                self.deck.reopen(&mut self.e, AudioConfig { system: t("system"), output: t("output"), input: t("input"), sample_rate: n("rate"), buffer_size: n("buffer") });
                Ok(Value::Null)
            }
            "print" => {
                let s = self.e.session();
                let sel = s.edit.selection;
                if sel.is_empty() {
                    return Err("Select a stretch of only noise first".into());
                }
                let x = edit::samples(s, &edit::tracks(s, &ids(a, "tracks")), sel)?;
                self.print = Some(Print::of(&x, s.sample_rate.hz())?);
                Ok(Value::Null)
            }
            // comes later as the state's "analysis": { track: 0 is the mix, start, end }
            "analyze" => {
                let (r, track) = (self.range(a), num(a, "track") as u64);
                if r.is_empty() {
                    return Err("There is nothing to analyze".into());
                }
                let mine = self.analysis.fetch_add(1, Ordering::Relaxed) + 1;
                let (now, s) = (self.analysis.clone(), self.e.session_arc());
                voice::state(&json!({ "analyzing": true }));
                self.lane.submit("analysis", move || {
                    let v = spectrum::analyze(&s, (track != 0).then_some(TrackId(track)), r, &|| now.load(Ordering::Relaxed) != mine);
                    if let Some(mut v) = v {
                        v["track"] = json!(track);
                        voice::state(&json!({ "analysis": v, "analyzing": false }));
                    }
                });
                Ok(Value::Null)
            }
            "export" => self.export.start(&self.e.session_arc(), a),
            "export.cancel" => {
                self.export.cancel(num(a, "id") as u64);
                Ok(Value::Null)
            }
            "parse" => {
                let s = self.e.session();
                let fmt = text(a, "format").and_then(soundcraft_time::TimeFormat::from_id).unwrap_or(s.edit.main_counter);
                s.parse_position(text(a, "text").unwrap_or(""), fmt).map(|t| json!(t)).map_err(|_| "That isn't a time".into())
            }
            "grid" => {
                let (f, t) = (num(a, "start") as i64, num(a, "end") as i64);
                Ok(json!(self.e.session().grid_lines(f, t, (num(a, "most") as usize).clamp(1, 2000))))
            }
            "commands" => Ok(command_specs()
                .iter()
                .filter(|c| !hidden(c.id) && !c.menu.is_empty() || matches!(c.id, "clip.gain" | "edit.nudge" | "track.input" | "track.output" | "edit.snap_to_grid"))
                .filter(|c| !soundcraft_engine::cmd::needs_window(c.id))
                .map(|c| json!({ "id": c.id, "name": forms::label(c.label, c.menu), "group": c.menu.first(), "fields": forms::fields(c.params), "query": !c.journal }))
                .collect()),
            "can" => {
                let l = a.get("ids").and_then(Value::as_array).cloned().unwrap_or_default();
                Ok(l.iter().filter_map(Value::as_str).map(|i| (i.to_string(), json!(find_command(i).is_some_and(|c| (c.enabled)(&self.e).is_ok())))).collect::<Map<_, _>>().into())
            }
            "effects" => Ok(state::effects()),
            // plug-ins of other makers, looked for when asked
            "hosted" => {
                let p = json!({ "rescan": yes(a, "again") });
                let mut all = vec![];
                for id in ["engine.clap_plugins", "engine.vst3_plugins"] {
                    if let Value::Array(l) = self.exec(id, &p)? {
                        all.extend(l);
                    }
                }
                Ok(Value::Array(all))
            }
            "undo.to" => {
                let n = a.get("steps").and_then(Value::as_i64).unwrap_or(0);
                for _ in 0..n.unsigned_abs().min(1000) {
                    self.exec(if n < 0 { "edit.undo" } else { "edit.redo" }, &json!({}))?;
                }
                self.deck.sync(&mut self.e);
                Ok(Value::Null)
            }
            "leftovers" => Ok(self.leftovers().iter().map(|l| json!({ "id": l.dir.to_string_lossy(), "name": l.name, "origin": l.origin, "recording": l.recording, "saved": l.saved.duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs()) })).collect()),
            "leftover" => {
                let id = text(a, "id").unwrap_or("");
                let l = self.leftovers().into_iter().find(|l| l.dir.to_string_lossy() == id).ok_or("That copy no longer exists")?;
                if yes(a, "discard") {
                    autosave::discard(&l);
                    return Ok(Value::Null);
                }
                let missing = autosave::recover(&mut self.e, &l).map_err(plain)?;
                self.came();
                // it is kept again before the old copy goes
                self.keep(true);
                if self.saver.flush().is_ok() {
                    autosave::discard(&l);
                }
                Ok(json!({ "missing": missing }))
            }
            "import" => {
                let paths: Vec<&str> = a.get("paths").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).collect();
                let midi: Vec<&str> = paths.iter().copied().filter(|p| p.to_lowercase().ends_with(".mid") || p.to_lowercase().ends_with(".midi")).collect();
                let sound: Vec<&str> = paths.iter().copied().filter(|p| !midi.contains(p)).collect();
                let mut p = json!({ "paths": sound, "at": a.get("at").and_then(Value::as_i64).unwrap_or(0) });
                match a.get("track").and_then(Value::as_u64) {
                    Some(t) => {
                        p["track"] = json!(t);
                        p["new_tracks"] = json!(false);
                    }
                    None => p["new_tracks"] = json!(true),
                }
                let mut r = Ok(Value::Null);
                if !sound.is_empty() {
                    r = self.exec("file.import_audio", &p);
                }
                for m in midi {
                    r = r.and(self.exec("file.import_midi", &json!({ "path": m, "at": p["at"] })));
                }
                self.deck.sync(&mut self.e);
                self.keep(false);
                r
            }
            _ => Err(format!("shade-audio doesn't know “{what}”")),
        }
    }

    fn state(&mut self) -> Map<String, Value> {
        for k in voice::take_dropped() {
            self.asked.remove(&k);
            self.lane.forget(&k);
        }
        let on = hash((self.epoch, self.e.revision));
        let undo: Vec<String> = self.e.undo_history().iter().enumerate().map(|(i, l)| self.step_name(i + 1, l)).collect();
        let redo = self.e.redo_label().map(|l| self.step_name(undo.len() + 1, l));
        let s = self.e.session();
        let doc = json!({
            "title": state::title(&self.e), "path": self.e.path, "dirty": self.e.is_dirty(), "epoch": self.epoch,
            "undo": undo.last(), "redo": redo, "rate": s.sample_rate.hz(), "tracks": s.tracks.iter().filter(|t| t.kind == TrackKind::Audio).count(),
        });
        let mut m = Map::new();
        m.insert("doc".into(), doc);
        m.insert("song".into(), self.part("song", on, state::song));
        m.insert("sel".into(), state::selection(self.e.session()));
        m.insert("history".into(), json!({ "undo": undo, "redo": redo }));
        m.insert("deck".into(), self.deck.state());
        m.insert("jobs".into(), self.export.list());
        m.insert("print".into(), json!(self.print.as_ref().map(|p| p.rate)));
        m.insert("says".into(), Value::Array(self.says.clone()));
        if !self.deck.is_playing() {
            m.insert("clock".into(), self.deck.clock(&self.e));
        }
        m
    }

    fn stamp(&mut self, want: &Want) -> Option<u64> {
        self.picture(want);
        None
    }
    /// Pictures come from their own threads.
    fn draw(&mut self, _: &[&Want]) -> Vec<Option<Picture>> {
        vec![]
    }

    /// { name, rate, depth, tracks: [{ name, format, count }] }
    fn create(&mut self, a: &Value) -> Result<Value, String> {
        self.stop(Some(true));
        let r = self.e.execute("session.new", &json!({ "name": text(a, "name").filter(|n| !n.trim().is_empty()).unwrap_or("Untitled"), "sample_rate": a.get("rate").and_then(Value::as_u64).unwrap_or(48_000), "bit_depth": a.get("depth").cloned().unwrap_or(json!(24)), "template": if yes(a, "demo") { "demo" } else { "blank" } })).map_err(plain)?;
        for t in a.get("tracks").and_then(Value::as_array).into_iter().flatten() {
            self.e.execute("track.new", t).map_err(plain)?;
        }
        self.came();
        self.fresh();
        Ok(r)
    }
    fn open(&mut self, path: &str, _: &Value) -> Result<Value, String> {
        self.stop(Some(true));
        if !path.to_lowercase().ends_with(".scraft") {
            return self.open_audio(&[path]);
        }
        let total = self.e.messages_total();
        let r = self.e.execute("session.open", &json!({ "path": path })).map_err(plain)?;
        self.came();
        for m in self.e.messages_since(total).to_vec() {
            self.say(&m, true);
        }
        Ok(r)
    }
    fn save(&mut self, path: Option<&str>, _: &Value) -> Result<Value, String> {
        let r = match path {
            Some(p) => self.exec("session.save", &json!({ "path": p, "replace": true })),
            None => self.exec("session.save", &json!({})),
        }?;
        self.saver.close(false);
        self.kept = self.e.revision;
        Ok(r)
    }
    fn copy_to(&mut self, path: &Path) -> Result<(), String> {
        self.exec("session.save_copy", &json!({ "path": path.to_string_lossy() })).map(|_| ())
    }
    fn adopt(&mut self, _: Option<&str>, _: &str) {}
    fn path(&self) -> Option<String> {
        self.e.path.clone()
    }
    fn title(&self) -> String {
        state::title(&self.e)
    }
    /// Copies of unsaved work are SoundCraft's own (`leftovers`): the bridge needn't make any.
    fn dirty(&self) -> bool {
        false
    }
    fn rev(&self) -> u64 {
        self.e.revision
    }
}

impl Drop for Audio {
    fn drop(&mut self) {
        // the window has asked about unsaved work
        self.stop(Some(true));
        self.analysis.fetch_add(1, Ordering::Relaxed);
        self.saver.close(false);
        let _ = self.saver.flush_within(std::time::Duration::from_secs(5));
    }
}

// ── the C interface: the bridge's, but the other threads know the window too

#[unsafe(no_mangle)]
pub extern "C" fn so_new(hear: Hear, user: *mut c_void) -> *mut Handle {
    voice::open(hear, user);
    Box::into_raw(Box::new(Handle::new::<Audio>(hear, user)))
}

/// # Safety
/// `h` came from `so_new` and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn so_free(h: *mut Handle) {
    voice::close();
    if !h.is_null() {
        drop(unsafe { Box::from_raw(h) });
    }
}

/// # Safety
/// `h` came from `so_new`; the texts are NUL-terminated.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn so_ask(h: *const Handle, id: u64, what: *const c_char, arg: *const c_char) {
    let Some(h) = (unsafe { h.as_ref() }) else { return };
    if !what.is_null()
        && unsafe { CStr::from_ptr(what) } == c"unwatch"
        && !arg.is_null()
        && let Ok(a) = serde_json::from_slice::<Value>(unsafe { CStr::from_ptr(arg) }.to_bytes())
        && let Some(k) = text(&a, "key")
    {
        voice::dropped(k.to_string());
    }
    unsafe { h.ask(id, what, arg) };
}

#[cfg(test)]
mod tests {
    use super::*;
    use craft_audio::{AudioBuffer, EncodeFormat, EncodeOptions};

    const RATE: u32 = 48_000;

    /// An app with data of its own, and a second of a tone with some hiss as a file.
    fn app(name: &str) -> (Audio, PathBuf) {
        let dir = std::env::temp_dir().join(format!("shade-audio-test-{}-{name}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let x: Vec<f32> = (0..RATE * 2).map(|i| 0.4 * (std::f32::consts::TAU * 440.0 * i as f32 / RATE as f32).sin()).collect();
        let wav = craft_audio::encode(&AudioBuffer { sample_rate: RATE, channels: vec![x.clone(), x] }, &EncodeOptions::new(EncodeFormat::Wav)).unwrap();
        std::fs::write(dir.join("tone.wav"), wav).unwrap();
        let mut a = Audio::new();
        a.dir = dir.clone();
        a.saver = Autosaver::new(dir.join("autosave"));
        a.open(&dir.join("tone.wav").to_string_lossy(), &Value::Null).unwrap();
        (a, dir)
    }
    fn go(a: &mut Audio, what: &str, v: Value) -> Value {
        a.ask(what, &v).unwrap_or_else(|e| panic!("{what} {v}: {e}"))
    }
    fn peak(a: &Audio, r: Range) -> f32 {
        let s = a.e.session();
        soundcraft_mix::render_clips(s, s.tracks[0].id, r)[0].iter().fold(0.0, |m, v| m.max(v.abs()))
    }

    #[test]
    fn opens_edits_undoes_saves() {
        let (mut a, dir) = app("edit");
        let m = a.state();
        assert_eq!((m["doc"]["title"].as_str(), m["doc"]["dirty"].as_bool(), m["doc"]["undo"].as_str()), (Some("tone"), Some(false), None));
        assert_eq!((m["song"]["tracks"].as_array().unwrap().len(), m["song"]["end"].as_i64()), (1, Some(96_000)));
        let track = m["song"]["tracks"][0]["id"].clone();
        let select = |a: &mut Audio, f: i64, t: i64| go(a, "run", json!({ "id": "edit.select", "params": { "tracks": [track], "start": f, "end": t } }));

        // an effect on part of a clip is one step
        select(&mut a, 24_000, 48_000);
        go(&mut a, "process", json!({ "process": "gain", "params": { "gain": -20.0 } }));
        assert!(peak(&a, Range::new(30_000, 40_000)) < 0.05 && peak(&a, Range::new(0, 20_000)) > 0.39);
        go(&mut a, "undo.to", json!({ "steps": -1 }));
        assert_eq!(a.e.session().tracks[0].clips().len(), 1);
        assert!(peak(&a, Range::new(30_000, 40_000)) > 0.39);

        // the same for a restoration
        select(&mut a, 24_000, 48_000);
        go(&mut a, "restore", json!({ "kind": "gain", "low": 200, "high": 900 }));
        assert!(peak(&a, Range::new(32_000, 40_000)) < 0.02);
        go(&mut a, "undo.to", json!({ "steps": -1 }));
        assert!(peak(&a, Range::new(30_000, 40_000)) > 0.39);
        assert!(a.ask("restore", &json!({ "kind": "noise" })).is_err(), "no print yet");

        // a drag is one step
        let clip = a.e.session().tracks[0].clips()[0].id.0;
        for (i, v) in [-3.0, -9.0, -20.0].iter().enumerate() {
            go(&mut a, "tweak", json!({ "do": "env", "key": "e", "clip": clip, "points": [[0, v]], "last": i == 2 }));
        }
        assert!(peak(&a, Range::new(0, 40_000)) < 0.05);
        go(&mut a, "undo.to", json!({ "steps": -1 }));
        assert!(peak(&a, Range::new(0, 40_000)) > 0.39);
        go(&mut a, "undo.to", json!({ "steps": 1 }));

        let file = dir.join("one.scraft");
        a.save(Some(&file.to_string_lossy()), &Value::Null).unwrap();
        assert!(!a.e.is_dirty() && file.exists());
        a.create(&json!({ "name": "New", "rate": 44_100, "tracks": [{ "name": "Voice", "format": "mono" }] })).unwrap();
        assert_eq!((a.e.session().sample_rate.hz(), a.e.can_undo(), a.e.is_dirty()), (44_100, false, false));
        a.open(&file.to_string_lossy(), &Value::Null).unwrap();
        assert!(peak(&a, Range::new(0, 40_000)) < 0.05, "{:?}", a.says);
        drop(a);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn keeps_unsaved_work() {
        let (mut a, dir) = app("keep");
        go(&mut a, "run", json!({ "id": "track.new", "params": { "name": "Second" } }));
        a.saver.flush().unwrap();
        let l = go(&mut a, "leftovers", Value::Null);
        // what this window holds itself is not a leftover
        assert_eq!(l.as_array().unwrap().len(), 0, "{l}");
        a.saver.close(true);
        a.saver.flush().unwrap();
        let mut b = Audio::new();
        b.dir = dir.clone();
        b.saver = Autosaver::new(dir.join("autosave"));
        let l = go(&mut b, "leftovers", Value::Null);
        assert_eq!(l.as_array().unwrap().len(), 1, "{l}");
        go(&mut b, "leftover", json!({ "id": l[0]["id"] }));
        assert_eq!(b.e.session().tracks.len(), 2);
        assert!(b.e.is_dirty());
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn exports_every_format() {
        let (mut a, dir) = app("export");
        for (format, ext) in [("wav", "wav"), ("aiff", "aiff"), ("flac", "flac"), ("alac", "m4a"), ("aac", "m4a"), ("mp3", "mp3")] {
            let path = dir.join(format!("{format}.{ext}"));
            go(&mut a, "export", json!({ "path": path.to_string_lossy(), "format": format, "kbps": 192, "normalize": "loudness", "lufs": -23.0, "ceiling": -1.0, "start": 0 }));
            let mut said = vec![];
            for _ in 0..600 {
                said.extend(a.export.poll());
                if !said.is_empty() {
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(50));
            }
            assert!(matches!(said.first(), Some(Ok(_))), "{format}: {said:?}");
            let (_, b) = craft_audio::decode(&std::fs::read(&path).unwrap(), Some(ext)).unwrap();
            let p = b.channels[0].iter().fold(0.0f32, |m, v| m.max(v.abs()));
            assert!((90_000..110_000).contains(&b.frames()) && (0.05..0.15).contains(&p), "{format}: {} frames, peak {p}", b.frames());
        }
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn every_command_shown_exists_and_reads() {
        let (mut a, dir) = app("commands");
        let l = go(&mut a, "commands", Value::Null);
        let l = l.as_array().unwrap();
        assert!(l.len() > 60, "{}", l.len());
        for c in l {
            println!("{} | {} | {}", c["id"], c["name"], c["fields"].as_array().unwrap().iter().map(|f| format!("{}:{}", f["id"].as_str().unwrap(), f["kind"].as_str().unwrap())).collect::<Vec<_>>().join(" "));
        }
        let fx = go(&mut a, "effects", Value::Null);
        assert!(fx.as_array().unwrap().len() > 20);
        let _ = std::fs::remove_dir_all(dir);
    }
}
