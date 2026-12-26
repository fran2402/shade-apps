//! What the window shows, as JSON. Times are ticks (254 016 000 000 a second), which a double holds
//! exactly for ten hours; `fd` is one frame's worth of them.

use filmcraft_engine::Session;
use filmcraft_engine::clip_ops::source_view;
use filmcraft_media::MediaKind;
use filmcraft_project::graphic;
use filmcraft_project::{
    Bin, BinEntry, ClipId, EffectInstance, EffectKind, ItemId, ItemKind, Label, MediaRef, Param, ParamKind, ParamValue, Project, ProjectItem, Sequence, Track, TrackItem, TrackKind, Transition,
};
use filmcraft_time::{FrameRate, Tick};
use serde_json::{Map, Value, json};
use std::cell::RefCell;
use std::collections::HashMap;
use std::path::Path;
use std::time::{Duration, Instant};

pub fn rgb(c: [u8; 3]) -> String {
    format!("#{:02x}{:02x}{:02x}", c[0], c[1], c[2])
}

/// Its file isn't there: said so in the project, or not found on the disk. The disk is asked every
/// few seconds at most, since the timeline is described at every change.
fn gone(m: &filmcraft_project::MediaClip) -> bool {
    thread_local!(static SEEN: RefCell<HashMap<String, (Instant, bool)>> = RefCell::default());
    let path = match &m.media {
        MediaRef::File { path } if !m.offline => path,
        _ => return m.offline,
    };
    SEEN.with_borrow_mut(|seen| match seen.get(path) {
        Some((at, away)) if at.elapsed() < Duration::from_secs(4) => *away,
        _ => {
            let away = !Path::new(path).exists();
            seen.insert(path.to_string(), (Instant::now(), away));
            away
        }
    })
}

/// A chosen color: its name ("@Teal"), for the window to show in the theme's own, or one mixed by hand.
fn ink(l: Label, custom: Option<filmcraft_project::HexColor>) -> String {
    custom.map_or_else(|| format!("@{}", l.name()), |c| c.hex())
}

/// The color of a thing in the project; "" when nobody chose one: FilmCraft gives every new thing
/// the label of its kind, and the window colors those by track and by kind.
fn label_color(l: Label, custom: Option<filmcraft_project::HexColor>, kind: &str) -> String {
    let given = matches!(l, Label::Iris | Label::Violet | Label::Caribbean | Label::Lavender | Label::Forest | Label::Mango) || l == Label::Rose && kind == "title";
    if given && custom.is_none() { String::new() } else { ink(l, custom) }
}

pub fn doc(s: &Session) -> Value {
    let undo = s.history.undo.last().map(|u| u.0.clone());
    let redo = s.history.redo.last().map(|u| u.0.clone());
    let tabs: Vec<Value> = s
        .state
        .open_sequences
        .iter()
        .filter_map(|id| Some(json!({ "id": id.0, "name": s.project.item(*id)?.name, "on": s.state.active_sequence == Some(*id) })))
        .collect();
    json!({
        "title": title(s), "path": s.path, "dirty": s.is_dirty(), "undo": undo, "redo": redo, "tabs": tabs,
        "items": s.project.items.len(), "sequences": s.project.sequences().count(), "epoch": s.document_epoch, "notes": !s.project.notes.is_empty(),
    })
}

pub fn title(s: &Session) -> String {
    match &s.path {
        Some(p) => std::path::Path::new(p).file_stem().map_or_else(|| p.clone(), |n| n.to_string_lossy().into_owned()),
        None if s.project.name.is_empty() => "Untitled".into(),
        None => s.project.name.clone(),
    }
}

/// What kind of thing an item is, for its icon and color.
pub fn kind(p: &Project, it: &ProjectItem) -> &'static str {
    match &it.kind {
        ItemKind::Media(m) => match (&m.media, m.info.kind) {
            (MediaRef::Generator(_), _) => "generated",
            (_, MediaKind::Still) => "still",
            _ if m.info.has_video() => "video",
            _ => "audio",
        },
        ItemKind::Sequence(q) if q.multicam.is_some() => "multicam",
        ItemKind::Sequence(_) => "sequence",
        ItemKind::Script(_) => "script",
        ItemKind::Subclip { parent, .. } => p.item(*parent).map_or("video", |i| kind(p, i)),
        ItemKind::AdjustmentLayer { .. } => "adjustment",
        ItemKind::Graphic { .. } => "title",
    }
}

