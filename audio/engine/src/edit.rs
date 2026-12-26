//! Edits of our own on SoundCraft's session, for what it has no command for. Each is one step back.

use std::sync::Arc;

use craft_audio::AudioBuffer;
use soundcraft_engine::Engine;
use soundcraft_mix::{source_frames, source_span};
use soundcraft_model::{ClipContent, ClipId, FileFormat, Session, TrackId, TrackKind};
use soundcraft_time::Range;

/// Runs `f` on the session as one step; a mistake leaves it as it was.
pub fn step<T>(e: &mut Engine, label: &str, f: impl FnOnce(&mut Session) -> Result<T, String>) -> Result<T, String> {
    let before = e.session_arc();
    let mut s = Session::clone(&before);
    let r = f(&mut s)?;
    *e.session_mut() = s;
    e.push_undo(label, before);
    Ok(r)
}

/// The audio tracks an edit is for: those named, those selected, or the only one there is.
pub fn tracks(s: &Session, named: &[u64]) -> Vec<TrackId> {
    let audio = |id: &TrackId| s.track(*id).is_some_and(|t| t.kind == TrackKind::Audio);
    let named: Vec<TrackId> = named.iter().map(|n| TrackId(*n)).filter(audio).collect();
    if !named.is_empty() {
        return named;
    }
    let picked: Vec<TrackId> = s.edit.selected_tracks.iter().copied().filter(audio).collect();
    if !picked.is_empty() {
        return picked;
    }
    let all: Vec<TrackId> = s.tracks.iter().map(|t| t.id).filter(audio).collect();
    if all.len() == 1 { all } else { vec![] }
}

/// The samples of clips in `r` on `tracks`, as they are in their files, one after another.
pub fn samples(s: &Session, tracks: &[TrackId], r: Range) -> Result<Vec<Vec<f32>>, String> {
    let mut out: Vec<Vec<f32>> = vec![];
    for t in tracks {
        for c in s.track(*t).map(|t| t.clips()).unwrap_or_default() {
            let Some(cut) = c.range().intersect(&r).filter(|r| !r.is_empty()) else { continue };
            let Some(audio) = c.source().and_then(|i| s.pool.get(i)) else { continue };
            let from = c.source_offset() + ((cut.start - c.start) as f64 / c.stretch) as i64;
            let got = source_span(audio, from.max(0) as usize, (cut.len() as f64 / c.stretch) as usize)?;
            if out.len() < got.len() {
                let n = out.first().map_or(0, Vec::len);
                out.resize(got.len(), vec![0.0; n]);
            }
            let n = got.first().map_or(0, Vec::len);
            for (ch, o) in out.iter_mut().enumerate() {
                match got.get(ch) {
                    Some(g) => o.extend(g),
                    None => o.extend(std::iter::repeat_n(0.0, n)),
                }
            }
        }
    }
    Ok(out)
}

/// The most samples one restoration takes in at once, all channels together (half an hour in stereo at 96 kHz).
const MOST: usize = 360_000_000;

/// Runs each clip's samples in `r` through `f`, which gets a channel, its number, and where in it `r` begins:
/// some of what is before and after comes along, so that no edge is heard. The clips are cut where `r` ends.
pub fn restore(e: &mut Engine, label: &str, tracks: &[TrackId], r: Range, mut f: impl FnMut(&[f32], usize, usize) -> Vec<f32>) -> Result<usize, String> {
    const AROUND: usize = 16384;
    step(e, label, |s| {
        let mut budget = MOST;
        let mut done = 0;
        for &t in tracks {
            if soundcraft_engine::edit::holds_locked(s, t, r) {
                return Err("The selection contains a locked clip".into());
            }
            soundcraft_engine::edit::separate_at(s, t, r.start);
            soundcraft_engine::edit::separate_at(s, t, r.end);
            let clips: Vec<ClipId> = s.track(t).map(|t| t.clips().iter().filter(|c| c.is_audio() && c.start >= r.start && c.end() <= r.end).map(|c| c.id).collect()).unwrap_or_default();
            for id in clips {
                let Some(c) = s.find_clip(id).map(|(_, c)| c.clone()) else { continue };
                if (c.stretch - 1.0).abs() > 1e-9 {
                    return Err(format!("Render the time stretch of “{}” first", c.name));
                }
                let audio = c.source().and_then(|i| s.pool.get(i)).cloned().ok_or_else(|| format!("The audio file of “{}” is missing", c.name))?;
                let len = usize::try_from(c.length).unwrap_or(0);
                let from = usize::try_from(c.source_offset()).unwrap_or(0);
                budget = budget.checked_sub(len.saturating_mul(usize::from(audio.buffer.num_channels().max(1)))).ok_or("The selection is too long. Process it in parts")?;
                let lead = from.min(AROUND);
                let raw = source_span(&audio, from - lead, lead + len + AROUND)?;
                if source_frames(&audio) < from {
                    continue;
                }
                let channels: Vec<Vec<f32>> = raw
                    .iter()
                    .enumerate()
                    .map(|(ch, x)| {
                        let y = f(x, ch, lead);
                        let mut own: Vec<f32> = y.into_iter().skip(lead).take(len).collect();
                        own.resize(len, 0.0);
                        // a clip's end that isn't the sound's runs over from what was there
                        let soft = 128.min(len / 2);
                        for i in 0..soft {
                            let k = i as f32 / soft as f32;
                            let was = |i: usize| x.get(lead + i).copied().unwrap_or(0.0);
                            if c.start == r.start {
                                own[i] = was(i) + (own[i] - was(i)) * k;
                            }
                            if c.end() == r.end {
                                let j = len - 1 - i;
                                own[j] = was(j) + (own[j] - was(j)) * k;
                            }
                        }
                        own
                    })
                    .collect();
                let rate = s.sample_rate.hz();
                let source = soundcraft_engine::io::add_source(s, &c.name, AudioBuffer { sample_rate: rate, channels }, None, FileFormat::Wav);
                if let Some(c) = s.find_clip_mut(id) {
                    c.content = ClipContent::Audio { source, offset: 0 };
                }
                done += 1;
            }
        }
        if done == 0 {
            return Err("There is no audio in the selection".into());
        }
        Ok(done)
    })
}

/// A gesture that changes the session many times and is one step back.
#[derive(Default)]
pub struct Hold(Option<(String, Arc<Session>)>);

impl Hold {
    pub fn change(&mut self, e: &mut Engine, label: &str, key: &str, last: bool, f: impl FnOnce(&mut Session) -> Result<(), String>) -> Result<(), String> {
        if self.0.as_ref().is_none_or(|(k, _)| k != key) {
            self.0 = Some((key.to_string(), e.session_arc()));
        }
        let r = f(e.session_mut());
        if last && let Some((_, before)) = self.0.take() {
            e.push_undo(label, before);
        }
        r
    }
}
