//! What a command would make of the picture, without doing it: a session of its own runs it on the
//! project as it is and draws the outcome. Effects, looks, presets and titles show themselves this way
//! on the clip that is picked, transitions between two scenes of FilmCraft's demo footage.

use std::sync::{Arc, OnceLock};

use filmcraft_engine::{MediaPool, Services, Session};
use filmcraft_project::{ClipId, ItemId, ParamKind, Project};
use filmcraft_time::Tick;
use serde_json::{Value, json};
use shade_office_bridge::Picture;

use crate::pictures::clip_alone;

pub struct Sample {
    pub project: Arc<Project>,
    pub media: Arc<MediaPool>,
    pub services: Arc<dyn Services>,
    pub seq: Option<ItemId>,
    /// The clip it is tried on.
    pub clip: Option<ClipId>,
    pub at: Tick,
    pub run: String,
    pub params: Value,
}

struct Stage {
    project: Arc<Project>,
    media: Arc<MediaPool>,
    seq: ItemId,
    clips: [ClipId; 2],
    cut: Tick,
}

/// Two scenes with a cut between them.
fn stage() -> Option<&'static Stage> {
    static STAGE: OnceLock<Option<Stage>> = OnceLock::new();
    STAGE
        .get_or_init(|| {
            let mut s = Session::default();
            s.execute("file.newSequence", json!({ "name": "stage", "width": 640, "height": 360, "fps": 24, "video": 1, "audio": 0 })).ok()?;
            let cut = Tick::from_seconds_f64(4.0);
            let mut clips = vec![];
            for (n, scene) in ["Dunes", "OceanSunset"].iter().enumerate() {
                s.execute("file.importDemoFootage", json!({ "scene": scene })).ok()?;
                let item = s.project.items.iter().filter(|(_, i)| i.as_media().is_some()).map(|(id, _)| *id).max_by_key(|i| i.0)?;
                s.execute("project.setMarks", json!({ "item": item.0, "in": cut.0 / 4, "out": cut.0 / 4 * 5 })).ok()?;
                s.execute("timeline.place", json!({ "item": item.0, "track": "V1", "time": cut.0 * n as i64 })).ok()?;
                clips = s.active_sequence()?.video_tracks.first()?.items.iter().map(|c| c.id).collect();
            }
            let cut = s.active_sequence()?.video_tracks.first()?.items.get(1)?.start;
            Some(Stage { project: s.project.clone(), media: s.media.clone(), seq: s.state.active_sequence?, clips: [*clips.first()?, *clips.get(1)?], cut })
        })
        .as_ref()
}

pub fn draw(x: Sample, h: u32) -> Option<Picture> {
    let mut s = Session::new(x.services);
    let fade = x.run.contains("Transition");
    let title = x.run.starts_with("graphics.");
    let own = x.seq.zip(x.clip).filter(|_| !fade && !title);
    let (seq, clip, mut at) = match own {
        Some((q, c)) => {
            s.project = x.project;
            s.media = x.media;
            (q, c, x.at)
        }
        None => {
            let g = stage()?;
            s.project = g.project.clone();
            s.media = g.media.clone();
            (g.seq, g.clips[usize::from(fade)], if fade { g.cut } else { Tick(g.cut.0 / 2) })
        }
    };
    s.state.active_sequence = Some(seq);
    s.set_playhead(at);
    s.state.selection = vec![clip];
    let mut p = x.params;
    if title {
        p["time"] = json!(0);
    } else if fade {
        p["clip"] = json!(clip.0);
        p["edge"] = json!("in");
        p["frames"] = json!(48);
    } else {
        p["clips"] = json!([clip.0]);
        p["clip"] = json!(clip.0);
    }
    let before = s.active_sequence()?.all_tracks().find_map(|t| t.item(clip)).map_or(0, |c| c.effects.len());
    s.execute(&x.run, p).ok()?;
    let see = |s: &Session, at: Tick, clip: ClipId| {
        let provider = s.media.provider(s.project.clone(), s.services.clone());
        if fade || title {
            let q = s.project.sequence(seq)?;
            let o = filmcraft_render::RenderOptions { scale: h as f32 / q.settings.height.max(1) as f32, ..Default::default() };
            let (w, h, rgba) = filmcraft_render::try_monitor_rgba8(&s.project, seq, at, o, &provider)?;
            return Some(Picture { w: w as u32, h: h as u32, rgba });
        }
        clip_alone(&s.project, seq, clip, at, h, &provider)
    };
    if title {
        let c = s.state.selection.first().and_then(|c| s.active_sequence()?.all_tracks().find_map(|t| t.item(*c)))?;
        at = Tick(c.start.0 + c.duration.0 * 45 / 100);
        // on a quiet ground, not on the scenes
        let id = c.id;
        let provider = s.media.provider(s.project.clone(), s.services.clone());
        return clip_alone(&s.project, seq, id, at, h, &provider);
    }
    let pic = see(&s, at, clip)?;
    if x.run != "effects.apply" {
        return Some(pic);
    }
    // an effect that begins neutral shows nothing: turn it up
    s.project = Arc::clone(&s.project);
    let plain = {
        let mut p = (*s.project).clone();
        let q = p.sequence_mut(seq)?;
        if let Some(c) = q.video_tracks.iter_mut().find_map(|t| t.item_mut(clip)) {
            c.effects.truncate(before);
        }
        let provider = s.media.provider(s.project.clone(), s.services.clone());
        clip_alone(&p, seq, clip, at, h, &provider)?
    };
    let off: u64 = pic.rgba.iter().zip(&plain.rgba).map(|(a, b)| u64::from(a.abs_diff(*b))).sum();
    if pic.rgba.len() != plain.rgba.len() || off > pic.rgba.len() as u64 {
        return Some(pic);
    }
    let e = s.active_sequence()?.all_tracks().find_map(|t| t.item(clip))?.effects.last().and_then(|e| e.def())?;
    let index = s.active_sequence()?.all_tracks().find_map(|t| t.item(clip))?.effects.len() - 1;
    let up: Vec<(&str, f64)> = e
        .params
        .iter()
        .filter_map(|p| match &p.kind {
            ParamKind::Float { soft_min, soft_max, .. } => {
                let d = p.default.as_f64()?;
                Some((p.id, if (soft_max - d).abs() >= (d - soft_min).abs() { d + (soft_max - d) * 0.4 } else { d + (soft_min - d) * 0.4 }))
            }
            ParamKind::Angle => Some((p.id, 25.0)),
            _ => None,
        })
        .take(2)
        .collect();
    for (id, v) in up {
        let _ = s.execute("effects.setParam", json!({ "clip": clip.0, "effect": index, "param": id, "value": v }));
    }
    see(&s, at, clip)
}
