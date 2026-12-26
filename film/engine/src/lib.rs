//! shade-film's engine: FilmCraft's session on a thread of its own behind the office bridge, with
//! pictures, playback and sound on theirs.

mod ahead;
mod forms;
mod lane;
mod microphone;
mod order;
mod outside;
mod pictures;
mod player;
mod sample;
mod state;
mod voice;

use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, c_char, c_void};
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex};

use filmcraft_audio_dsp::channels::Mixdown;
use filmcraft_engine::autosave::AutosaveConfig;
use filmcraft_engine::clip_ops::source_view;
use filmcraft_engine::commands::command_specs;
use filmcraft_engine::{Event, Session};
use filmcraft_project::{ClipId, ItemId, ItemKind, MediaRef, TrackId};
use filmcraft_time::Tick;
use serde_json::{Map, Value, json};
use shade_office_bridge::{App, Handle, Hear, Picture, Want, hash, num, text, yes};

use lane::Lane;
use pictures::{Cache, Monitors};
use player::{Order, Player, What};

pub struct Film {
    s: Session,
    monitors: Arc<Monitors>,
    player: Option<Player>,
    run: u64,
    looping: bool,
    /// The monitors' own threads, and those for everything small.
    big: Lane,
    small: Lane,
    cache: Cache,
    /// The stamp each watched picture was last asked for with.
    asked: HashMap<String, u64>,
    /// The program picture as it was last shown, for the scopes.
    shown: Arc<Mutex<Option<Arc<Picture>>>>,
    scopes: Arc<Mutex<Vec<Scoped>>>,
    scoped: Arc<Lane>,
    outside: outside::Outside,
    says: Vec<Value>,
    said: u64,
    parts: HashMap<&'static str, (u64, Value)>,
}

/// FilmCraft's data (settings, presets, copies of unsaved work) in a place of ours.
fn data_dir() -> PathBuf {
    let data = std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).filter(|p| p.is_absolute());
    data.unwrap_or_else(|| PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".local/share")).join("shade-film")
}

fn local_offset(unix: i64) -> i32 {
    use chrono::{Local, Offset, TimeZone};
    Local.timestamp_opt(unix, 0).single().map_or(0, |t| t.offset().fix().local_minus_utc())
}

struct Card(filmcraft_gpu::ExportRenderer);

impl filmcraft_export::FrameRenderer for Card {
    fn render(&mut self, p: &filmcraft_project::Project, seq: ItemId, t: Tick, o: filmcraft_render::RenderOptions, s: &dyn filmcraft_render::SourceProvider) -> Option<filmcraft_render::Image> {
        self.0.render(p, seq, t, o, s)
    }
    fn caps(&self) -> filmcraft_render::plan::DeviceCaps {
        self.0.caps()
    }
    fn render_rgba8(&mut self, p: &filmcraft_project::Project, seq: ItemId, t: Tick, o: filmcraft_render::RenderOptions, s: &dyn filmcraft_render::SourceProvider) -> Option<(usize, usize, Vec<u8>)> {
        self.0.render_rgba8(p, seq, t, o, s)
    }
}

impl Film {
    fn exec(&mut self, id: &str, p: Value) -> Result<Value, String> {
        self.s.execute(id, p).map_err(|e| e.to_string())
    }

    fn events(&mut self) {
        for e in self.s.drain_events() {
            match e {
                // a master being finished isn't the film being finished
                Event::Toast { message, .. } if message == "Export queue finished" && self.outside.busy() => {}
                Event::Toast { message, error } => {
                    self.said += 1;
                    self.says.push(json!({ "n": self.said, "text": message, "error": error }));
                }
                Event::OpenSource(i) | Event::CueSource(i) => self.tell("source", i.0),
                Event::OpenSequence(i) => self.tell("sequence", i.0),
                Event::RevealInProject(i) => self.tell("reveal", i.0),
                Event::ProjectChanged { .. } => {}
            }
        }
        let n = self.says.len().saturating_sub(12);
        self.says.drain(..n);
    }

    fn tell(&mut self, what: &str, id: u64) {
        self.said += 1;
        self.says.push(json!({ "n": self.said, "show": what, "id": id }));
    }

    // ── playing

