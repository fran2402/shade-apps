//! Everything that is drawn: the monitors, frames along the timeline, waveforms and scopes.

use std::collections::{BTreeMap, HashMap};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex, RwLock};

use filmcraft_engine::MediaPool;
use filmcraft_engine::media_pool::PoolProvider;
use filmcraft_engine::previews::PreviewStore;
use filmcraft_gpu::ExportRenderer;
use filmcraft_media::FrameRequest;
use filmcraft_project::{ClipId, ItemId, ItemKind, Project};
use filmcraft_render::{Image, RenderOptions, SourceProvider};
use filmcraft_scopes::{self as scopes, ParadeType, ScopeKind, Signal, WaveformType, paint};
use filmcraft_time::Tick;
use shade_office_bridge::Picture;

/// How the monitors are looked at.
pub struct Monitors {
    /// Pixels there are for a picture, by monitor.
    sizes: RwLock<BTreeMap<String, (u32, u32)>>,
    /// Share of those pixels that is drawn, in percent.
    pub quality: AtomicU32,
    pub effects: AtomicBool,
    /// Draw with the graphics card where it can.
    pub gpu: AtomicBool,
}

impl Default for Monitors {
    fn default() -> Self {
        Self { sizes: RwLock::default(), quality: AtomicU32::new(100), effects: AtomicBool::new(true), gpu: AtomicBool::new(std::env::var_os("SHADE_FILM_CPU").is_none()) }
    }
}

impl Monitors {
    pub fn size(&self, key: &str) -> (u32, u32) {
        self.sizes.read().unwrap_or_else(|e| e.into_inner()).get(key).copied().unwrap_or((960, 540))
    }
    pub fn resize(&self, key: &str, w: u32, h: u32) {
        self.sizes.write().unwrap_or_else(|e| e.into_inner()).insert(key.into(), (w, h));
    }
    fn scale(&self, key: &str, w: u32, h: u32) -> f32 {
        let (bw, bh) = self.size(key);
        let fit = (bw.max(16) as f32 / w.max(1) as f32).min(bh.max(16) as f32 / h.max(1) as f32).min(1.0);
        (fit * self.quality.load(Ordering::Relaxed).clamp(10, 100) as f32 / 100.0).clamp(0.02, 1.0)
    }
    pub fn options(&self, scale: f32) -> RenderOptions {
        RenderOptions { scale, captions: true, effects: self.effects.load(Ordering::Relaxed), ..Default::default() }
    }
}

fn plain(w: usize, h: usize, rgba: Vec<u8>) -> Picture {
    Picture { w: w as u32, h: h as u32, rgba }
}

fn over(i: &Image) -> Picture {
    plain(i.w, i.h, i.over_black_with_alpha_rgba8())
}

/// A renderer of its own per thread, made when first needed; `None` inside: there is no usable card.
pub type Gpu = Option<Option<ExportRenderer>>;

pub fn program_picture(
    project: &Arc<Project>,
    seq: ItemId,
    t: Tick,
    monitors: &Monitors,
    provider: &PoolProvider,
    rendered: Option<(&PreviewStore, &Arc<MediaPool>)>,
    gpu: &mut Gpu,
) -> Option<Picture> {
    let q = project.sequence(seq)?;
    let scale = monitors.scale("program", q.settings.width, q.settings.height);
    // a stretch that was rendered ahead of time
    if let Some((previews, pool)) = rendered
        && let Some(f) = previews.frame(pool, project, seq, q.settings.frame_rate.frame_at(t), scale)
        && let Some(px) = f.to_opaque_srgb8(1)
    {
        return Some(plain(f.width as usize, f.height as usize, px));
    }
    let opts = monitors.options(scale);
    if monitors.gpu.load(Ordering::Relaxed)
        && let Some(r) = gpu.get_or_insert_with(ExportRenderer::new)
        && let Some((w, h, px)) = r.render_rgba8(project, seq, t, opts, provider)
    {
        return Some(plain(w, h, px));
    }
    let (w, h, px) = filmcraft_render::try_monitor_rgba8(project, seq, t, opts, provider)?;
    Some(plain(w, h, px))
}

