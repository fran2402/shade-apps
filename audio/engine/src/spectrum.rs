//! The spectral display, tile by tile, and what the analysis panel shows.

use std::sync::Arc;

use rustfft::num_complex::Complex;
use rustfft::{Fft, FftPlanner};
use serde_json::{Value, json};
use shade_office_bridge::Picture;
use soundcraft_dsp::meter::LoudnessMeter;
use soundcraft_mix::{RangeRender, render_clips, source_frames, source_span};
use soundcraft_model::{Session, SourceAudio, TrackId};
use soundcraft_time::Range;

/// Columns of a tile.
pub const TILE: usize = 512;
/// The lowest frequency of the logarithmic scale.
const LOW: f32 = 20.0;

pub fn hann(n: usize) -> Vec<f32> {
    (0..n).map(|i| 0.5 - 0.5 * (std::f32::consts::TAU * i as f32 / n as f32).cos()).collect()
}

/// Colors from quiet to loud, as the window's theme has them.
pub struct Look {
    pub stops: Vec<[f32; 3]>,
    /// The decibels under full scale the darkest color stands for.
    pub floor: f32,
    pub log: bool,
    pub window: usize,
}

impl Look {
    fn color(&self, db: f32) -> [u8; 4] {
        let t = ((db + self.floor) / self.floor).clamp(0.0, 1.0) * (self.stops.len() - 1) as f32;
        let i = (t as usize).min(self.stops.len().saturating_sub(2));
        let (a, b, k) = (self.stops[i], self.stops[(i + 1).min(self.stops.len() - 1)], t - i as f32);
        let c = |n: usize| ((a[n] + (b[n] - a[n]) * k) * 255.0).round() as u8;
        [c(0), c(1), c(2), 255]
    }
}

struct Bins {
    fft: Arc<dyn Fft<f32>>,
    window: Vec<f32>,
    buf: Vec<Complex<f32>>,
    scratch: Vec<Complex<f32>>,
}

impl Bins {
    fn new(n: usize) -> Bins {
        let fft = FftPlanner::new().plan_fft_forward(n);
        let zero = Complex::new(0.0, 0.0);
        Bins { scratch: vec![zero; fft.get_inplace_scratch_len()], fft, window: hann(n), buf: vec![zero; n] }
    }
    /// The power of each frequency around `at`, 0 dB being a full-scale sine; larger of itself and what is in `into`.
    fn louder(&mut self, samples: &[f32], at: i64, into: &mut [f32]) {
        let n = self.window.len();
        let from = at - n as i64 / 2;
        for (i, b) in self.buf.iter_mut().enumerate() {
            let s = usize::try_from(from + i as i64).ok().and_then(|k| samples.get(k)).copied().unwrap_or(0.0);
            *b = Complex::new(if s.is_finite() { s } else { 0.0 } * self.window[i], 0.0);
        }
        self.fft.process_with_scratch(&mut self.buf, &mut self.scratch);
        let k = (4.0 / n as f32).powi(2);
        for (o, b) in into.iter_mut().zip(&self.buf) {
            *o = o.max(b.norm_sqr() * k);
        }
    }
}

/// Which bins each row stands for, the top one highest.
fn rows(h: usize, n: usize, rate: f32, log: bool) -> Vec<(f32, f32)> {
    let top = rate / 2.0;
    let hz = |y: f32| {
        let t = 1.0 - y / h as f32;
        if log { LOW * (top / LOW).powf(t) } else { top * t }
    };
    (0..h).map(|y| (hz(y as f32 + 1.0) * n as f32 / rate, hz(y as f32) * n as f32 / rate)).collect()
}

/// `TILE` columns, `step` samples apart, from `tile` times that on.
pub fn tile(audio: &SourceAudio, ch: usize, rate: f32, step: usize, tile: usize, h: usize, look: &Look) -> Option<Picture> {
    let n = look.window;
    let (from, all) = (tile * TILE * step, source_frames(audio));
    if from >= all || look.stops.len() < 2 {
        return None;
    }
    let mut bins = Bins::new(n);
    let rows = rows(h, n, rate, look.log);
    let mut rgba = vec![0u8; TILE * h * 4];
    // far out, only the samples that are looked at are read
    let near = step <= 4 * n;
    let lead = from.min(n);
    let span = if near { source_span(audio, from - lead, lead + TILE * step + n).ok()? } else { vec![] };
    let mut power = vec![0.0f32; n / 2 + 1];
    for x in 0..TILE {
        let at = from + x * step + step / 2;
        if at >= all {
            break;
        }
        power.fill(0.0);
        if near {
            bins.louder(span.get(ch)?, (at - from + lead) as i64, &mut power);
        } else {
            for k in 0..3 {
                let c = from + x * step + (2 * k + 1) * step / 6;
                let own = source_span(audio, c.saturating_sub(n / 2), n).ok()?;
                bins.louder(own.get(ch)?, (n / 2).min(c) as i64, &mut power);
            }
        }
        for (y, (lo, hi)) in rows.iter().enumerate() {
            let p = if hi - lo < 1.0 {
                // between two bins
                let m = ((lo + hi) / 2.0).max(0.0);
                let i = (m as usize).min(n / 2 - 1);
                power[i] + (power[i + 1] - power[i]) * (m - i as f32)
            } else {
                power[(*lo as usize).min(n / 2)..=(*hi as usize).min(n / 2)].iter().fold(0.0f32, |a, b| a.max(*b))
            };
            let i = (y * TILE + x) * 4;
            rgba[i..i + 4].copy_from_slice(&look.color(10.0 * p.max(1e-20).log10()));
        }
    }
    Some(Picture { w: TILE as u32, h: h as u32, rgba })
}