    fn stop(&mut self) {
        let Some(p) = self.player.take() else { return };
        let what = p.what;
        let t = p.stop();
        self.run += 1;
        match what {
            What::Program(_) => {
                // what the faders did while it played becomes points on their lines
                if self.s.mixrec.active()
                    && let Err(e) = filmcraft_engine::mixer::record_stop(&mut self.s, t)
                {
                    self.s.error_toast("mixer", format!("Fader automation wasn't saved: {e}"));
                }
                self.s.set_playhead(t);
            }
            What::Source { .. } => {
                let _ = self.s.execute("source.setPlayhead", json!({ "time": t.0 }));
            }
        }
        self.asked.remove(if matches!(what, What::Program(_)) { "program" } else { "source" });
    }

    fn play(&mut self, a: &Value) -> Result<Value, String> {
        self.stop();
        let speed = a.get("speed").and_then(Value::as_f64).filter(|s| s.is_finite() && *s != 0.0).unwrap_or(1.0).clamp(-16.0, 16.0);
        let t = |k: &str| a.get(k).and_then(Value::as_f64).map(|t| Tick(t as i64));
        let (what, rate, mut start, mut end, here) = if text(a, "which") == Some("source") {
            let item = self.s.state.source_item.ok_or("There is no clip in the source monitor")?;
            let v = source_view(&self.s, item).ok_or("That clip can't be played")?;
            let sequence = self.s.project.sequence(v.media).is_some();
            let (a, b) = if self.looping { (v.mark_in.unwrap_or(v.start), v.mark_out.map_or(v.end, |o| o + v.rate.frame_duration())) } else { (v.start, v.end) };
            (What::Source { media: v.media, sequence }, v.rate, a, b, self.s.state.source_playhead)
        } else {
            let seq = self.s.state.active_sequence.ok_or("There is no sequence to play")?;
            let q = self.s.active_sequence().ok_or("There is no sequence to play")?;
            let (r, end) = (q.settings.frame_rate, q.duration());
            let (a, b) = if self.looping { (q.mark_in.unwrap_or(Tick::ZERO), q.mark_out.map_or(end, |o| o + r.frame_duration())) } else { (Tick::ZERO, end) };
            (What::Program(seq), r, a, b, self.s.playhead())
        };
        start = t("from").unwrap_or(start);
        end = t("to").unwrap_or(end);
        if end <= start {
            return Err("Nothing to play".into());
        }
        let last = Tick(end.0 - rate.frame_duration().0).max(start);
        let from = match t("at").unwrap_or(here) {
            h if speed > 0.0 && (h >= last || h < start) => start,
            h if speed < 0.0 && h <= start => last,
            h => h.min(last),
        };
        self.run += 1;
        let (shown, scopes, lane) = (self.shown.clone(), self.scopes.clone(), self.scoped.clone());
        self.s.previews.live.publish_project(self.s.project.clone());
        if matches!(what, What::Program(_)) && speed > 0.0 && self.writes() {
            self.exec("mixer.recordStart", json!({ "time": from.0 }))?;
        }
        self.player = Some(Player::start(Order {
            what,
            run: self.run,
            from,
            start,
            end,
            looping: self.looping || yes(a, "loop"),
            speed,
            rate,
            project: self.s.project.clone(),
            media: self.s.media.clone(),
            services: self.s.services.clone(),
            previews: self.s.previews.clone(),
            monitors: self.monitors.clone(),
            out_map: [self.s.prefs.audio_hardware.map_left, self.s.prefs.audio_hardware.map_right],
            mixdown: Mixdown::from_id(&self.s.prefs.audio.mixdown_type).unwrap_or_default(),
            muted: yes(a, "muted"),
            shown: Arc::new(move |p| look(&p, &shown, &scopes, &lane)),
        }));
        Ok(Value::Null)
    }

    /// Whether a fader is set to have its moves written down.
    fn writes(&self) -> bool {
        self.s.active_sequence().is_some_and(|q| {
            q.strip_ids().into_iter().any(|id| q.strip(id).is_some_and(|t| t.mixer.mode.writes()) || filmcraft_engine::mixer::clip_mode(&self.s, id).writes())
        })
    }