pub fn sequence(s: &Session) -> Value {
    let (Some(id), Some(q)) = (s.state.active_sequence, s.active_sequence()) else { return Value::Null };
    let r = q.settings.frame_rate;
    let t = s.targeting();
    let target = |tr: &Track| t.targeted.contains(&tr.id);
    let source = |tr: &Track| t.video_dest == Some(tr.id) || t.audio_dest == Some(tr.id);
    let tracks = |v: &[Track], letter: &str| -> Vec<Value> {
        v.iter()
            .enumerate()
            .map(|(i, tr)| {
                json!({
                    "id": tr.id.0, "tag": format!("{letter}{}", i + 1), "name": tr.name, "locked": tr.locked, "sync": tr.sync_lock, "on": tr.enabled,
                    "muted": tr.muted, "solo": tr.solo, "target": target(tr), "source": source(tr), "video": tr.kind == TrackKind::Video,
                    "color": tr.label.map(|l| ink(l, None)), "armed": tr.mixer.record_arm,
                    "clips": tr.items.iter().map(|c| clip(s, q, tr, c)).collect::<Vec<_>>(),
                    "fades": tr.transitions.iter().map(transition).collect::<Vec<_>>(),
                })
            })
            .collect()
    };
    json!({
        "id": id.0, "name": s.project.item(id).map(|i| i.name.clone()),
        "w": q.settings.width, "h": q.settings.height, "fps": r.as_f64(), "fpsLabel": r.label(), "drop": q.settings.drop_frame, "space": q.settings.working_space,
        "display": q.settings.display.id(), "startFrame": q.start_timecode, "base": r.timecode_base(), "rate": q.settings.sample_rate,
        "fd": r.frame_duration().0, "end": q.duration().0, "in": q.mark_in.map(|t| t.0), "out": q.mark_out.map(|t| t.0),
        "work": q.work_area.map(|w| json!([w.start.0, w.end().0])),
        "video": tracks(&q.video_tracks, "V"), "audio": tracks(&q.audio_tracks, "A"),
        "captions": q.caption_tracks.iter().enumerate().map(|(i, c)| json!({
            "id": c.id.0, "tag": format!("C{}", i + 1), "name": c.name, "format": c.format.label(), "on": c.enabled, "locked": c.locked, "language": c.language,
            "items": c.captions.iter().map(|k| json!({ "id": k.id.0, "s": k.start.0, "d": k.duration.0, "text": k.text, "who": k.speaker })).collect::<Vec<_>>(),
        })).collect::<Vec<_>>(),
        "markers": q.markers.iter().map(marker).collect::<Vec<_>>(),
        "multicam": q.multicam.is_some(), "throughs": s.state.show_through_edits,
    })
}

pub fn marker(m: &filmcraft_project::Marker) -> Value {
    json!({
        "id": m.id.0, "s": m.start.0, "d": m.duration.0, "name": m.name, "comment": m.comment, "kind": format!("{:?}", m.kind), "url": m.url, "author": m.author,
        "color": ink(m.color, m.custom_color), "colorName": m.color_value(),
    })
}

fn transition(x: &Transition) -> Value {
    json!({ "id": x.id.0, "s": x.start.0, "d": x.duration.0, "effect": x.effect.effect, "name": x.effect.def().map_or(x.effect.effect.as_str(), |d| d.name), "from": x.from.map(|c| c.0), "to": x.to.map(|c| c.0), "reverse": x.reverse })
}

fn clip(s: &Session, _q: &Sequence, tr: &Track, c: &TrackItem) -> Value {
    let item = s.project.item(c.item);
    let k = item.map_or("offline", |i| kind(&s.project, i));
    let offline = item.is_none_or(|i| matches!(&i.kind, ItemKind::Media(m) if gone(m)));
    let fx = c.effects.iter().filter(|e| !e.essential && e.def().is_some_and(|d| !d.intrinsic) && !graphic::is_layer(e)).count();
    // the volume line, or a level that doesn't move
    let volume = (tr.kind == TrackKind::Audio).then(|| {
        let p = c.effect("volume").and_then(|e| e.param("level"));
        let keys: Vec<Value> = p.map(|p| p.keyframes.iter().map(|k| json!([k.time.0, k.value.as_f64()])).collect()).unwrap_or_default();
        json!({ "db": p.and_then(|p| p.value.as_f64()).unwrap_or(0.0), "keys": keys })
    });
    let keyed = c.effects.iter().any(EffectInstance::is_animated);
    json!({
        "id": c.id.0, "item": c.item.0, "name": c.name, "s": c.start.0, "d": c.duration.0, "in": c.source_in.0, "speed": c.speed, "rev": c.reverse,
        "on": c.enabled, "link": c.link, "group": c.group, "color": label_color(c.label, c.custom_label_color, k), "kind": k, "offline": offline,
        "fx": fx, "keyed": keyed, "gain": c.gain_db, "vol": volume, "hold": c.frame_hold.map(|t| t.0), "stream": c.audio_stream,
        "sound": c.essential.as_ref().map(|e| e.kind.id()), "cam": c.multicam.is_some(), "angle": c.multicam.map(|m| m.angle),
        "len": item.map_or(0, |i| i.duration().0),
        "marks": c.markers.iter().map(|m| json!([m.start.0, ink(m.color, m.custom_color)])).collect::<Vec<_>>(),
    })
}