pub fn source_picture(project: &Project, item: ItemId, t: Tick, monitors: &Monitors, provider: &dyn SourceProvider) -> Option<Picture> {
    let (w, h) = size_of(project, item)?;
    filmcraft_render::render_item(project, item, t, monitors.scale("source", w, h), provider).map(|i| over(&i))
}

pub fn size_of(project: &Project, item: ItemId) -> Option<(u32, u32)> {
    match &project.item(item)?.kind {
        ItemKind::Media(m) => m.info.video.as_ref().map(|v| (v.width, v.height)),
        ItemKind::Sequence(q) => Some((q.settings.width, q.settings.height)),
        ItemKind::Subclip { parent, .. } => size_of(project, *parent),
        ItemKind::AdjustmentLayer { width, height, .. } | ItemKind::Graphic { width, height, .. } => Some((*width, *height)),
        ItemKind::Script(_) => None,
    }
}

/// A small frame of a project item, `h` pixels high at most.
/// Of cameras lying side by side in a sequence, `angle` says which.
pub fn thumb(project: &Project, item: ItemId, angle: Option<usize>, t: Tick, h: u32, provider: &dyn SourceProvider) -> Option<Picture> {
    let (_, full) = size_of(project, item)?;
    let scale = (h as f32 / full.max(1) as f32).clamp(0.01, 1.0);
    // the subclip's media is what has frames
    let item = match &project.item(item)?.kind {
        ItemKind::Subclip { parent, .. } => *parent,
        _ => item,
    };
    if let Some(ItemKind::Sequence(_)) = project.item(item).map(|i| &i.kind) {
        return match angle {
            Some(n) => filmcraft_render::multicam::render_angle_thumbnail(project, item, n, t, scale, provider),
            None => filmcraft_render::render_item(project, item, t, scale, provider),
        }
        .map(|i| over(&i));
    }
    let f = provider.source(item)?.video_frame(FrameRequest { time: t, scale }).ok()?;
    let n = ((f.height as f32 / h.max(1) as f32).floor() as usize).max(1);
    let small = if n > 1 { f.box_decimated(n) } else { None };
    let f = small.as_ref().unwrap_or(&f);
    if let Some(px) = f.to_opaque_srgb8(1) {
        return Some(plain(f.width as usize, f.height as usize, px));
    }
    let mut px = f.to_rgba8();
    for p in px.as_chunks_mut::<4>().0 {
        let a = u16::from(p[3]);
        p.iter_mut().take(3).for_each(|c| *c = (u16::from(*c) * a / 255) as u8);
    }
    Some(plain(f.width as usize, f.height as usize, px))
}

/// The film at any moment, `h` pixels high.
pub fn frame(project: &Project, seq: ItemId, t: Tick, h: u32, provider: &dyn SourceProvider) -> Option<Picture> {
    let scale = (h as f32 / project.sequence(seq)?.settings.height.max(1) as f32).clamp(0.01, 1.0);
    let (w, h, px) = filmcraft_render::try_monitor_rgba8(project, seq, t, RenderOptions { scale, captions: true, ..Default::default() }, provider)?;
    Some(plain(w, h, px))
}

/// One clip of a sequence alone, as it looks at `t` (titles, adjustment layers have no media).
pub fn clip_alone(project: &Project, seq: ItemId, clip: ClipId, t: Tick, h: u32, provider: &dyn SourceProvider) -> Option<Picture> {
    let mut p = project.clone();
    let q = p.sequence_mut(seq)?;
    for tr in &mut q.video_tracks {
        tr.items.retain(|i| i.id == clip);
        tr.transitions.clear();
        tr.enabled = true;
    }
    q.caption_tracks.clear();
    let scale = (h as f32 / q.settings.height.max(1) as f32).clamp(0.01, 1.0);
    let (w, h, px) = filmcraft_render::try_monitor_rgba8(&p, seq, t, RenderOptions { scale, ..Default::default() }, provider)?;
    Some(plain(w, h, px))
}

// ── waveforms