    fn clock(&self) -> Value {
        json!({ "t": self.s.playhead().0, "run": self.run, "playing": "", "speed": 0 })
    }

    // ── pictures

    /// Asks for `want` if it would come out differently than the last time.
    fn picture(&mut self, want: &Want) {
        let kind = text(&want.arg, "draw").unwrap_or(&want.key).to_string();
        match kind.as_str() {
            "program" => self.program(want),
            "source" => self.source(want),
            "cameras" => self.cameras(want),
            "thumb" | "clip" | "peaks" | "sample" | "frame" => self.little(want, &kind),
            "scope" => {
                let inks = want.arg.get("inks").and_then(Value::as_array).map(|l| l.iter().filter_map(Value::as_str).filter_map(filmcraft_project::HexColor::parse).map(|c| c.0.map(|v| f32::from(v) / 255.0)).collect::<Vec<_>>());
                let inks = inks.and_then(|l| <[[f32; 3]; 3]>::try_from(l).ok()).unwrap_or(pictures::INKS);
                let one = (want.key.clone(), text(&want.arg, "kind").unwrap_or("waveform").to_string(), inks);
                let mut g = self.scopes.lock().unwrap_or_else(|e| e.into_inner());
                if !g.contains(&one) {
                    g.retain(|(k, ..)| *k != one.0);
                    g.push(one);
                    drop(g);
                    let last = self.shown.lock().unwrap_or_else(|e| e.into_inner()).clone();
                    if let Some(p) = last {
                        look(&p, &self.shown.clone(), &self.scopes, &self.scoped);
                    }
                }
            }
            _ => {}
        }
    }

    fn fresh(&mut self, key: &str, stamp: u64) -> bool {
        self.asked.insert(key.to_string(), stamp) != Some(stamp)
    }

    fn room(&self, want: &Want) -> (u32, u32) {
        (num(&want.arg, "w").clamp(16.0, 8192.0) as u32, num(&want.arg, "h").clamp(16.0, 8192.0) as u32)
    }

    fn look_of_monitors(&self) -> (u32, bool) {
        (self.monitors.quality.load(Ordering::Relaxed), self.monitors.effects.load(Ordering::Relaxed))
    }

    fn program(&mut self, want: &Want) {
        let (w, h) = self.room(want);
        self.monitors.resize("program", w, h);
        if self.player.as_ref().is_some_and(|p| matches!(p.what, What::Program(_))) {
            return;
        }
        let Some(seq) = self.s.state.active_sequence else { return };
        let t = self.s.playhead();
        let stamp = hash((self.s.render_revision(), self.s.document_epoch, seq.0, t.0, w, h, self.look_of_monitors(), self.s.media.use_proxies(), self.run));
        if !self.fresh("program", stamp) {
            return;
        }
        let provider = self.s.media.provider(self.s.project.clone(), self.s.services.clone());
        let (project, monitors, previews, media) = (self.s.project.clone(), self.monitors.clone(), self.s.previews.clone(), self.s.media.clone());
        let (shown, scopes, lane) = (self.shown.clone(), self.scopes.clone(), self.scoped.clone());
        self.big.submit("program", move || {
            thread_local!(static CARD: std::cell::RefCell<pictures::Gpu> = const { std::cell::RefCell::new(None) });
            let p = CARD.with_borrow_mut(|gpu| pictures::program_picture(&project, seq, t, &monitors, &provider, Some((&previews, &media)), gpu));
            if let Some(p) = p {
                voice::picture("program", &p);
                look(&Arc::new(p), &shown, &scopes, &lane);
            }
        });
    }

    fn source(&mut self, want: &Want) {
        let (w, h) = self.room(want);
        self.monitors.resize("source", w, h);
        if self.player.as_ref().is_some_and(|p| matches!(p.what, What::Source { .. })) {
            return;
        }
        let Some(v) = self.s.state.source_item.and_then(|i| source_view(&self.s, i)) else { return };
        let t = self.s.state.source_playhead;
        let stamp = hash((self.content(v.media), v.item.0, t.0, w, h, self.look_of_monitors(), self.run));
        if !self.fresh("source", stamp) {
            return;
        }
        let provider = self.s.media.provider(self.s.project.clone(), self.s.services.clone());
        let (project, monitors) = (self.s.project.clone(), self.monitors.clone());
        self.big.submit("source", move || {
            if let Some(p) = pictures::source_picture(&project, v.media, t, &monitors, &provider) {
                voice::picture("source", &p);
            }
        });
    }