pub fn selection(s: &Session) -> Value {
    let e = &s.state;
    json!({
        "clips": e.selection.iter().map(|c| c.0).collect::<Vec<_>>(),
        "fades": e.transition_selection.iter().map(|c| c.0).collect::<Vec<_>>(),
        "captions": e.caption_selection.iter().map(|c| c.0).collect::<Vec<_>>(),
        "items": e.project_selection.iter().map(|c| c.0).collect::<Vec<_>>(),
        "edits": e.edit_points.iter().map(|p| json!({ "clip": p.clip.0, "edge": if p.out { "out" } else { "in" }, "kind": format!("{:?}", p.kind).to_lowercase() })).collect::<Vec<_>>(),
        "gap": e.gap_selection.as_ref().map(|g| json!({ "track": g.track.0, "s": g.range.start.0, "d": g.range.duration.0 })),
        "layers": e.graphic_layers,
        "mask": e.selected_mask.as_ref().map(|m| json!({ "clip": m.clip.0, "effect": m.effect, "mask": m.mask })),
    })
}

pub fn switches(s: &Session) -> Value {
    let e = &s.state;
    json!({
        "snap": e.snapping, "linked": e.linked_selection, "nests": !e.sequences_as_clips, "follow": e.selection_follows_playhead, "throughs": e.show_through_edits,
        "duplicates": e.show_duplicate_frame_markers, "rippleMarkers": e.ripple_sequence_markers, "proxies": s.media.use_proxies(),
        "videoFade": e.default_video_transition, "audioFade": e.default_audio_transition, "multicam": e.multicam_view.layout_name(),
        "audioFollows": e.multicam_audio_follows_video, "topDown": e.multicam_view.top_down, "workBar": s.active_sequence().is_some_and(|q| q.work_area.is_some()),
    })
}

pub fn source(s: &Session) -> Value {
    let Some((id, v)) = s.state.source_item.and_then(|id| Some((id, source_view(s, id)?))) else { return Value::Null };
    let Some(it) = s.project.item(id) else { return Value::Null };
    let (w, h) = crate::pictures::size_of(&s.project, id).unwrap_or((0, 0));
    json!({
        "item": id.0, "media": v.media.0, "name": it.name, "s": v.start.0, "e": v.end.0, "fd": v.rate.frame_duration().0, "fps": v.rate.as_f64(), "base": v.rate.timecode_base(),
        "t": s.state.source_playhead.0, "in": v.mark_in.map(|t| t.0), "out": v.mark_out.map(|t| t.0), "video": it.has_video(), "audio": it.has_audio(), "w": w, "h": h,
        "kind": kind(&s.project, it), "markers": v.markers.iter().map(marker).collect::<Vec<_>>(), "startFrame": start_frame(s, v.media, v.rate),
        "recent": s.state.source_history.iter().filter_map(|i| Some(json!({ "id": i.0, "name": s.project.item(*i)?.name }))).collect::<Vec<_>>(),
    })
}

fn start_frame(s: &Session, media: ItemId, r: FrameRate) -> i64 {
    s.project.item(media).and_then(|i| i.as_media()).map_or(0, |m| r.frame_at(m.timecode_start()))
}

/// The project's folders and what is in them, flat, in order.
pub fn bins(s: &Session) -> Value {
    let mut used = std::collections::HashMap::<ItemId, usize>::new();
    for i in s.project.sequences() {
        if let Some(q) = i.as_sequence() {
            for c in q.all_tracks().flat_map(|t| &t.items) {
                *used.entry(c.item).or_default() += 1;
            }
        }
    }
    let mut out = vec![];
    walk(s, &s.project.root, None, &used, &mut out);
    // the folders that fill themselves stand apart
    out.extend(s.project.search_bins.iter().map(|b| json!({ "bin": true, "search": true, "id": b.id.0, "parent": null, "name": b.name })));
    Value::Array(out)
}

