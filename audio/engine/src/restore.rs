//! Audio restoration SoundCraft has none of: noise reduction from a captured print, a gain on part of
//! the spectrum, repair of a spot from what is around it, hum and click removal. Plain functions on
//! channels of samples; `edit.rs` puts what they return into the session.

use std::sync::Arc;

use rustfft::num_complex::Complex;
use rustfft::{Fft, FftPlanner};

use crate::spectrum::hann;

type Bin = Complex<f32>;

/// Overlapping windows, changed as spectra and put together again. Unchanged spectra give the samples back.
struct Frames {
    n: usize,
    hop: usize,
    window: Vec<f32>,
    there: Arc<dyn Fft<f32>>,
    back: Arc<dyn Fft<f32>>,
}

impl Frames {
    fn new(n: usize) -> Frames {
        let mut p = FftPlanner::new();
        Frames { n, hop: n / 4, window: hann(n), there: p.plan_fft_forward(n), back: p.plan_fft_inverse(n) }
    }
    fn count(&self, len: usize) -> usize {
        len.div_ceil(self.hop) + 3
    }
    /// Where the middle of window `f` is.
    fn middle(&self, f: usize) -> i64 {
        ((f + 1) * self.hop) as i64 - self.n as i64 / 2
    }
    fn read(&self, x: &[f32], f: usize, into: &mut [Bin]) {
        let from = self.middle(f) - self.n as i64 / 2;
        for (i, b) in into.iter_mut().enumerate() {
            let s = usize::try_from(from + i as i64).ok().and_then(|k| x.get(k)).copied().unwrap_or(0.0);
            *b = Bin::new(if s.is_finite() { s } else { 0.0 } * self.window[i], 0.0);
        }
        self.there.process(into);
    }
    /// `change` gets each window's bins up to half the rate.
    fn change(&self, x: &[f32], mut change: impl FnMut(usize, &mut [Bin])) -> Vec<f32> {
        let mut out = vec![0.0f32; x.len()];
        let mut buf = vec![Bin::default(); self.n];
        let half = self.n / 2;
        // the squares of overlapping Hann windows a quarter apart add up to 1.5
        let k = 1.0 / (1.5 * self.n as f32);
        for f in 0..self.count(x.len()) {
            self.read(x, f, &mut buf);
            change(f, &mut buf[..=half]);
            for i in 1..half {
                buf[self.n - i] = buf[i].conj();
            }
            buf[0].im = 0.0;
            buf[half].im = 0.0;
            self.back.process(&mut buf);
            let from = self.middle(f) - half as i64;
            for (i, b) in buf.iter().enumerate() {
                if let Some(o) = usize::try_from(from + i as i64).ok().and_then(|k| out.get_mut(k)) {
                    *o += b.re * self.window[i] * k;
                }
            }
        }
        out
    }
}

const NOISE: usize = 4096;

/// What a noise is made of: the mean power of each frequency, per channel.
#[derive(Clone, PartialEq)]
pub struct Print {
    pub rate: u32,
    pub power: Vec<Vec<f32>>,
}

impl Print {
    pub fn of(channels: &[Vec<f32>], rate: u32) -> Result<Print, String> {
        if channels.iter().map(Vec::len).max().unwrap_or(0) < NOISE {
            return Err("Select at least a tenth of a second of noise".into());
        }
        let f = Frames::new(NOISE);
        let power = channels
            .iter()
            .map(|x| {
                let (mut sum, mut buf, mut n) = (vec![0.0f32; NOISE / 2 + 1], vec![Bin::default(); NOISE], 0);
                // only windows that lie in it whole
                for k in 0..f.count(x.len()) {
                    let m = f.middle(k);
                    if m >= NOISE as i64 / 2 && m + NOISE as i64 / 2 <= x.len() as i64 {
                        f.read(x, k, &mut buf);
                        sum.iter_mut().zip(&buf).for_each(|(s, b)| *s += b.norm_sqr());
                        n += 1;
                    }
                }
                sum.iter_mut().for_each(|s| *s /= n.max(1) as f32);
                sum
            })
            .collect();
        Ok(Print { rate, power })
    }
}

pub struct Denoise {
    /// How much quieter the noise gets, dB.
    pub amount: f32,
    /// How far over the print still counts as noise, dB.
    pub sensitivity: f32,
    /// Neighboring frequencies that go along, in bins to each side.
    pub smoothing: usize,
    /// The noise itself, to hear what is taken away.
    pub noise_only: bool,
}