    /// The angles of the multi-camera clip under the playhead, side by side.
    fn cameras(&mut self, want: &Want) {
        let now = self.s.playhead();
        let Some(item) = filmcraft_engine::multicam::multicam_clip_at(&self.s, now).map(|c| c.1.item) else { return };
        let t = Tick(filmcraft_engine::multicam::inspect_at(&self.s, now)["sourceTime"].as_i64().unwrap_or(0));
        let (side, page) = (self.s.state.multicam_view.layout, self.s.state.multicam_view.page);
        let (w, _) = self.room(want);
        let stamp = hash((self.s.render_revision(), item.0, t.0, w, side, page));
        if !self.fresh(&want.key, stamp) {
            return;
        }
        let provider = self.s.media.provider(self.s.project.clone(), self.s.services.clone());
        let (project, key) = (self.s.project.clone(), want.key.clone());
        self.big.submit("cameras", move || {
            let Some(q) = project.sequence(item) else { return };
            let across = side.unwrap_or(2) as f32;
            let scale = (w as f32 / across / q.settings.width.max(1) as f32).clamp(0.02, 1.0);
            if let Some((i, _)) = filmcraft_render::multicam::render_grid_page(&project, item, t, scale, side, page, &provider) {
                voice::picture(&key, &Picture { w: i.w as u32, h: i.h as u32, rgba: i.over_black_with_alpha_rgba8() });
            }
        });
    }

    /// Changes when the item's own picture or sound does, not with every edit.
    fn content(&self, id: ItemId) -> u64 {
        let Some(it) = self.s.project.item(id) else { return 0 };
        match &it.kind {
            ItemKind::Media(m) => {
                let path = match &m.media {
                    MediaRef::File { path } => path.clone(),
                    MediaRef::Generator(g) => format!("{g:?}"),
                };
                hash((id.0, path, format!("{:?}", m.interpret), m.offline, self.s.media.use_proxies() && m.proxy.is_some()))
            }
            ItemKind::Subclip { parent, .. } => self.content(*parent),
            _ => hash((id.0, self.s.render_revision())),
        }
    }

    fn little(&mut self, want: &Want, kind: &str) {
        let a = &want.arg;
        let item = ItemId(num(a, "item") as u64);
        let clip = ClipId(num(a, "clip") as u64);
        let (t, h) = (Tick(num(a, "t") as i64), num(a, "h").clamp(16.0, 1080.0) as u32);
        let seq = self.s.state.active_sequence;
        let stream = num(a, "stream") as usize;
        let angle = a.get("angle").and_then(Value::as_u64).map(|n| n as usize);
        let what = a.get("run").map(Value::to_string).unwrap_or_default();
        let own = match kind {
            "clip" => state::clip_in(&self.s, clip).map_or(0, |c| hash(serde_json::to_string(&c.effects).unwrap_or_default())),
            "sample" => hash((self.s.playhead().0, self.tried_on().map(|c| c.0), self.s.render_revision(), a.get("params").map(Value::to_string))),
            "frame" => hash((self.s.render_revision(), seq.map(|q| q.0))),
            _ => self.content(item),
        };
        let stamp = hash((kind, item.0, clip.0, t.0, h, stream, angle, &what, own, self.s.document_epoch));
        if !self.fresh(&want.key, stamp) {
            return;
        }
        let key = want.key.clone();
        if let Some(p) = self.cache.get(stamp) {
            self.small.forget(&key);
            voice::picture(&key, &p);
            return;
        }
        let provider = self.s.media.provider(self.s.project.clone(), self.s.services.clone());
        let (project, cache, kind) = (self.s.project.clone(), self.cache.clone(), kind.to_string());
        let sample = sample::Sample {
            project: project.clone(),
            media: self.s.media.clone(),
            services: self.s.services.clone(),
            seq,
            clip: self.tried_on(),
            at: self.s.playhead(),
            run: text(a, "run").unwrap_or("").to_string(),
            params: a.get("params").cloned().filter(Value::is_object).unwrap_or(json!({})),
        };
        self.small.submit(&key.clone(), move || {
            let p = match kind.as_str() {
                "thumb" => pictures::thumb(&project, item, angle, t, h, &provider),
                "clip" => seq.and_then(|q| pictures::clip_alone(&project, q, clip, t, h, &provider)),
                "sample" => sample::draw(sample, h),
                "frame" => seq.and_then(|q| pictures::frame(&project, q, t, h, &provider)),
                _ => pictures::peaks(&project, item, stream, &provider),
            };
            if let Some(p) = p {
                voice::picture(&key, &p);
                cache.put(stamp, Arc::new(p));
            }
        });
    }