fn walk(s: &Session, b: &Bin, parent: Option<u64>, used: &std::collections::HashMap<ItemId, usize>, out: &mut Vec<Value>) {
    for e in &b.children {
        match e {
            BinEntry::Bin(c) => {
                out.push(json!({ "bin": true, "id": c.id.0, "parent": parent, "name": c.name, "count": c.children.len() }));
                walk(s, c, Some(c.id.0), used, out);
            }
            BinEntry::Item(id) => {
                let Some(it) = s.project.item(*id) else { continue };
                let (w, h) = crate::pictures::size_of(&s.project, *id).unwrap_or((0, 0));
                let m = it.as_media();
                let path = m.and_then(|m| match &m.media {
                    MediaRef::File { path } => Some(path.clone()),
                    MediaRef::Generator(_) => None,
                });
                out.push(json!({
                    "bin": false, "id": id.0, "parent": parent, "name": it.name, "kind": kind(&s.project, it), "type": it.type_label(), "color": label_color(it.label, it.custom_label_color, kind(&s.project, it)),
                    "d": it.duration().0, "fps": it.frame_rate().as_f64(), "w": w, "h": h, "video": it.has_video(), "audio": it.has_audio(), "path": path,
                    "offline": m.is_some_and(|m| gone(m)), "proxy": m.is_some_and(|m| m.proxy.is_some()), "used": used.get(id).copied().unwrap_or(0),
                    "sub": matches!(it.kind, ItemKind::Subclip { .. }), "still": m.is_some_and(|m| m.info.kind == MediaKind::Still),
                    "transcript": s.project.transcripts.contains_key(id), "favorite": it.metadata.get("Good").is_some_and(|v| v == "true"),
                }));
            }
        }
    }
}

// ── one clip in full

/// The clip the inspector shows: the first selected one, with everything its effects are set to.
pub fn inspected(s: &Session) -> Value {
    let Some(id) = s.state.selection.first() else { return Value::Null };
    let Some(q) = s.active_sequence() else { return Value::Null };
    let Some((tr, c)) = q.all_tracks().find_map(|t| Some((t, t.item(*id)?))) else { return Value::Null };
    let at = s.playhead().clamp(c.start, Tick((c.end().0 - q.settings.frame_rate.frame_duration().0).max(c.start.0)));
    let et = c.effect_time_at(at);
    let mut v = clip(s, q, tr, c);
    let partner = c.link.and_then(|l| q.all_tracks().flat_map(|t| t.items.iter().map(move |i| (t, i))).find(|(t, i)| i.link == Some(l) && t.kind != tr.kind)).map(|(_, i)| i.id.0);
    let (w, h) = crate::pictures::size_of(&s.project, c.item).unwrap_or((q.settings.width, q.settings.height));
    if let Some(o) = v.as_object_mut() {
        o.insert("track".into(), json!(tr.id.0));
        o.insert("video".into(), json!(tr.kind == TrackKind::Video));
        o.insert("trackVolume".into(), json!(tr.volume_db));
        o.insert("w".into(), json!(w));
        o.insert("h".into(), json!(h));
        o.insert("partner".into(), json!(partner));
        o.insert("t".into(), json!(et.0));
        o.insert("effects".into(), Value::Array(c.effects.iter().enumerate().map(|(i, e)| effect(e, i, et)).collect()));
        o.insert("essential".into(), c.essential.as_ref().map_or(Value::Null, |e| e.to_value()));
        o.insert("fit".into(), json!(c.scale_to_frame));
        o.insert("pitch".into(), json!(c.maintain_pitch));
        o.insert("blend".into(), json!(format!("{:?}", c.time_interpolation)));
        o.insert("graphic".into(), serde_json::to_value(&c.graphic).unwrap_or_default());
        o.insert("held".into(), json!(c.frame_hold.is_some()));
        o.insert("holdFilters".into(), json!(c.hold_filters));
        o.insert("remixed".into(), json!(filmcraft_render::remix::is_remixed(c)));
        o.insert("type".into(), json!(s.project.item(c.item).map(|i| i.type_label())));
    }
    v
}