pub fn denoise(x: &[f32], print: &[f32], d: &Denoise) -> Vec<f32> {
    let f = Frames::new(NOISE);
    let (floor, over) = (10f32.powf(-d.amount / 20.0), 10f32.powf(d.sensitivity / 10.0));
    let bins = NOISE / 2 + 1;
    let (mut held, mut gain, mut smooth) = (vec![floor; bins], vec![0.0f32; bins], vec![0.0f32; bins]);
    let mut out = f.change(x, |_, b| {
        for (i, g) in gain.iter_mut().enumerate() {
            let (p, noise) = (b[i].norm_sqr(), print.get(i).copied().unwrap_or(0.0) * over);
            // spectral subtraction, squared so that it lets go of what is clearly louder
            let keep = if p > noise { (1.0 - noise / p).sqrt() } else { 0.0 };
            *g = floor + (1.0 - floor) * keep;
        }
        for i in 0..bins {
            let r = i.saturating_sub(d.smoothing)..(i + d.smoothing + 1).min(bins);
            let n = r.len() as f32;
            smooth[i] = gain[r].iter().sum::<f32>() / n;
        }
        for (i, h) in held.iter_mut().enumerate() {
            // opens at once, closes over a few windows: no musical noise, no cut attacks
            *h = if smooth[i] > *h { smooth[i] } else { *h * 0.7 + smooth[i] * 0.3 };
            b[i] *= *h;
        }
    });
    if d.noise_only {
        out.iter_mut().zip(x).for_each(|(o, x)| *o = x - *o);
    }
    out
}

/// A spot in time (samples) and frequency (Hz).
#[derive(Clone, Copy)]
pub struct Spot {
    pub from: i64,
    pub to: i64,
    pub low: f32,
    pub high: f32,
}

/// Windows short enough for the spot, long enough for its frequencies.
fn window_for(s: Spot) -> usize {
    ((s.to - s.from).max(1) as usize).next_power_of_two().clamp(512, 4096)
}

fn bins_of(s: Spot, n: usize, rate: f32) -> std::ops::RangeInclusive<usize> {
    let b = |hz: f32| (hz * n as f32 / rate).round().clamp(0.0, (n / 2) as f32) as usize;
    let (lo, hi) = (b(s.low), b(s.high));
    lo..=hi.max(lo)
}

/// How far window `m` belongs to the spot: whole inside, gone a quarter window outside.
fn share(s: Spot, m: i64, n: usize) -> f32 {
    let soft = (n / 4) as f32;
    let out = (s.from - m).max(m - s.to).max(0) as f32;
    (1.0 - out / soft).clamp(0.0, 1.0)
}

/// Louder or quieter there; `None`: gone.
pub fn spectral_gain(x: &[f32], rate: f32, s: Spot, db: Option<f32>) -> Vec<f32> {
    let f = Frames::new(window_for(s));
    let bins = bins_of(s, f.n, rate);
    let g = db.map_or(0.0, |d| 10f32.powf(d / 20.0));
    f.change(x, |k, b| {
        let w = share(s, f.middle(k), f.n);
        if w > 0.0 {
            b[bins.clone()].iter_mut().for_each(|b| *b *= 1.0 + (g - 1.0) * w);
        }
    })
}

/// Brings what sticks out there down to what is before and after it.
pub fn heal(x: &[f32], rate: f32, s: Spot) -> Vec<f32> {
    let f = Frames::new(window_for(s));
    let bins = bins_of(s, f.n, rate);
    let around = |side: i64| {
        let (mut sum, mut buf, mut n) = (vec![0.0f32; f.n / 2 + 1], vec![Bin::default(); f.n], 0);
        for k in 0..f.count(x.len()) {
            let m = f.middle(k);
            // windows that hold nothing of the spot
            let gap = if side < 0 { s.from - m } else { m - s.to } - f.n as i64 / 2;
            if (0..2 * f.n as i64).contains(&gap) && m >= 0 && m < x.len() as i64 {
                f.read(x, k, &mut buf);
                sum.iter_mut().zip(&buf).for_each(|(s, b)| *s += b.norm());
                n += 1;
            }
        }
        (n > 0).then(|| sum.into_iter().map(|s| s / n as f32).collect::<Vec<_>>())
    };
    let (before, after) = (around(-1), around(1));
    f.change(x, |k, b| {
        let m = f.middle(k);
        let w = share(s, m, f.n);
        if w <= 0.0 {
            return;
        }
        let t = ((m - s.from) as f32 / (s.to - s.from).max(1) as f32).clamp(0.0, 1.0);
        for i in bins.clone() {
            let want = match (&before, &after) {
                (Some(a), Some(c)) => a[i] + (c[i] - a[i]) * t,
                (Some(a), None) | (None, Some(a)) => a[i],
                _ => 0.0,
            };
            let is = b[i].norm();
            if is > want {
                b[i] *= 1.0 + (want / is - 1.0) * w;
            }
        }
    })
}