    /// The clip an effect would go on: the picked one if it has a picture here, else what is on top at the playhead.
    fn tried_on(&self) -> Option<ClipId> {
        let (q, t) = (self.s.active_sequence()?, self.s.playhead());
        let mut here = q.video_tracks.iter().rev().filter(|tr| tr.enabled).filter_map(|tr| tr.item_at(t));
        here.clone().find(|c| self.s.state.selection.contains(&c.id)).or_else(|| here.next()).map(|c| c.id)
    }

    /// A part of the state, made again only when `on` changed.
    fn part(&mut self, name: &'static str, on: u64, make: impl FnOnce(&Session) -> Value) -> Value {
        if let Some((was, v)) = self.parts.get(name)
            && *was == on
        {
            return v.clone();
        }
        let v = make(&self.s);
        self.parts.insert(name, (on, v.clone()));
        v
    }
}

/// A scope that is open: its key, its kind, and what red, green and blue are drawn in.
type Scoped = (String, String, [[f32; 3]; 3]);

/// A program picture was shown: draw the scopes that are open from it.
fn look(p: &Arc<Picture>, shown: &Mutex<Option<Arc<Picture>>>, scopes: &Mutex<Vec<Scoped>>, lane: &Lane) {
    *shown.lock().unwrap_or_else(|e| e.into_inner()) = Some(p.clone());
    for (key, kind, inks) in scopes.lock().unwrap_or_else(|e| e.into_inner()).iter().cloned() {
        let p = p.clone();
        lane.submit(&key.clone(), move || {
            if let Some(s) = pictures::scope(&kind, inks, &p) {
                voice::picture(&key, &s);
            }
        });
    }
}

impl App for Film {
    const NAME: &'static str = "film";
    const EXT: &'static str = "fcproj";

    fn new() -> Self {
        filmcraft_platform::register();
        filmcraft_export::register_frame_renderer(|| Some(Box::new(Card(filmcraft_gpu::ExportRenderer::new()?))));
        let dir = data_dir();
        let _ = filmcraft_engine::autosave::set_data_dir_override(dir.clone());
        let mut s = Session::default();
        let mut cfg = AutosaveConfig::new(dir);
        cfg.local_offset = local_offset;
        let kept = s.start_autosave(cfg);
        s.voiceover.input = Some(Box::new(microphone::CpalIn::new(&s.prefs.audio_hardware.device_class)));
        s.memory_probe = Some(filmcraft_platform::memory::available_physical_memory);
        if let Err(e) = kept {
            s.error_toast("autosave", format!("Couldn't save a recovery copy: {e}"));
        }
        let small = std::thread::available_parallelism().map_or(3, |n| (n.get() / 4).clamp(2, 4));
        Film {
            s,
            monitors: Arc::default(),
            player: None,
            run: 0,
            looping: false,
            big: Lane::new("monitor", 2, false),
            small: Lane::new("small", small, true),
            cache: Cache::default(),
            asked: HashMap::new(),
            shown: Arc::default(),
            scopes: Arc::default(),
            scoped: Arc::new(Lane::new("scope", 1, true)),
            outside: outside::Outside::default(),
            says: vec![],
            said: 0,
            parts: HashMap::new(),
        }
    }