/// The points of the frequency curve, evenly spread over the octaves.
const POINTS: usize = 240;
const SPECTRUM: usize = 8192;

/// Loudness, levels and the spectrum of a track's clips (as they play, before its effects), or of the mix.
pub fn analyze(s: &Session, track: Option<TrackId>, r: Range, stop: &dyn Fn() -> bool) -> Option<Value> {
    let rate = s.sample_rate.as_f64() as f32;
    let mut sum = Sum::new(rate, SPECTRUM);
    match track {
        Some(t) => {
            let chunk = 1 << 18;
            let mut at = r.start;
            while at < r.end {
                if stop() {
                    return None;
                }
                let to = (at + chunk).min(r.end);
                let all = render_clips(s, t, Range::new(at, to));
                sum.add(&all, (to - at) as usize);
                at = to;
            }
        }
        None => {
            let mut render = RangeRender::new(s, None, r, 1024);
            while let Some((all, n)) = render.next_block(s) {
                if stop() {
                    return None;
                }
                sum.add(all, n);
            }
        }
    }
    Some(sum.done(r))
}

struct Sum {
    rate: f32,
    meter: Option<LoudnessMeter>,
    peak: Vec<f32>,
    square: Vec<f64>,
    mean: Vec<f64>,
    clipped: u64,
    frames: u64,
    bins: Bins,
    held: Vec<f32>,
    power: Vec<f64>,
    most: Vec<f32>,
    windows: u64,
}

