//! The worker as the window drives it, on a small drawn photo.
use crate::core::{Ask, Job, Tell, start};
use lightcraft_engine::export::{ExportOptions, encode_image};
use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{Receiver, Sender, channel};

struct App {
    ask: Sender<Ask>,
    told: Receiver<Tell>,
    dir: PathBuf,
    state: Value,
    lists: Value,
    failed: Vec<String>,
    exported: Vec<Value>,
    pictures: Vec<(usize, usize, Vec<[u8; 4]>, Value)>,
    glimpses: Vec<(String, Vec<[u8; 4]>)>,
}

fn photo(dir: &Path, name: &str) -> PathBuf {
    let _ = std::fs::create_dir_all(dir);
    // sky over sand, a red disc
    let img = lightcraft_raster::Rgba8::from_fn(600, 400, |x, y| {
        let (dx, dy) = (x as f64 - 400.0, y as f64 - 250.0);
        if dx.hypot(dy) < 60.0 { [200, 40, 30, 255] } else if y < 180 { [90, 140, (200 + x / 20) as u8, 255] } else { [190, 170, (120 + y / 10) as u8, 255] }
    });
    let path = dir.join(name);
    std::fs::write(&path, encode_image(&img, &ExportOptions::default()).unwrap()).unwrap();
    path
}