/// Peaks there are per second of sound.
pub const PEAKS: f64 = 187.5;
const PEAK_ROW: usize = 4096;
/// Six hours.
const MOST_PEAKS: usize = 4 << 20;

/// The lowest and highest sample of each 1/187.5 s as two 16-bit numbers per pixel, read by the
/// window's Wave item, which draws them at any zoom.
pub fn peaks(project: &Project, item: ItemId, stream: usize, provider: &dyn SourceProvider) -> Option<Picture> {
    let sequence = project.sequence(item);
    let source = if sequence.is_none() { Some(provider.source(item)?) } else { None };
    let dur = project.item(item)?.duration().seconds();
    let total = ((dur * PEAKS).ceil() as usize).clamp(1, MOST_PEAKS);
    let sr = match (&source, sequence) {
        (Some(s), _) => s.info().audio_streams.get(stream)?.sample_rate.max(1),
        (_, Some(q)) => q.settings.sample_rate.max(1),
        _ => return None,
    };
    let edge = |k: usize| (k as f64 * f64::from(sr) / PEAKS) as i64;
    let rows = total.div_ceil(PEAK_ROW);
    let mut rgba = vec![0u8; rows * PEAK_ROW * 4];
    const STEP: usize = 512;
    for first in (0..total).step_by(STEP) {
        let last = (first + STEP).min(total);
        let (a, b) = (edge(first), edge(last));
        let n = usize::try_from(b - a).ok()?;
        let buf = match (&source, sequence) {
            (Some(s), _) => match s.audio_stream(stream, a, n, sr) {
                Ok(b) => b,
                Err(_) if first > 0 => break,
                Err(_) => return None,
            },
            (_, Some(q)) => filmcraft_render::audio::mix_sequence(project, q, a, n, provider),
            _ => return None,
        };
        for k in first..last {
            let (from, to) = ((edge(k) - a) as usize, (edge(k + 1) - a) as usize);
            let (mut lo, mut hi) = (0f32, 0f32);
            for c in &buf.channels {
                for s in c.get(from..to.min(c.len())).unwrap_or_default() {
                    lo = lo.min(*s);
                    hi = hi.max(*s);
                }
            }
            let q = |v: f32| ((v.clamp(-1.0, 1.0) * 32767.0) as i16).to_le_bytes();
            if let Some(p) = rgba.get_mut(k * 4..k * 4 + 4) {
                p[..2].copy_from_slice(&q(lo));
                p[2..].copy_from_slice(&q(hi));
            }
        }
    }
    Some(plain(PEAK_ROW, rows, rgba))
}

// ── scopes

/// Red, green and blue where the window doesn't say.
pub const INKS: [[f32; 3]; 3] = [[1.0, 0.32, 0.28], [0.3, 0.92, 0.42], [0.36, 0.52, 1.0]];

pub fn scope(kind: &str, [r, g, b]: [[f32; 3]; 3], p: &Picture) -> Option<Picture> {
    let s = Signal::from_rgba8(p.w as usize, p.h as usize, &p.rgba);
    let par = scopes::Params::default();
    let (w, h, px) = match kind {
        "vectorscope" => paint::vectorscope(&scopes::vectorscope_yuv(&s, &par), [1.0; 3], 1.3, true),
        "histogram" => return Some(histogram(&scopes::histogram(&s, &par), [r, g, b])),
        "luma" => {
            let scopes::Computed::Waveform(f) = scopes::compute(ScopeKind::Waveform, &s, &par, WaveformType::Luma, ParadeType::Rgb) else { return None };
            paint::grids(&f.traces.iter().map(|t| (t, [0.86, 0.88, 0.9])).collect::<Vec<_>>(), paint::waveform_reference(f.per_column), 1.3)
        }
        "waveform" => {
            let f = scopes::waveform(&s, WaveformType::Rgb, &par);
            paint::grids(&f.traces.iter().zip([r, g, b]).collect::<Vec<_>>(), paint::waveform_reference(f.per_column), 1.3)
        }
        "parade" => {
            let f = scopes::parade(&s, ParadeType::Rgb, &par);
            let one: Vec<_> = f.traces.iter().zip([r, g, b]).map(|(t, c)| paint::grids(&[(t, c)], paint::waveform_reference(f.per_column), 1.3)).collect();
            beside(&one)
        }
        _ => return None,
    };
    Some(plain(w, h, px))
}