    fn ask(&mut self, what: &str, a: &Value) -> Result<Value, String> {
        match what {
            // a command of FilmCraft's; "drag" is one of many while something is being dragged
            "run" | "drag" => {
                let id = text(a, "id").ok_or("no command")?.to_string();
                // moving the playhead or the time under it ends playing
                if self.player.is_some() && (id.starts_with("playhead.") || id.starts_with("file.") || matches!(id.as_str(), "sequence.open" | "source.open" | "source.setPlayhead" | "edit.undo" | "edit.redo")) {
                    self.stop();
                }
                // what is done "at the playhead" is done where it is now, not where playing began
                if let Some(p) = &self.player
                    && matches!(p.what, What::Program(_))
                {
                    self.s.set_playhead(p.at());
                }
                let r = self.exec(&id, a.get("params").cloned().unwrap_or(json!({})));
                self.events();
                r
            }
            "play" => self.play(a),
            // exports and media that go through ffmpeg
            "outside" => Ok(outside::can()),
            "outside.export" => self.outside.export(&mut self.s, a),
            "outside.bring" => self.outside.bring(&mut self.s, a, &data_dir()),
            "outside.act" => self.outside.act(&mut self.s, a),
            "making" => Ok(self.outside.list(&mut self.s)),
            // FilmCraft has no command for the order of a clip's effects: { clip, from, to }
            "effects.move" => {
                self.stop();
                let (Some(from), Some(to)) = (a.get("from").and_then(Value::as_u64), a.get("to").and_then(Value::as_u64)) else { return Err("Which effect, and where to?".into()) };
                let r = order::shift(&mut self.s, ClipId(num(a, "clip") as u64), from as usize, to as usize);
                self.events();
                r.map(|()| Value::Null)
            }
            "stop" => {
                self.stop();
                Ok(Value::Null)
            }
            // where a monitor looks: { which, t }
            "view" => {
                self.stop();
                let t = Tick(num(a, "t") as i64);
                if text(a, "which") == Some("source") {
                    self.exec("source.setPlayhead", json!({ "time": t.0.max(0) }))?;
                } else {
                    self.s.set_playhead(t);
                }
                Ok(Value::Null)
            }
            // from time to time: what goes on by itself
            "tick" => {
                if self.player.as_ref().is_some_and(Player::ended) {
                    self.stop();
                }
                self.s.poll_persistence();
                let (came, ready) = self.outside.poll(&mut self.s);
                for text in ready {
                    self.said += 1;
                    self.says.push(json!({ "n": self.said, "text": text, "error": false }));
                }
                for c in came {
                    self.said += 1;
                    self.says.push(json!({ "n": self.said, "show": "converted", "id": c.item, "from": c.from }));
                }
                self.events();
                Ok(Value::Null)
            }
            "monitor" => {
                if let Some(q) = a.get("quality").and_then(Value::as_u64) {
                    self.monitors.quality.store(q as u32, Ordering::Relaxed);
                }
                if let Some(e) = a.get("effects").and_then(Value::as_bool) {
                    self.monitors.effects.store(e, Ordering::Relaxed);
                }
                if let Some(l) = a.get("loop").and_then(Value::as_bool) {
                    self.looping = l;
                }
                Ok(Value::Null)
            }
            // a fader held while playing: heard at once, written when let go
            "hold" => {
                let id = num(a, "track") as u64;
                let (strip, lane) = (if id == 0 { filmcraft_project::mixer::MASTER_STRIP } else { TrackId(id) }, text(a, "lane").unwrap_or("volume"));
                let at = self.player.as_ref().filter(|p| matches!(p.what, What::Program(_))).map_or_else(|| self.s.playhead(), Player::at);
                match a.get("value").and_then(Value::as_f64) {
                    Some(v) => filmcraft_engine::mixer::touch(&mut self.s, strip, lane, v, at),
                    None => filmcraft_engine::mixer::release(&mut self.s, strip, lane, at),
                }
                .map_err(|e| e.to_string())
            }
            "commands" => Ok(command_specs()
                .iter()
                .map(|c| {
                    json!({ "id": c.id, "name": c.label.trim_end_matches('…'), "group": c.menu, "fields": forms::fields(c.params), "takes": c.params, "query": !c.journal })
                })
                .collect()),
            "can" => {
                let ids = a.get("ids").and_then(Value::as_array).cloned().unwrap_or_default();
                Ok(ids.iter().filter_map(Value::as_str).map(|i| (i.to_string(), json!(self.s.is_enabled(i)))).collect::<Map<_, _>>().into())
            }
            "effects" => Ok(state::effects()),
            "monitored" => Ok(json!({ "gpu": filmcraft_gpu::ExportRenderer::new().is_some() })),
            _ => Err(format!("shade-film doesn't know “{what}”")),
        }
    }