/// The other selected clips only count.
pub fn effect(e: &EffectInstance, index: usize, t: Tick) -> Value {
    let def = e.def();
    let params: Vec<Value> = def.map(|d| {
        d.params
            .iter()
            .map(|pd| {
                let p = e.param(pd.id);
                let mut o = param(p, t);
                o.insert("id".into(), json!(pd.id));
                o.insert("name".into(), json!(pd.label));
                o.insert("group".into(), json!(pd.group));
                o.insert("moves".into(), json!(pd.animatable));
                o.insert("default".into(), value(&pd.default));
                if p.is_none() {
                    o.insert("value".into(), value(e.missing_value(pd)));
                }
                if !e.param_applies(pd.id) {
                    o.insert("off".into(), json!(true));
                }
                kind_of(&pd.kind, &mut o);
                Value::Object(o)
            })
            .collect()
    }).unwrap_or_default();
    json!({
        "i": index, "id": e.effect, "name": def.map_or(e.effect.as_str(), |d| d.name), "on": e.enabled, "fixed": def.is_some_and(|d| d.intrinsic), "essential": e.essential,
        "audio": def.is_some_and(|d| d.kind == EffectKind::Audio), "layer": graphic::is_layer(e), "title": graphic::is_layer(e).then(|| graphic::layer_display_name(e, index)),
        "category": def.and_then(|d| d.category.last().copied()), "params": params, "analyzed": e.analysis.is_some(), "keyed": e.is_animated(),
        "masks": e.masks.iter().enumerate().map(|(n, m)| json!({
            "i": n, "name": m.name, "inverted": m.inverted, "mode": m.mode.label(), "track": m.track_method.label(),
            "feather": param(Some(&m.feather), t), "opacity": param(Some(&m.opacity), t), "expansion": param(Some(&m.expansion), t),
            "path": m.path.value_at(t).as_path().map(|p| json!({ "closed": p.closed, "points": p.vertices.iter().map(|v| json!([v.p.x, v.p.y, v.t_in.x, v.t_in.y, v.t_out.x, v.t_out.y])).collect::<Vec<_>>() })),
            "pathKeys": m.path.keyframes.len(),
        })).collect::<Vec<_>>(),
    })
}

fn param(p: Option<&Param>, t: Tick) -> Map<String, Value> {
    let mut o = Map::new();
    if let Some(p) = p {
        o.insert("value".into(), value(&p.value_at(t)));
        o.insert("animated".into(), json!(p.is_animated()));
        if p.is_animated() {
            o.insert(
                "keys".into(),
                p.keyframes.iter().map(|k| json!({ "t": k.time.0, "v": value(&k.value), "how": format!("{:?}", k.interp), "in": k.in_influence, "out": k.out_influence })).collect(),
            );
        }
    }
    o
}

pub fn value(v: &ParamValue) -> Value {
    match v {
        ParamValue::Float(f) => json!(f),
        ParamValue::Vec2(p) => json!([p.x, p.y]),
        ParamValue::Color(c) => json!(c),
        ParamValue::Bool(b) => json!(b),
        ParamValue::Choice(c) => json!(c),
        ParamValue::Text(t) => json!(t),
        ParamValue::Curve(c) => json!(c),
        ParamValue::Path(p) => json!(p.vertices.len()),
    }
}

pub fn kind_of(k: &ParamKind, o: &mut Map<String, Value>) {
    let name = match k {
        ParamKind::Float { min, max, soft_min, soft_max, unit, decimals } => {
            o.insert("min".into(), json!(min));
            o.insert("max".into(), json!(max));
            o.insert("from".into(), json!(soft_min));
            o.insert("to".into(), json!(soft_max));
            o.insert("unit".into(), json!(unit));
            o.insert("decimals".into(), json!(decimals));
            "number"
        }
        ParamKind::Point => "point",
        ParamKind::Color => "color",
        ParamKind::Bool => "switch",
        ParamKind::Choice(c) => {
            o.insert("choices".into(), json!(c));
            "choice"
        }
        ParamKind::Angle => "angle",
        ParamKind::Text => "text",
        ParamKind::Curve { hue } => {
            o.insert("hue".into(), json!(hue));
            "curve"
        }
        ParamKind::Wheel => "wheel",
        ParamKind::Path => "path",
    };
    o.insert("kind".into(), json!(name));
}