/// A dip of `depth` dB at the hum and each of its harmonics.
pub fn dehum(x: &[f32], rate: f32, base: f32, harmonics: usize, q: f32, depth: f32) -> Vec<f32> {
    let mut y: Vec<f64> = x.iter().map(|v| f64::from(*v)).collect();
    for h in 1..=harmonics {
        let hz = f64::from(base) * h as f64;
        if hz >= f64::from(rate) * 0.45 {
            break;
        }
        // the peaking equalizer of the Audio EQ Cookbook, as narrow in Hz at every harmonic
        let w = std::f64::consts::TAU * hz / f64::from(rate);
        let (a, alpha) = (10f64.powf(-f64::from(depth) / 40.0), w.sin() / (2.0 * f64::from(q) * h as f64));
        let alpha = alpha * a; // so that Q is the width of the dip at any depth
        let a0 = 1.0 + alpha / a;
        let (b0, b1, b2) = ((1.0 + alpha * a) / a0, -2.0 * w.cos() / a0, (1.0 - alpha * a) / a0);
        let (a1, a2) = (b1, (1.0 - alpha / a) / a0);
        let (mut z1, mut z2) = (0.0, 0.0);
        for v in &mut y {
            let i = *v;
            let o = b0 * i + z1;
            z1 = b1 * i - a1 * o + z2;
            z2 = b2 * i - a2 * o;
            *v = o;
        }
    }
    y.into_iter().map(|v| v as f32).collect()
}