/// Pictures of one height next to each other, with a little air between.
fn beside(p: &[(usize, usize, Vec<u8>)]) -> (usize, usize, Vec<u8>) {
    let gap = 8;
    let h = p.iter().map(|x| x.1).min().unwrap_or(0);
    let w = p.iter().map(|x| x.0 + gap).sum::<usize>().saturating_sub(gap);
    let mut out = vec![0u8; w * h * 4];
    let mut left = 0;
    for (pw, _, px) in p {
        for y in 0..h {
            out[(y * w + left) * 4..][..pw * 4].copy_from_slice(&px[y * pw * 4..][..pw * 4]);
        }
        left += pw + gap;
    }
    (w, h, out)
}

fn histogram(h: &scopes::Histogram, colors: [[f32; 3]; 3]) -> Picture {
    let (w, tall) = (512usize, 160usize);
    // one flat color must not flatten the rest
    let mut all: Vec<u32> = h.r.iter().chain(&h.g).chain(&h.b).copied().collect();
    all.sort_unstable();
    let top = f64::from(all.get(all.len() * 99 / 100).copied().unwrap_or(1).max(1)).sqrt() * 1.1;
    let mut rgba = vec![0u8; w * tall * 4];
    let at = |v: &[u32], x: usize| {
        let f = x as f64 / (w - 1) as f64 * 255.0;
        let i = f as usize;
        let (a, b) = (f64::from(v[i]).sqrt(), f64::from(v[(i + 1).min(255)]).sqrt());
        ((a + (b - a) * f.fract()) / top).min(1.0) * tall as f64
    };
    for x in 0..w {
        let hs = [at(&h.r, x), at(&h.g, x), at(&h.b, x)];
        for y in 0..tall {
            let up = (tall - y) as f64;
            let (mut c, mut a) = ([0f32; 3], 0f32);
            for (k, col) in colors.iter().enumerate() {
                let cover = (hs[k] - up + 1.0).clamp(0.0, 1.0) as f32;
                if cover > 0.0 {
                    let i = if (hs[k] - up).abs() < 1.6 { 0.95 } else { 0.5 } * cover;
                    (0..3).for_each(|n| c[n] += col[n] * i);
                    a = a.max(i);
                }
            }
            let o = &mut rgba[(y * w + x) * 4..][..4];
            (0..3).for_each(|n| o[n] = (c[n].min(a.max(c[n]).min(1.0)) * 255.0) as u8);
            o[3] = (c.iter().fold(a, |m, v| m.max(*v)).min(1.0) * 255.0) as u8;
        }
    }
    plain(w, tall, rgba)
}

// ── small pictures kept, so that scrolling back shows them at once

#[derive(Clone, Default)]
pub struct Cache(Arc<Mutex<(u64, HashMap<u64, (u64, Arc<Picture>)>, usize)>>);

const MOST_BYTES: usize = 160 << 20;

impl Cache {
    pub fn get(&self, stamp: u64) -> Option<Arc<Picture>> {
        let mut g = self.0.lock().unwrap_or_else(|e| e.into_inner());
        g.0 += 1;
        let now = g.0;
        g.1.get_mut(&stamp).map(|e| {
            e.0 = now;
            e.1.clone()
        })
    }
    pub fn put(&self, stamp: u64, p: Arc<Picture>) {
        let mut g = self.0.lock().unwrap_or_else(|e| e.into_inner());
        g.0 += 1;
        let now = g.0;
        g.2 += p.rgba.len();
        if let Some((_, old)) = g.1.insert(stamp, (now, p)) {
            g.2 -= old.rgba.len();
        }
        while g.2 > MOST_BYTES && g.1.len() > 1 {
            let Some(k) = g.1.iter().min_by_key(|(_, e)| e.0).map(|(k, _)| *k) else { break };
            if let Some((_, old)) = g.1.remove(&k) {
                g.2 -= old.rgba.len();
            }
        }
    }
}