impl Sum {
    fn new(rate: f32, n: usize) -> Sum {
        Sum { rate, meter: None, peak: vec![], square: vec![], mean: vec![], clipped: 0, frames: 0, bins: Bins::new(n), held: vec![], power: vec![0.0; n / 2 + 1], most: vec![0.0; n / 2 + 1], windows: 0 }
    }
    fn add(&mut self, all: &[Vec<f32>], n: usize) {
        if all.is_empty() || n == 0 {
            return;
        }
        let ch = all.len();
        self.peak.resize(ch, 0.0);
        self.square.resize(ch, 0.0);
        self.mean.resize(ch, 0.0);
        self.meter.get_or_insert_with(|| LoudnessMeter::new(self.rate, ch)).process(all, n);
        for (c, v) in all.iter().enumerate() {
            for x in v.iter().take(n) {
                self.peak[c] = self.peak[c].max(x.abs());
                self.square[c] += f64::from(*x) * f64::from(*x);
                self.mean[c] += f64::from(*x);
                self.clipped += u64::from(x.abs() >= 1.0);
            }
        }
        self.frames += n as u64;
        self.held.extend((0..n).map(|i| all.iter().map(|v| v.get(i).copied().unwrap_or(0.0)).sum::<f32>() / ch as f32));
        let size = self.bins.window.len();
        let mut from = 0;
        while from + size <= self.held.len() {
            self.window(from + size / 2);
            from += size / 2;
        }
        self.held.drain(..from);
    }
    fn window(&mut self, at: usize) {
        let mut one = vec![0.0; self.power.len()];
        self.bins.louder(&self.held, at as i64, &mut one);
        for ((sum, most), p) in self.power.iter_mut().zip(&mut self.most).zip(one) {
            *sum += f64::from(p);
            *most = most.max(p);
        }
        self.windows += 1;
    }
    fn done(mut self, r: Range) -> Value {
        // shorter than one window: what there is
        if self.windows == 0 && !self.held.is_empty() {
            self.window(self.held.len() / 2);
        }
        let n = self.frames.max(1) as f64;
        let db = |v: f64| if v > 1e-10 { json!((20.0 * v.log10() * 100.0).round() / 100.0) } else { Value::Null };
        let heard = |v: f32| if v.is_finite() && v > -120.0 { json!((v * 10.0).round() / 10.0) } else { Value::Null };
        let (top, size) = (self.rate / 2.0, self.bins.window.len() as f32);
        let hz = |t: f32| LOW * (top / LOW).powf(t);
        let curve = |of: &dyn Fn(usize) -> f64| -> Vec<Value> {
            (0..POINTS)
                .map(|i| {
                    let bin = |t: f32| hz(t) * size / self.rate;
                    let (lo, hi) = (bin((i as f32 - 0.5).max(0.0) / (POINTS - 1) as f32), bin(((i as f32 + 0.5) / (POINTS - 1) as f32).min(1.0)));
                    let last = self.power.len() - 1;
                    let p = if hi - lo < 1.0 {
                        let m = (lo + hi) / 2.0;
                        let i = (m as usize).min(last - 1);
                        of(i) + (of(i + 1) - of(i)) * f64::from(m - i as f32)
                    } else {
                        (lo as usize..=(hi as usize).min(last)).map(of).fold(0.0, f64::max)
                    };
                    json!((10.0 * p.max(1e-14).log10() * 10.0).round() / 10.0)
                })
                .collect()
        };
        let windows = self.windows.max(1) as f64;
        // where it is loudest, between the bins
        let k = (1..self.power.len() - 1).max_by(|a, b| self.power[*a].total_cmp(&self.power[*b])).unwrap_or(1);
        let l = |i: usize| self.power[i].max(1e-30).ln();
        let bend = l(k - 1) - 2.0 * l(k) + l(k + 1);
        let shift = if bend.abs() > 1e-9 { 0.5 * (l(k - 1) - l(k + 1)) / bend } else { 0.0 };
        let loudest = (k as f64 + shift.clamp(-0.5, 0.5)) * f64::from(self.rate) / f64::from(size);
        let m = self.meter.as_ref();
        json!({
            "start": r.start, "end": r.end, "low": LOW, "top": top,
            "peak": self.peak.iter().map(|p| db(f64::from(*p))).collect::<Vec<_>>(),
            "rms": self.square.iter().map(|s| db((s / n).sqrt())).collect::<Vec<_>>(),
            "dc": self.mean.iter().map(|s| json!((s / n * 1e5).round() / 1e3)).collect::<Vec<_>>(),
            "clipped": self.clipped,
            "truePeak": m.map_or(Value::Null, |m| heard(m.true_peak_db())),
            "integrated": m.map_or(Value::Null, |m| heard(m.integrated_lufs())),
            "momentary": m.map_or(Value::Null, |m| heard(m.max_momentary_lufs())),
            "loudest": if self.power[k] > 1e-12 { json!(loudest.round()) } else { Value::Null },
            "mean": curve(&|i| self.power[i] / windows),
            "most": curve(&|i| f64::from(self.most[i])),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use craft_audio::AudioBuffer;

    fn sine(hz: f32, amp: f32, n: usize) -> Vec<f32> {
        (0..n).map(|i| amp * (std::f64::consts::TAU * f64::from(hz) * i as f64 / 48000.0).sin() as f32).collect()
    }

    #[test]
    fn a_tone_is_a_line_at_its_height() {
        let a = SourceAudio::new(AudioBuffer { sample_rate: 48000, channels: vec![sine(12000.0, 1.0, 96000)] });
        let look = Look { stops: vec![[0.0; 3], [1.0; 3]], floor: 100.0, log: false, window: 2048 };
        let p = tile(&a, 0, 48000.0, 64, 0, 200, &look).unwrap();
        let level = |x: usize, y: usize| p.rgba[(y * TILE + x) * 4];
        assert!(level(200, 100) > 245, "full scale is the brightest: {}", level(200, 100));
        assert!(level(200, 20) < 30 && level(200, 180) < 30);
        assert!(tile(&a, 0, 48000.0, 64, 40, 200, &look).is_none(), "past the end");
    }

    #[test]
    fn measures_a_tone() {
        let mut s = Sum::new(48000.0, SPECTRUM);
        let v = sine(1000.0, 0.5, 48000 * 3);
        s.add(&[v.clone(), v], 48000 * 3);
        let a = s.done(Range::new(0, 48000 * 3));
        assert!((a["peak"][0].as_f64().unwrap() + 6.02).abs() < 0.05, "{a}");
        assert!((a["rms"][1].as_f64().unwrap() + 9.03).abs() < 0.05);
        assert!((a["loudest"].as_f64().unwrap() - 1000.0).abs() < 3.0);
        // a 1 kHz stereo sine at -6 dBFS peak reads about -6 LUFS (BS.1770)
        assert!((a["integrated"].as_f64().unwrap() + 6.0).abs() < 0.3, "{}", a["integrated"]);
    }
}
