//! Waveforms as numbers, in pictures: a pixel is two little-endian 16-bit numbers, the lowest and the
//! highest sample of a block. The window draws them at any zoom (wave.cpp).

use soundcraft_mix::{OVERVIEW_FRAMES, source_frames, source_span, streamed};
use soundcraft_model::SourceAudio;

use shade_office_bridge::Picture;

/// Pairs in a row of the picture, and the most in one fine tile.
pub const ROW: usize = 1024;
pub const TILE: usize = 8192;

/// A whole channel, `OVERVIEW_FRAMES` (256) samples a pair.
pub fn whole(audio: &SourceAudio, ch: usize) -> Option<Picture> {
    let pairs: Vec<(f32, f32)> = match streamed(audio) {
        Some(s) => s.overview().get(ch)?.clone(),
        None => {
            let (samples, peaks) = (audio.channel(ch)?, audio.peaks.get(ch)?);
            (0..samples.len().div_ceil(OVERVIEW_FRAMES)).map(|i| peaks.minmax(samples, i * OVERVIEW_FRAMES, ((i + 1) * OVERVIEW_FRAMES).min(samples.len()))).collect()
        }
    };
    Some(picture(&pairs))
}

/// `TILE` blocks of `block` samples of a channel, from `tile` times that on.
pub fn fine(audio: &SourceAudio, ch: usize, block: usize, tile: usize) -> Option<Picture> {
    let from = tile * TILE * block;
    if from >= source_frames(audio) {
        return None;
    }
    let all = source_span(audio, from, TILE * block).ok()?;
    let pairs: Vec<(f32, f32)> = all.get(ch)?.chunks(block).map(|c| c.iter().fold((f32::MAX, f32::MIN), |(l, h), v| (l.min(*v), h.max(*v)))).collect();
    Some(picture(&pairs))
}

/// `pairs`, filled up with silence to whole rows.
pub fn picture(pairs: &[(f32, f32)]) -> Picture {
    let rows = pairs.len().div_ceil(ROW).max(1);
    let mut rgba = vec![0u8; rows * ROW * 4];
    let n = |v: f32| ((v.clamp(-1.0, 1.0) * 32767.0) as i16).to_le_bytes();
    for (p, (lo, hi)) in rgba.chunks_exact_mut(4).zip(pairs) {
        p[..2].copy_from_slice(&n(*lo));
        p[2..].copy_from_slice(&n(*hi));
    }
    Picture { w: ROW as u32, h: rows as u32, rgba }
}