    fn state(&mut self) -> Map<String, Value> {
        // after every watched picture was looked at: forget those no longer watched
        let gone = voice::take_dropped();
        for k in &gone {
            self.asked.remove(k);
            self.small.forget(k);
        }
        if !gone.is_empty() {
            let gone: HashSet<&String> = gone.iter().collect();
            self.scopes.lock().unwrap_or_else(|e| e.into_inner()).retain(|(k, ..)| !gone.contains(k));
        }
        let rev = hash((self.s.revision, self.s.document_epoch));
        let sel = {
            let mut h = std::hash::DefaultHasher::new();
            state::selection(&self.s).to_string().hash(&mut h);
            h.finish()
        };
        let here = if self.player.is_some() { 0 } else { self.s.playhead().0 };
        let seq = hash((rev, self.s.state.active_sequence.map(|s| s.0), format!("{:?}", self.s.targeting()), self.s.state.show_through_edits));
        let mut m = Map::new();
        m.insert("doc".into(), state::doc(&self.s));
        m.insert("seq".into(), self.part("seq", seq, state::sequence));
        m.insert("bins".into(), self.part("bins", rev, state::bins));
        m.insert("sel".into(), state::selection(&self.s));
        m.insert("switches".into(), state::switches(&self.s));
        m.insert("source".into(), state::source(&self.s));
        // while it plays these stay as they were: the numbers would only flicker
        m.insert("clip".into(), self.part("clip", hash((rev, sel, here, self.s.state.active_sequence.map(|s| s.0))), state::inspected));
        m.insert("fade".into(), self.part("fade", hash((rev, sel)), state::fade));
        m.insert("mixer".into(), self.part("mixer", hash((seq, here)), state::mixer));
        m.insert("jobs".into(), self.s.jobs.iter().map(|j| self.outside.named(j.to_json())).chain(self.outside.jobs()).collect());
        m.insert("says".into(), Value::Array(self.says.clone()));
        if self.player.is_none() {
            m.insert("clock".into(), self.clock());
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

    fn create(&mut self, a: &Value) -> Result<Value, String> {
        self.stop();
        let id = if yes(a, "demo") { "file.openDemoProject" } else { "file.newProject" };
        let r = self.exec(id, json!({ "name": text(a, "name").unwrap_or("Untitled"), "force": true }));
        self.events();
        r
    }
    fn open(&mut self, path: &str, _: &Value) -> Result<Value, String> {
        self.stop();
        let r = self.exec("file.open", json!({ "path": path, "force": true }));
        self.events();
        r
    }
    fn save(&mut self, path: Option<&str>, _: &Value) -> Result<Value, String> {
        match path {
            Some(p) => self.exec("file.saveAs", json!({ "path": p })),
            None => self.exec("file.save", json!({})),
        }
    }
    fn copy_to(&mut self, path: &Path) -> Result<(), String> {
        self.exec("file.saveCopy", json!({ "path": path.to_string_lossy() })).map(|_| ())
    }
    fn adopt(&mut self, _: Option<&str>, _: &str) {}
    fn path(&self) -> Option<String> {
        self.s.path.clone()
    }
    fn title(&self) -> String {
        state::title(&self.s)
    }
    /// FilmCraft keeps copies of unsaved work itself (`file.recoveryList`): the bridge needn't.
    fn dirty(&self) -> bool {
        false
    }
    fn rev(&self) -> u64 {
        self.s.revision
    }
}

impl Drop for Film {
    fn drop(&mut self) {
        self.stop();
        self.outside = outside::Outside::default();
        self.s.shutdown();
    }
}

// ── the C interface: the bridge's, but the pictures' threads know the window too

#[unsafe(no_mangle)]
pub extern "C" fn so_new(hear: Hear, user: *mut c_void) -> *mut Handle {
    voice::open(hear, user);
    Box::into_raw(Box::new(Handle::new::<Film>(hear, user)))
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