/// The selected transition, in full.
pub fn fade(s: &Session) -> Value {
    let Some(id) = s.state.transition_selection.first() else { return Value::Null };
    let Some(q) = s.active_sequence() else { return Value::Null };
    for tr in q.all_tracks() {
        if let Some(x) = tr.transitions.iter().find(|x| x.id == *id) {
            let mut v = transition(x);
            if let Some(o) = v.as_object_mut() {
                o.insert("video".into(), json!(tr.kind == TrackKind::Video));
                o.insert("align".into(), json!(format!("{:?}", x.align)));
                o.insert("params".into(), effect(&x.effect, 0, Tick::ZERO)["params"].clone());
            }
            return v;
        }
    }
    Value::Null
}

/// The lines a strip's controls move along: per lane its points.
fn lanes(m: &filmcraft_project::MixerStrip) -> Map<String, Value> {
    let points = |p: &Param| p.keyframes.iter().map(|k| json!([k.time.0, k.value.as_f64()])).collect::<Vec<_>>();
    m.lanes.iter().filter(|(_, p)| p.is_animated()).map(|(n, p)| (n.clone(), points(p).into())).collect()
}

pub fn mixer(s: &Session) -> Value {
    let Some(q) = s.active_sequence() else { return Value::Null };
    let t = s.playhead();
    let strip = |tr: &Track, tag: String, sub: bool| {
        let lane = |n: &str, d: f64| tr.mixer.lanes.get(n).map_or(d, |p| if p.is_animated() { p.f64_at(t) } else { d });
        json!({
            "id": tr.id.0, "tag": tag, "name": tr.name, "sub": sub, "muted": tr.muted, "solo": tr.solo, "db": lane("volume", tr.volume_db), "pan": lane("pan", tr.pan),
            "mode": format!("{:?}", tr.mixer.mode), "armed": tr.mixer.record_arm, "safe": tr.mixer.solo_safe, "output": tr.mixer.output.map(|o| o.0),
            "lanes": lanes(&tr.mixer),
            "clipMode": format!("{:?}", filmcraft_engine::mixer::clip_mode(s, tr.id)), "puck": q.pans_51(tr.id).then(|| {
                let at = |n: &str, d: f64| tr.lane(n).map_or(d, |p| p.f64_at(t));
                json!([at("pan51.x", 0.0), at("pan51.y", 100.0), at("pan51.center", 100.0), at("pan51.lfe", -96.0)])
            }),
            "under": tr.item_at(t).map(|c| {
                let of = |e: &str, p: &str| c.effect(e).map_or(0.0, |e| e.f64_at(p, c.source_time_at(t)));
                json!({ "id": c.id.0, "name": c.name, "db": of("volume", "level"), "pan": of("panner", "balance") })
            }),
            "input": format!("{:?}", tr.mixer.input_map),
            "surround": tr.channels == filmcraft_project::AudioChannels::Surround51,
            "sends": tr.mixer.sends.iter().map(|x| json!({ "to": x.target.0, "db": x.level_db, "pre": x.pre_fader, "muted": x.muted })).collect::<Vec<_>>(),
            "effects": tr.effects.iter().enumerate().map(|(i, e)| effect(e, i, t)).collect::<Vec<_>>(),
        })
    };
    let mut v: Vec<Value> = q.audio_tracks.iter().enumerate().map(|(i, tr)| strip(tr, format!("A{}", i + 1), false)).collect();
    v.extend(q.submix_tracks.iter().enumerate().map(|(i, tr)| strip(tr, format!("S{}", i + 1), true)));
    let whole = q.master_mixer.lanes.get("volume").filter(|p| p.is_animated()).map_or(q.master_volume_db, |p| p.f64_at(t));
    json!({
        "strips": v, "db": whole, "lanes": lanes(&q.master_mixer), "recording": s.mixrec.active(), "mode": format!("{:?}", q.master_mixer.mode),
        "effects": q.master_effects.iter().enumerate().map(|(i, e)| effect(e, i, t)).collect::<Vec<_>>(),
    })
}

/// Everything there is to add: effects and transitions with their settings.
pub fn effects() -> Value {
    filmcraft_project::effect_defs()
        .iter()
        .filter(|d| !d.intrinsic)
        .map(|d| {
            let k = match d.kind {
                EffectKind::Video => "video",
                EffectKind::Audio => "audio",
                EffectKind::VideoTransition => "videoFade",
                EffectKind::AudioTransition => "audioFade",
            };
            json!({ "id": d.id, "name": d.name, "kind": k, "folder": d.category.last(), "aka": filmcraft_project::search_aliases(d) })
        })
        .collect()
}

pub fn clip_in(s: &Session, id: ClipId) -> Option<&TrackItem> {
    s.active_sequence()?.all_tracks().find_map(|t| t.item(id))
}
