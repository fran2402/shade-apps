//! What the window shows, as JSON.

use serde_json::{Value, json};
use soundcraft_engine::Engine;
use soundcraft_mix::{is_third_party, source_frames};
use soundcraft_model::{AutoParam, Clip, ClipContent, Insert, MarkerKind, Route, Session, Track};

fn r2(v: f32) -> f64 {
    (f64::from(v) * 1000.0).round() / 1000.0
}

fn route(s: &Session, r: &Route) -> String {
    match r {
        Route::None => "none".into(),
        Route::Main => "main".into(),
        Route::Bus(b) => s.bus(*b).map_or(String::new(), |b| b.name.clone()),
        Route::Hardware(n) => n.clone(),
        Route::Instrument { track, .. } => s.track(*track).map_or(String::new(), |t| t.name.clone()),
    }
}

fn clip(s: &Session, c: &Clip) -> Value {
    let (source, offset, kind) = match &c.content {
        ClipContent::Audio { source, offset } => (Some(*source), *offset, "audio"),
        ClipContent::Midi { .. } => (None, 0, "midi"),
        ClipContent::Video { source, offset } => (Some(*source), *offset, "video"),
    };
    let audio = source.and_then(|i| s.pool.get(i));
    json!({
        "id": c.id.0, "name": c.name, "start": c.start, "length": c.length, "kind": kind,
        "source": source.map(|i| i.0), "offset": offset, "channels": source.and_then(|i| s.source(i)).map_or(1, |x| x.channels), "whole": audio.map(|a| source_frames(a)),
        "missing": kind == "audio" && audio.is_none(),
        "gain": r2(c.gain_db), "env": c.gain_env.iter().map(|(t, v)| json!([t, r2(*v)])).collect::<Vec<_>>(),
        "fadeIn": { "length": c.fade_in.len, "shape": c.fade_in.shape.label(), "bend": r2(c.fade_in.curvature) },
        "fadeOut": { "length": c.fade_out.len, "shape": c.fade_out.shape.label(), "bend": r2(c.fade_out.curvature) },
        "muted": c.muted, "locked": c.edit_locked || c.time_locked, "stretch": c.stretch, "group": c.group,
    })
}

fn insert(slot: usize, i: &Insert) -> Value {
    json!({ "slot": slot, "plugin": i.plugin, "params": i.params.iter().map(|(k, v)| (k.clone(), json!(v))).collect::<serde_json::Map<_, _>>(), "on": !i.bypass, "active": i.active, "preset": i.preset, "info": hosted(&i.plugin) })
}

/// What another maker's plug-in can be set to; the built-in ones are told once (`effects`).
fn hosted(id: &str) -> Value {
    if !is_third_party(id) {
        return Value::Null;
    }
    let info = soundcraft_clap_host::plugin_info(id).or_else(|| soundcraft_vst3_host::plugin_info(id));
    info.map_or(json!({ "name": id, "params": [], "missing": true }), |p| json!({ "name": p.name, "params": p.params }))
}

/// As `AutoParam::parse` reads it.
fn param(p: &AutoParam) -> String {
    let slot = |i: &u8| char::from(b'a' + (*i).min(25));
    match p {
        AutoParam::Volume => "volume".into(),
        AutoParam::Pan(0) => "pan".into(),
        AutoParam::Pan(_) => "pan2".into(),
        AutoParam::Mute => "mute".into(),
        AutoParam::SendLevel(i) => format!("send_{}_level", slot(i)),
        AutoParam::SendPan(i) => format!("send_{}_pan", slot(i)),
        AutoParam::SendMute(i) => format!("send_{}_mute", slot(i)),
        AutoParam::Plugin { slot: i, param } => format!("plugin:{}:{param}", slot(i)),
    }
}

fn track(s: &Session, t: &Track) -> Value {
    let m = &t.mixer;
    json!({
        "id": t.id.0, "name": t.name, "kind": t.kind.id(), "channels": t.channels(), "format": t.format.label(),
        "volume": r2(m.volume_db), "pan": m.pan.iter().map(|p| json!(r2(*p))).collect::<Vec<_>>(), "mute": m.mute, "solo": m.solo, "arm": m.record_arm, "monitor": m.input_monitor, "invert": m.phase_invert,
        "input": route(s, &m.input), "output": route(s, &m.output), "mode": m.automation_mode.label(), "inactive": t.inactive, "elastic": t.elastic != Default::default(),
        "inserts": m.inserts.iter().enumerate().filter_map(|(n, i)| i.as_ref().map(|i| insert(n, i))).collect::<Vec<_>>(),
        "sends": m.sends.iter().enumerate().filter_map(|(n, x)| x.as_ref().map(|x| json!({ "slot": n, "bus": route(s, &x.target), "level": r2(x.level_db), "pan": r2(x.pan), "mute": x.mute, "pre": x.pre_fader }))).collect::<Vec<_>>(),
        "lanes": t.automation.iter().filter(|l| !l.points.is_empty()).map(|l| json!({ "param": param(&l.param), "on": l.enabled, "points": l.points.iter().map(|p| json!([p.at, r2(p.value)])).collect::<Vec<_>>() })).collect::<Vec<_>>(),
        "clips": t.clips().iter().map(|c| clip(s, c)).collect::<Vec<_>>(),
    })
}

pub fn song(s: &Session) -> Value {
    json!({
        "rate": s.sample_rate.hz(), "end": s.content_end(),
        "tracks": s.tracks.iter().filter(|t| !t.hidden).map(|t| track(s, t)).collect::<Vec<_>>(),
        "busses": s.busses.iter().map(|b| json!({ "id": b.id.0, "name": b.name, "format": b.format.label() })).collect::<Vec<_>>(),
        "markers": s.markers.iter().filter(|m| m.kind != MarkerKind::None).map(|m| json!({ "id": m.id.0, "number": m.number, "name": m.name, "start": m.start, "end": m.end, "range": m.kind == MarkerKind::Selection, "notes": m.comments })).collect::<Vec<_>>(),
        "sources": s.sources.iter().map(|x| json!({ "id": x.id.0, "name": x.name, "path": x.path, "channels": x.channels, "frames": x.frames, "rate": x.sample_rate, "used": s.all_clips().any(|c| c.source() == Some(x.id)), "missing": !s.pool.contains(x.id) })).collect::<Vec<_>>(),
        "tempo": s.tempo,
    })
}

pub fn selection(s: &Session) -> Value {
    let e = &s.edit;
    json!({
        "start": e.selection.start, "end": e.selection.end,
        "tracks": e.selected_tracks.iter().map(|t| t.0).collect::<Vec<_>>(), "clips": e.selected_clips.iter().map(|c| c.0).collect::<Vec<_>>(),
        "loop": e.loop_playback, "click": e.click, "snap": e.edit_mode.is_grid() || e.flag("edit.snap_to_grid"), "mode": e.edit_mode.label(), "grid": e.grid.label(),
        "preRoll": e.pre_post_roll, "loopRecord": e.loop_record,
    })
}

pub fn title(e: &Engine) -> String {
    e.path.as_deref().and_then(|p| std::path::Path::new(p).file_stem()).map_or_else(|| e.session().name.clone(), |n| n.to_string_lossy().into_owned())
}

/// Every effect there is, with what it can be set to.
pub fn effects() -> Value {
    soundcraft_dsp::plugins().iter().map(|p| json!({ "id": p.id, "name": p.name, "category": p.category, "instrument": p.is_instrument, "offline": p.audiosuite, "generator": soundcraft_dsp::is_generator(p.id), "params": p.params })).collect()
}