/// Finds clicks no longer than `longest` samples and draws the wave through them. Returns how many.
pub fn declick(x: &[f32], sensitivity: f32, longest: usize) -> (Vec<f32>, usize) {
    let mut out = x.to_vec();
    if x.len() < 64 {
        return (out, 0);
    }
    // what a smooth wave has little of: how far each sample is from where its neighbors point
    let bend: Vec<f32> = (0..x.len()).map(|i| if i < 2 || i + 2 >= x.len() { 0.0 } else { (x[i] - (4.0 * (x[i - 1] + x[i + 1]) - x[i - 2] - x[i + 2]) / 6.0).abs() }).collect();
    let block = 512;
    let usual: Vec<f32> = bend
        .chunks(block)
        .map(|c| {
            let mut v = c.to_vec();
            let m = v.len() / 2;
            *v.select_nth_unstable_by(m, f32::total_cmp).1
        })
        .collect();
    // 0 … 100: from 60 times the usual to 6 times
    let times = 60.0 * 0.1f32.powf(sensitivity.clamp(0.0, 100.0) / 100.0);
    let hit = |i: usize| {
        let b = i / block;
        let near = usual[b].max(usual[b.saturating_sub(1)]).max(usual[(b + 1).min(usual.len() - 1)]);
        bend[i] > near * times + 1e-4
    };
    let (mut i, mut found) = (0, 0);
    while i < x.len() {
        if !hit(i) {
            i += 1;
            continue;
        }
        // hits close together are one click
        let (from, mut to) = (i, i);
        let mut k = i + 1;
        while k < x.len() && k <= to + 8 {
            if hit(k) {
                to = k;
            }
            k += 1;
        }
        i = to + 1;
        let (a, b) = (from.saturating_sub(3), (to + 3).min(x.len() - 1));
        if b - a > longest + 6 || a < 3 || b + 3 >= x.len() {
            continue;
        }
        found += 1;
        let (slope_a, slope_b) = ((x[a] - x[a - 2]) / 2.0, (x[b + 2] - x[b]) / 2.0);
        let n = (b - a) as f32;
        for (k, o) in out.iter_mut().enumerate().take(b).skip(a + 1) {
            let t = (k - a) as f32 / n;
            let (t2, t3) = (t * t, t * t * t);
            *o = (2.0 * t3 - 3.0 * t2 + 1.0) * x[a] + (t3 - 2.0 * t2 + t) * slope_a * n + (3.0 * t2 - 2.0 * t3) * x[b] + (t3 - t2) * slope_b * n;
        }
    }
    (out, found)
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: f32 = 48000.0;
    fn sine(hz: f32, amp: f32, n: usize) -> Vec<f32> {
        (0..n).map(|i| amp * (std::f32::consts::TAU * hz * i as f32 / RATE).sin()).collect()
    }
    fn noise(amp: f32, n: usize) -> Vec<f32> {
        let mut s = 1u32;
        (0..n)
            .map(|_| {
                s ^= s << 13;
                s ^= s >> 17;
                s ^= s << 5;
                amp * (s as f32 / u32::MAX as f32 * 2.0 - 1.0)
            })
            .collect()
    }
    fn rms(x: &[f32]) -> f32 {
        (x.iter().map(|v| v * v).sum::<f32>() / x.len() as f32).sqrt()
    }
    fn mixed(a: &[f32], b: &[f32]) -> Vec<f32> {
        a.iter().zip(b).map(|(a, b)| a + b).collect()
    }
    fn off(a: &[f32], b: &[f32]) -> f32 {
        a.iter().zip(b).fold(0.0, |m, (a, b)| m.max((a - b).abs()))
    }

    #[test]
    fn unchanged_spectra_give_the_samples_back() {
        let x = noise(0.8, 10_000);
        assert!(off(&Frames::new(1024).change(&x, |_, _| {}), &x) < 1e-4);
    }

    #[test]
    fn noise_goes_and_the_tone_stays() {
        let n = 96_000;
        let (hiss, tone) = (noise(0.02, n), sine(1000.0, 0.5, n));
        let print = Print::of(&[hiss.clone()], 48_000).unwrap();
        let d = Denoise { amount: 24.0, sensitivity: 6.0, smoothing: 3, noise_only: false };
        let quiet = denoise(&hiss, &print.power[0], &d);
        assert!(rms(&quiet[8000..88_000]) < rms(&hiss) * 0.12, "{} of {}", rms(&quiet), rms(&hiss));
        let y = denoise(&mixed(&hiss, &tone), &print.power[0], &d);
        assert!((rms(&y[8000..88_000]) / rms(&tone) - 1.0).abs() < 0.02);
        assert!(Print::of(&[vec![0.0; 100]], 48_000).is_err());
    }

    #[test]
    fn a_spot_goes_and_the_rest_stays() {
        let n = 48_000;
        let (low, high) = (sine(400.0, 0.4, n), sine(6000.0, 0.4, n));
        let x = mixed(&low, &high);
        let s = Spot { from: 16_000, to: 32_000, low: 5000.0, high: 7000.0 };
        let y = spectral_gain(&x, RATE, s, None);
        assert!(off(&y[20_000..28_000], &low[20_000..28_000]) < 0.01, "only the low tone is left there");
        assert!(off(&y[..8000], &x[..8000]) < 1e-3 && off(&y[40_000..], &x[40_000..]) < 1e-3);
    }

    #[test]
    fn heals_a_burst() {
        let n = 48_000;
        let tone = sine(300.0, 0.3, n);
        let mut x = tone.clone();
        x[24_000..25_000].iter_mut().zip(sine(3000.0, 0.5, 1000)).for_each(|(x, b)| *x += b);
        let y = heal(&x, RATE, Spot { from: 23_900, to: 25_100, low: 1500.0, high: 6000.0 });
        let left: Vec<f32> = y.iter().zip(&tone).map(|(a, b)| a - b).collect();
        assert!(rms(&left[24_000..25_000]) < 0.03, "{}", rms(&left[24_000..25_000]));
    }

    #[test]
    fn hum_goes() {
        let n = 96_000;
        let (hum, voice) = (mixed(&sine(50.0, 0.2, n), &sine(150.0, 0.1, n)), sine(1000.0, 0.3, n));
        let y = dehum(&mixed(&hum, &voice), RATE, 50.0, 8, 20.0, 40.0);
        let left: Vec<f32> = y.iter().zip(&voice).map(|(a, b)| a - b).collect();
        assert!(rms(&left[60_000..]) < rms(&hum) * 0.1, "{} of {}", rms(&left[60_000..]), rms(&hum));
    }

    #[test]
    fn clicks_go() {
        let tone = sine(440.0, 0.4, 48_000);
        let mut x = tone.clone();
        for at in [9000, 20_000, 33_000] {
            x[at] += 0.5;
            x[at + 1] -= 0.4;
        }
        let (y, n) = declick(&x, 50.0, 64);
        assert_eq!(n, 3);
        assert!(off(&y, &tone) < 0.02, "{}", off(&y, &tone));
        assert_eq!(declick(&tone, 50.0, 64).1, 0, "a clean tone has none");
    }
}