impl App {
    fn new(name: &str) -> App {
        let dir = std::env::temp_dir().join(format!("shade-develop-test-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let (tx, told) = channel();
        let (ask, _) = start(move |t| drop(tx.send(t)));
        let mut a = App { ask, told, dir, state: Value::Null, lists: Value::Null, failed: vec![], exported: vec![], pictures: vec![], glimpses: vec![] };
        photo(&a.dir, "a.jpg");
        a.send(Ask::View { w: 300, h: 300, part: None });
        a.open("a.jpg");
        a
    }
    fn edits(&self, name: &str) -> PathBuf {
        self.dir.join("data/edits").join(format!("{name}.json"))
    }
    fn send(&self, a: Ask) {
        self.ask.send(a).unwrap();
    }
    fn open(&mut self, name: &str) {
        self.send(Ask::Open { path: self.dir.join(name).to_string_lossy().into(), edits: self.edits(name) });
        self.settle();
    }
    fn run(&mut self, command: &str, params: Value) {
        self.send(Ask::Run { command: command.into(), params });
        self.settle();
    }
    /// Everything told until the worker has been quiet for a while.
    fn settle(&mut self) {
        self.pictures.clear();
        self.glimpses.clear();
        while let Ok(t) = self.told.recv_timeout(std::time::Duration::from_millis(if self.pictures.is_empty() && self.glimpses.is_empty() { 5000 } else { 400 })) {
            match t {
                Tell::Picture { w, h, rgba, facts } => self.pictures.push((w, h, rgba, facts)),
                Tell::Glimpse { preset, rgba, .. } => self.glimpses.push((preset, rgba)),
                Tell::State(v) => self.state = v,
                Tell::Lists(v) => self.lists = v,
                Tell::Failed(e) => self.failed.push(e),
                Tell::Exported(v) => self.exported.push(v),
            }
        }
    }
}
impl Drop for App {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn near(a: &Value, b: [f64; 2]) {
    let (x, y) = (a[0].as_f64().unwrap(), a[1].as_f64().unwrap());
    assert!((x - b[0]).abs() < 1e-3 && (y - b[1]).abs() < 1e-3, "{a} is not {b:?}");
}

#[test]
fn places_come_back_where_they_were_put_on_a_cropped_turned_flipped_photo() {
    let mut a = App::new("places");
    a.run("photo.rotateRight", json!({}));
    a.run("photo.flipHorizontal", json!({}));
    a.run("crop.set", json!({ "rect": [0.2, 0.1, 0.8, 0.7], "angle": 5 }));
    near(&json!([a.state["crop"]["rect"][0], a.state["crop"]["rect"][1]]), [0.2, 0.1]);
    assert_eq!(a.state["crop"]["angle"], json!(5.0));

    a.run("mask.add", json!({ "kind": "linear", "start": [0.1, 0.2], "end": [0.3, 0.9] }));
    near(&a.state["masks"][0]["parts"][0]["start"], [0.1, 0.2]);
    near(&a.state["masks"][0]["parts"][0]["end"], [0.3, 0.9]);
    a.run("mask.add", json!({ "kind": "radial", "center": [0.5, 0.5], "tip": [0.7, 0.6], "ry": 0.1 }));
    near(&a.state["masks"][1]["parts"][0]["tip"], [0.7, 0.6]);
    a.run("mask.shape", json!({ "center": [0.4, 0.5], "tip": [0.4, 0.7], "part": 0 }));
    near(&a.state["masks"][1]["parts"][0]["center"], [0.4, 0.5]);
    near(&a.state["masks"][1]["parts"][0]["tip"], [0.4, 0.7]);

    a.run("spot.add", json!({ "mode": "heal", "points": [[0.6, 0.4]], "size": 0.03 }));
    near(&a.state["spots"][0]["points"][0], [0.6, 0.4]);
    a.run("spot.update", json!({ "index": 0, "sourceTo": [0.2, 0.3] }));
    near(&a.state["spots"][0]["source"], [0.2, 0.3]);
    a.run("spot.update", json!({ "index": 0, "moveTo": [0.5, 0.5] }));
    near(&a.state["spots"][0]["points"][0], [0.5, 0.5]);
    assert_eq!(a.failed, Vec::<String>::new());
}

#[test]
fn a_crop_handle_follows_the_hand_on_a_flipped_photo() {
    let mut a = App::new("handle");
    a.run("photo.flipHorizontal", json!({}));
    a.send(Ask::Look(json!({ "crop": true })));
    a.settle();
    a.run("crop.drag", json!({ "handle": "left", "from": [0, 0.5], "to": [0.25, 0.5], "start": [0, 0, 1, 1] }));
    let r = &a.state["crop"]["rect"];
    near(&json!([r[0], r[2]]), [0.25, 1.0]);
    // the tool shows it whole
    assert_eq!((a.pictures.last().unwrap().0, a.pictures.last().unwrap().1), (300, 200));
}

#[test]
fn every_kind_of_mask_works_without_a_model() {
    let mut a = App::new("masks");
    for (kind, more) in [("brush", json!({})), ("sky", json!({})), ("subject", json!({})), ("background", json!({})), ("luminanceRange", json!({})), ("colorRange", json!({}))] {
        let mut p = more;
        p["kind"] = json!(kind);
        a.run("mask.add", p);
        if kind == "brush" {
            a.run("mask.brushStroke", json!({ "points": [[0.2, 0.2], [0.8, 0.2]], "size": 0.1 }));
        }
        if kind == "colorRange" {
            a.run("mask.sampleColor", json!({ "x": 0.667, "y": 0.625 }));
        }
        let plain = a.pictures.last().unwrap().2.clone();
        a.send(Ask::Set { control: "mask.exposure".into(), value: 2.0 });
        a.settle();
        assert_eq!(a.state["values"]["mask.exposure"], json!(2.0));
        assert!(a.pictures.last().unwrap().2 != plain, "{kind} changes nothing");
        a.run("mask.delete", json!({}));
    }
    assert_eq!(a.failed, Vec::<String>::new());
}

#[test]
fn versions_presets_and_pasted_settings_outlive_the_photo() {
    let mut a = App::new("kept");
    photo(&a.dir, "b.png.jpg");
    a.run("version.create", json!({ "name": "plain" }));
    a.send(Ask::Set { control: "light.exposure".into(), value: 1.5 });
    a.settle();
    a.run("version.create", json!({ "name": "bright" }));
    a.run("preset.create", json!({ "name": "Mine" }));
    a.send(Ask::Copy);
    // (as the interface does, a drag's end keeps what set changed)
    a.send(Ask::End);
    // the same picture is one photo to a library, but each opens in an engine of its own
    a.open("b.png.jpg");
    assert_eq!(a.state["edited"], json!(false));
    let mine = a.lists["presets"].as_array().unwrap().iter().find(|p| p["name"] == "Mine").expect("the preset is there").clone();
    a.send(Ask::Paste { groups: vec![] });
    a.settle();
    assert_eq!(a.state["values"]["light.exposure"], json!(1.5));
    a.run("develop.reset", json!({}));
    a.run("preset.apply", json!({ "id": mine["id"] }));
    assert_eq!(a.state["values"]["light.exposure"], json!(1.5));

    a.open("a.jpg");
    assert_eq!(a.state["values"]["light.exposure"], json!(1.5));
    assert_eq!(a.state["versions"].as_array().unwrap().iter().map(|v| v["name"].as_str().unwrap()).collect::<Vec<_>>(), ["plain", "bright"]);
    assert_eq!(a.state["canUndo"], json!(false));
    a.run("version.restore", json!({ "index": 0 }));
    assert_eq!(a.state["values"]["light.exposure"], json!(0.0));
    assert_eq!(a.failed, Vec::<String>::new());
}

#[test]
fn a_look_changes_the_picture_and_not_the_photo() {
    let mut a = App::new("look");
    let plain = a.pictures.last().unwrap().2.clone();
    let id = a.lists["presets"][3]["id"].clone();
    a.send(Ask::Look(json!({ "try": { "preset": id } })));
    a.settle();
    assert!(a.pictures.last().unwrap().2 != plain);
    assert_eq!(a.state["edited"], json!(false));
    a.send(Ask::Look(json!({})));
    a.run("mask.add", json!({ "kind": "radial", "center": [0.5, 0.5], "tip": [0.7, 0.6], "ry": 0.1 }));
    a.send(Ask::Look(json!({ "overlay": "mask", "mask": a.state["mask"] })));
    a.settle();
    let red = a.pictures.last().unwrap();
    assert!(red.2[red.1 / 2 * red.0 + red.0 / 2] != plain[red.1 / 2 * red.0 + red.0 / 2], "the mask isn't shown");
    a.run("mask.delete", json!({}));
    a.send(Ask::Look(json!({ "compare": true })));
    a.settle();
    assert_eq!(a.pictures.iter().filter(|p| p.3["before"] == true).count(), 1);
    assert_eq!(a.failed, Vec::<String>::new());
}

#[test]
fn exports_are_made_with_the_edits_and_never_over_a_file() {
    let mut a = App::new("export");
    photo(&a.dir, "b.jpg");
    let job = |a: &App, n: &str, to: &str| Job { path: a.dir.join(n).to_string_lossy().into(), edits: a.edits(n), to: a.dir.join(to).to_string_lossy().into() };
    a.run("crop.set", json!({ "rect": [0, 0, 0.5, 0.5] }));
    let jobs = vec![job(&a, "a.jpg", "one.png"), job(&a, "b.jpg", "a.jpg")];
    let before = std::fs::read(a.dir.join("a.jpg")).unwrap();
    a.send(Ask::Export { jobs, params: json!({ "format": "png", "longEdge": 150 }) });
    while a.exported.len() < 2 {
        a.settle();
    }
    assert_eq!((&a.exported[0]["ok"], &a.exported[1]["ok"], &a.exported[1]["last"]), (&json!(true), &json!(false), &json!(true)));
    assert_eq!(std::fs::read(a.dir.join("a.jpg")).unwrap(), before);
    let png = std::fs::read(a.dir.join("one.png")).unwrap();
    // the header's width and height
    assert_eq!((&png[16..20], &png[20..24]), (&150u32.to_be_bytes()[..], &100u32.to_be_bytes()[..]));
}

#[test]
fn presets_are_drawn_small_on_the_edits_and_only_when_they_changed() {
    let mut a = App::new("glimpses");
    let ids: Vec<String> = a.lists["presets"].as_array().unwrap().iter().take(3).map(|p| p["id"].as_str().unwrap().into()).collect();
    let ask = |a: &mut App| {
        a.send(Ask::Glimpses { presets: ids.clone(), amount: 100.0, edge: 100 });
        a.settle();
        std::mem::take(&mut a.glimpses)
    };
    let first = ask(&mut a);
    assert_eq!(first.iter().map(|g| &g.0).collect::<Vec<_>>(), ids.iter().collect::<Vec<_>>());
    assert!(first[0].1 != first[1].1);
    assert_eq!(a.state["edited"], json!(false));
    assert!(ask(&mut a).is_empty());
    a.run("photo.rotateRight", json!({}));
    let turned = ask(&mut a);
    assert_eq!(turned.len(), ids.len());
    assert!(turned[0].1 != first[0].1);
}

#[test]
fn the_history_says_what_each_step_set_and_a_version_when_it_was_made() {
    let mut a = App::new("steps");
    a.run("develop.set", json!({ "control": "vignette.amount", "value": -18 }));
    a.run("develop.set", json!({ "control": "effects.texture", "value": 14 }));
    assert_eq!(a.state["changes"], json!(["", "\u{2212}18", "+14"]));
    a.run("edit.undo", json!({}));
    a.run("develop.set", json!({ "control": "light.exposure", "value": 0.5 }));
    assert_eq!(a.state["changes"][2], json!("+0.50"));
    a.run("version.create", json!({ "name": "one" }));
    let made = a.state["versions"][0]["created"].clone();
    assert!(made.as_str().is_some_and(|t| t.len() > 10));
    std::thread::sleep(std::time::Duration::from_millis(1100));
    a.open("a.jpg");
    assert_eq!(a.state["versions"][0]["created"], made);
}

#[test]
fn a_sliders_strip_shows_what_it_does_and_every_one_asked_for_comes() {
    let mut a = App::new("tracks");
    let ask = |a: &mut App, ids: &[&str]| {
        a.send(Ask::Tracks { controls: ids.iter().map(|s| s.to_string()).collect(), w: 90, h: 10 });
        a.settle();
        std::mem::take(&mut a.glimpses)
    };
    // (nothing is graded, so balance changes nothing; its strip comes all the same)
    let got = ask(&mut a, &["light.exposure", "grading.balance"]);
    assert_eq!(got[0].0, "track:light.exposure");
    let light = |i: usize| got[0].1[i][..3].iter().map(|v| u32::from(*v)).sum::<u32>();
    assert!(light(0) < light(45) && light(45) < light(89), "{} {} {}", light(0), light(45), light(89));
    assert_eq!(got[1].1.len(), 90 * 10);
    // moving the slider itself changes nothing of its strip; another one does
    a.run("develop.set", json!({ "control": "light.exposure", "value": 1 }));
    assert!(ask(&mut a, &["light.exposure"]).is_empty());
    a.run("develop.set", json!({ "control": "color.saturation", "value": -100 }));
    assert_eq!(ask(&mut a, &["light.exposure"]).len(), 1);
}

#[test]
fn a_masks_strip_is_taken_from_under_it() {
    let mut a = App::new("mask-tracks");
    let ask = |a: &mut App, ids: &[&str]| {
        a.send(Ask::Tracks { controls: ids.iter().map(|s| s.to_string()).collect(), w: 60, h: 8 });
        a.settle();
        std::mem::take(&mut a.glimpses)
    };
    a.run("mask.add", json!({ "kind": "radial", "center": [0.2, 0.3], "tip": [0.24, 0.3], "ry": 0.03 }));
    let id = format!("mask:{}", a.state["mask"]);
    let one = ask(&mut a, &["mask.exposure", &id, "mask.texture"]);
    assert_eq!(one.len(), 3);
    let light = |i: usize| one[0].1[i][..3].iter().map(|v| u32::from(*v)).sum::<u32>();
    assert!(light(0) < light(30) && light(30) < light(59));
    // what it covers: some of the photo, not all
    let white = one[1].1.iter().filter(|p| p[0] > 200).count();
    assert!(white > 0 && white < one[1].1.len() / 4);
    // the mask moved to another part of the photo, so did the strip
    a.run("mask.shape", json!({ "center": [0.8, 0.7], "tip": [0.84, 0.7], "part": 0 }));
    let two = ask(&mut a, &["mask.exposure"]);
    assert_eq!(two.len(), 1);
    assert_ne!(one[0].1, two[0].1);
}
