//! Playing: the sound card is the clock, threads draw ahead of it, and one shows each frame when it
//! is due. A machine that can't keep up skips frames; the sound never waits.

use std::collections::{BTreeMap, VecDeque};
use std::sync::atomic::{AtomicBool, AtomicI64, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use filmcraft_audio_dsp::channels::{Layout, Mixdown};
use filmcraft_audio_dsp::resample::StreamResampler;
use filmcraft_engine::previews::{MixOutput, PreviewStore};
use filmcraft_engine::{MediaPool, Services};
use filmcraft_project::{ItemId, Project};
use filmcraft_render::SourceProvider;
use filmcraft_time::{FrameRate, Tick};
use serde_json::{Map, Value, json};
use shade_office_bridge::Picture;

use crate::ahead::{self, AudioStats};
use crate::pictures::{Monitors, program_picture, source_picture};
use crate::voice;

const DRAWERS: usize = 4;
/// Frames kept ready ahead of the clock.
const AHEAD: i64 = 10;

#[derive(Clone, Copy, PartialEq)]
pub enum What {
    Program(ItemId),
    /// The clip in the source monitor: what was opened, and the media it shows.
    Source { media: ItemId, sequence: bool },
}

pub struct Order {
    pub what: What,
    /// Which run this is; the window tells old clocks from new ones by it.
    pub run: u64,
    pub from: Tick,
    pub start: Tick,
    pub end: Tick,
    pub looping: bool,
    /// Negative plays backwards.
    pub speed: f64,
    pub rate: FrameRate,
    pub project: Arc<Project>,
    pub media: Arc<MediaPool>,
    pub services: Arc<dyn Services>,
    pub previews: Arc<PreviewStore>,
    pub monitors: Arc<Monitors>,
    pub out_map: [u32; 2],
    pub mixdown: Mixdown,
    pub muted: bool,
    /// Told each program frame as it is shown (scopes).
    pub shown: Arc<dyn Fn(Arc<Picture>) + Send + Sync>,
}

pub struct Player {
    stop: Arc<Stop>,
    at: Arc<AtomicI64>,
    done: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
    pub what: What,
}

#[derive(Default)]
struct Stop {
    now: AtomicBool,
    lock: Mutex<()>,
    cv: Condvar,
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

impl Player {
    pub fn start(o: Order) -> Player {
        let (stop, at, done) = (Arc::<Stop>::default(), Arc::new(AtomicI64::new(o.from.0)), Arc::new(AtomicBool::new(false)));
        let what = o.what;
        let thread = {
            let (stop, at, done) = (stop.clone(), at.clone(), done.clone());
            std::thread::Builder::new().name("player".into()).spawn(move || {
                play(Arc::new(o), &stop, &at);
                done.store(true, Ordering::Release);
            })
        };
        if thread.is_err() {
            done.store(true, Ordering::Release);
        }
        Player { stop, at, done, thread: thread.ok(), what }
    }
    /// It came to the end by itself.
    pub fn ended(&self) -> bool {
        self.done.load(Ordering::Acquire)
    }
    pub fn at(&self) -> Tick {
        Tick(self.at.load(Ordering::Acquire))
    }
    pub fn stop(mut self) -> Tick {
        self.halt();
        self.at()
    }
    fn halt(&mut self) {
        self.stop.now.store(true, Ordering::Release);
        drop(lock(&self.stop.lock));
        self.stop.cv.notify_all();
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        self.halt();
    }
}

// ── the clock

/// When the sound card last asked for sound, and how much it had by then.
#[derive(Clone, Copy)]
struct Beat {
    frames: u64,
    asked: Instant,
    block: f64,
    delay: f64,
}

struct Sound {
    _stream: cpal::Stream,
    beat: Arc<Mutex<Option<Beat>>>,
    rate: f64,
}

struct Clock {
    begun: Instant,
    sound: Option<Sound>,
    /// Without sound: seconds already played when the wall clock took over.
    wall: Option<(Instant, f64)>,
}

impl Clock {
    /// Seconds of playing heard so far.
    fn now(&mut self) -> f64 {
        if let Some((t, s)) = self.wall {
            return s + t.elapsed().as_secs_f64();
        }
        let Some(sound) = &self.sound else {
            self.wall = Some((Instant::now(), 0.0));
            return 0.0;
        };
        let beat = *lock(&sound.beat);
        let (at, last) = match beat {
            Some(b) => (b.frames as f64 / sound.rate + b.asked.elapsed().as_secs_f64().min(b.block * 2.0) - b.delay, b.asked),
            None => (0.0, self.begun),
        };
        // a card that opened and then never asks (busy, unplugged): the picture goes on without it
        if last.elapsed() > Duration::from_secs(1) {
            self.wall = Some((Instant::now(), at.max(0.0)));
        }
        at.max(0.0)
    }
}

/// Peaks of what was mixed, by when it is heard.
type Levels = Arc<Mutex<VecDeque<(i64, Map<String, Value>)>>>;

fn open_sound(o: &Arc<Order>, levels: &Levels) -> Option<Sound> {
    if o.muted || !(0.5..=4.0).contains(&o.speed.abs()) {
        return None;
    }
    let dev = cpal::default_host().default_output_device()?;
    let conf = dev.default_output_config().ok()?;
    let (rate, channels, format) = (conf.sample_rate(), usize::from(conf.channels()), conf.sample_format());
    if rate == 0 || channels == 0 {
        return None;
    }
    let mut fill = ahead::spawn(mixer(o, rate, levels.clone())?, 0, rate, channels, Arc::new(AudioStats::default()));
    let beat: Arc<Mutex<Option<Beat>>> = Arc::default();
    let mut played = 0u64;
    let tell = beat.clone();
    let mut give = move |buf: &mut [f32], info: &cpal::OutputCallbackInfo| {
        let n = buf.len() / channels;
        let t = info.timestamp();
        let delay = t.playback.duration_since(t.callback).as_secs_f64().min(2.0);
        if let Ok(mut b) = tell.try_lock() {
            *b = Some(Beat { frames: played, asked: Instant::now(), block: n as f64 / f64::from(rate), delay });
        }
        fill(buf, channels);
        played += n as u64;
    };
    let failed = |e: cpal::Error| log::warn!("sound output: {e}");
    let mut cfg: cpal::StreamConfig = conf.into();
    // left alone, the sound server takes seconds of sound at once, and the clock with it
    cfg.buffer_size = cpal::BufferSize::Fixed(rate / 40);
    let mut tmp: Vec<f32> = vec![];
    let stream = match format {
        cpal::SampleFormat::F32 => dev.build_output_stream(cfg, give, failed, None),
        cpal::SampleFormat::I16 => dev.build_output_stream(
            cfg,
            move |b: &mut [i16], i: &cpal::OutputCallbackInfo| {
                tmp.resize(b.len(), 0.0);
                give(&mut tmp, i);
                b.iter_mut().zip(&tmp).for_each(|(o, s)| *o = (s.clamp(-1.0, 1.0) * 32767.0) as i16);
            },
            failed,
            None,
        ),
        cpal::SampleFormat::I32 => dev.build_output_stream(
            cfg,
            move |b: &mut [i32], i: &cpal::OutputCallbackInfo| {
                tmp.resize(b.len(), 0.0);
                give(&mut tmp, i);
                b.iter_mut().zip(&tmp).for_each(|(o, s)| *o = (f64::from(s.clamp(-1.0, 1.0)) * 2_147_483_647.0) as i32);
            },
            failed,
            None,
        ),
        _ => return None,
    }
    .ok()?;
    stream.play().ok()?;
    Some(Sound { _stream: stream, beat, rate: f64::from(rate) })
}

type Pull = Box<dyn FnMut(i64, usize) -> Vec<Vec<f32>> + Send>;

/// Fills blocks of device frames, counted from where playing began.
fn mixer(o: &Arc<Order>, device: u32, levels: Levels) -> Option<impl FnMut(i64, &mut [f32], usize) + Send + 'static> {
    let mix = |seq: ItemId| -> Option<(u32, Pull)> {
        let sr = o.project.sequence(seq)?.settings.sample_rate.max(1);
        let o = o.clone();
        let mut provider = o.media.provider(o.project.clone(), o.services.clone());
        let pull = move |start: i64, n: usize| {
            // the newest project: edits are heard while playing
            let project = newest(&o);
            if !Arc::ptr_eq(&project, &provider.project) {
                provider.project = project.clone();
            }
            o.previews.mix_layout(&project, seq, start, n, &provider, MixOutput { layout: Layout::Stereo, mixdown: o.mixdown }).channels
        };
        Some((sr, Box::new(pull) as Pull))
    };
    let (sr, mut pull): (u32, Pull) = match o.what {
        What::Program(seq) => mix(seq)?,
        What::Source { media, sequence: true } => mix(media)?,
        What::Source { media, .. } => {
            let item = o.project.item(media)?.as_media()?;
            if item.offline || !item.info.has_audio() {
                return None;
            }
            let channels = item.interpret.audio_channels.as_ref().and_then(|m| m.clips.first()).cloned().unwrap_or_default();
            let source = o.media.provider(o.project.clone(), o.services.clone()).source(media)?;
            let mixdown = o.mixdown;
            let pull = move |start: i64, n: usize| {
                let Ok(mut b) = source.audio(start, n, device) else { return vec![vec![0.0; n]; 2] };
                if !channels.is_empty() {
                    b.channels = channels.iter().filter_map(|c| b.channels.get(usize::from(*c)).cloned()).collect();
                }
                filmcraft_render::audio::to_layout(b, Layout::Stereo, mixdown).channels
            };
            (device, Box::new(pull) as Pull)
        }
    };
    let program = matches!(o.what, What::Program(_));
    let o = o.clone();
    let speed = o.speed.abs();
    let back = o.speed < 0.0;
    // device frames per second of the timeline
    let to = (f64::from(device) / speed).round().max(1.0) as u32;
    let at = |t: Tick| t.to_units_floor(i64::from(to));
    let (from, start, end) = (at(o.from), at(o.start), at(o.end));
    let mut re = StreamResampler::new(sr, to);
    let mut read = move |first: i64, n: usize| if sr == to { pull(first, n) } else { re.process(first, n, &mut pull) };
    Some(move |cursor: i64, buf: &mut [f32], ch: usize| {
        let n = buf.len() / ch.max(1);
        let mut both = [vec![0.0f32; n], vec![0.0f32; n]];
        let mut done = 0usize;
        while done < n {
            let on = cursor + done as i64;
            let (first, m) = if back {
                let hi = from - on;
                let m = (n - done).min(usize::try_from(hi - start).unwrap_or(0));
                (hi - m as i64, m)
            } else {
                let mut p = from + on;
                if o.looping && p >= end && end > start {
                    p = start + (p - end) % (end - start);
                }
                (p, (n - done).min(usize::try_from(end - p).unwrap_or(0)))
            };
            if m == 0 {
                break;
            }
            let got = read(first, m);
            for (c, out) in both.iter_mut().enumerate() {
                if let Some(src) = got.get(c).or(got.first()) {
                    for (i, s) in src.iter().take(m).enumerate() {
                        out[done + if back { m - 1 - i } else { i }] = *s;
                    }
                }
            }
            done += m;
        }
        let peak = |v: &[f32]| v.iter().fold(0f32, |a, b| a.max(b.abs()));
        let mut l = Map::new();
        l.insert("mix".into(), json!([peak(&both[0]), peak(&both[1])]));
        if program {
            for (id, p) in o.previews.live.take_meters() {
                l.insert(id.0.to_string(), json!(p));
            }
        }
        lock(&levels).push_back((cursor, l));
        filmcraft_engine::settings::map_output(&both[0], &both[1], buf, ch, o.out_map);
    })
}

fn newest(o: &Order) -> Arc<Project> {
    let has = |p: &Arc<Project>| match o.what {
        What::Program(s) => p.sequence(s).is_some(),
        What::Source { media, .. } => p.item(media).is_some(),
    };
    o.previews.live.project().filter(has).unwrap_or_else(|| o.project.clone())
}

// ── the picture

#[derive(Default)]
struct Ahead {
    /// The clock, in steps from where playing began.
    now: i64,
    claimed: i64,
    ready: BTreeMap<i64, Arc<Picture>>,
    /// How long a picture takes, in seconds.
    cost: f64,
}

/// Which moment step `k` shows; `None` past the end.
struct Steps {
    from: i64,
    start: i64,
    end: i64,
    stride: i64,
    looping: bool,
    rate: FrameRate,
}

impl Steps {
    fn frame(&self, k: i64) -> Option<i64> {
        let f = self.from + k * self.stride;
        if self.stride < 0 {
            return (f >= self.start).then_some(f);
        }
        if f < self.end {
            return Some(f);
        }
        (self.looping && self.end > self.start).then(|| self.start + (f - self.end) % (self.end - self.start))
    }
}

fn play(o: Arc<Order>, stop: &Arc<Stop>, at: &AtomicI64) {
    // fast playing shows every so many frames; how fast steps go by then
    let stride = o.speed.abs().round().max(1.0) as i64 * if o.speed < 0.0 { -1 } else { 1 };
    let per_second = o.rate.as_f64() * o.speed.abs() / stride.abs() as f64;
    let steps = Arc::new(Steps {
        from: o.rate.frame_at(o.from),
        start: o.rate.frame_at(o.start),
        end: o.rate.frame_at(o.end + Tick(o.rate.frame_duration().0 - 1)),
        stride,
        looping: o.looping,
        rate: o.rate,
    });
    let ahead = Arc::new((Mutex::new(Ahead { claimed: -1, ..Default::default() }), Condvar::new()));
    let over = Arc::new(AtomicBool::new(false));
    let drawers: Vec<_> = (0..DRAWERS)
        .filter_map(|n| {
            let (o, steps, ahead, over) = (o.clone(), steps.clone(), ahead.clone(), over.clone());
            std::thread::Builder::new().name(format!("draw-{n}")).stack_size(16 << 20).spawn(move || draw(&o, &steps, &ahead, &over, per_second)).ok()
        })
        .collect();
    // the first frame is there before the sound begins
    {
        let (m, cv) = &*ahead;
        let g = lock(m);
        drop(cv.wait_timeout_while(g, Duration::from_millis(400), |a| a.ready.is_empty() && !stop.now.load(Ordering::Acquire)));
    }
    let levels: Levels = Arc::default();
    let sound = open_sound(&o, &levels);
    let device = sound.as_ref().map_or(0.0, |s| s.rate);
    let mut clock = Clock { begun: Instant::now(), sound, wall: None };
    let key = if matches!(o.what, What::Program(_)) { "program" } else { "source" };
    let (mut told, mut metered) = (i64::MIN, Instant::now());
    while !stop.now.load(Ordering::Acquire) {
        let s = clock.now();
        let k = (s * per_second) as i64;
        let Some(frame) = steps.frame(k) else {
            // backwards it ends on the first frame, forwards after the last one
            at.store(if stride < 0 { o.start.0 } else { o.end.0 }, Ordering::Release);
            break;
        };
        let t = steps.rate.tick_of(frame);
        if k != told {
            told = k;
            at.store(t.0, Ordering::Release);
            let pic = {
                let mut a = lock(&ahead.0);
                a.now = k;
                let due = a.ready.range(..=k).next_back().map(|(n, _)| *n);
                let pic = due.and_then(|n| a.ready.remove(&n));
                a.ready = a.ready.split_off(&(k + 1));
                ahead.1.notify_all();
                pic
            };
            if let Some(p) = pic {
                voice::picture(key, &p);
                if key == "program" {
                    (o.shown)(p);
                }
            }
            let mut patch = json!({ "clock": { "t": t.0, "run": o.run, "playing": key, "speed": o.speed } });
            if metered.elapsed() > Duration::from_millis(30) {
                metered = Instant::now();
                patch["meters"] = heard(&levels, (s * device) as i64);
            }
            voice::state(&patch);
        }
        let next = ((k + 1) as f64 / per_second - s).clamp(0.0005, 0.05);
        let g = lock(&stop.lock);
        if !stop.now.load(Ordering::Acquire) {
            drop(stop.cv.wait_timeout(g, Duration::from_secs_f64(next)));
        }
    }
    over.store(true, Ordering::Release);
    drop(lock(&ahead.0));
    ahead.1.notify_all();
    drop(clock);
    for d in drawers {
        let _ = d.join();
    }
    voice::state(&json!({ "meters": {} }));
}

/// The loudest of each strip since the last time, up to what is heard now.
fn heard(levels: &Levels, now: i64) -> Value {
    let mut q = lock(levels);
    let mut out = Map::new();
    while q.front().is_some_and(|(c, _)| *c <= now) {
        let Some((_, l)) = q.pop_front() else { break };
        for (k, v) in l {
            match (out.get_mut(&k).and_then(Value::as_array_mut), v.as_array()) {
                (Some(a), Some(b)) => a.iter_mut().zip(b).for_each(|(a, b)| {
                    if b.as_f64() > a.as_f64() {
                        *a = b.clone();
                    }
                }),
                _ => {
                    out.insert(k, v);
                }
            }
        }
    }
    Value::Object(out)
}

fn draw(o: &Order, steps: &Steps, ahead: &(Mutex<Ahead>, Condvar), over: &AtomicBool, per_second: f64) {
    let mut gpu = None;
    loop {
        let k = {
            let mut a = lock(&ahead.0);
            loop {
                if over.load(Ordering::Acquire) {
                    return;
                }
                // behind: go on where the clock will be by the time the picture is done
                let late = if a.claimed <= a.now { (a.cost * per_second).ceil() as i64 } else { 0 };
                let k = (a.claimed + 1).max(if a.claimed < 0 { 0 } else { a.now + late });
                if k <= a.now + AHEAD && steps.frame(k).is_some() {
                    a.claimed = k;
                    break k;
                }
                a = ahead.1.wait_timeout(a, Duration::from_millis(100)).unwrap_or_else(|e| e.into_inner()).0;
            }
        };
        let Some(frame) = steps.frame(k) else { continue };
        let t = steps.rate.tick_of(frame);
        let begun = Instant::now();
        let project = newest(o);
        let provider = o.media.provider(project.clone(), o.services.clone());
        let pic = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| match o.what {
            What::Program(seq) => program_picture(&project, seq, t, &o.monitors, &provider, Some((&o.previews, &o.media)), &mut gpu),
            What::Source { media, .. } => source_picture(&project, media, t, &o.monitors, &provider),
        }));
        let mut a = lock(&ahead.0);
        let cost = begun.elapsed().as_secs_f64();
        a.cost = if a.cost == 0.0 { cost } else { a.cost * 0.8 + cost * 0.2 };
        if let Ok(Some(p)) = pic
            && k >= a.now
        {
            a.ready.insert(k, Arc::new(p));
            ahead.1.notify_all();
        }
    }
}
