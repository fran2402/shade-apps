//! What must hold for the two engines to be one document.

use super::*;

fn studio(paper: &str) -> Studio {
    let mut s = Studio::new();
    s.create(&json!({ "width": 400, "height": 300, "dpi": 72, "background": paper })).unwrap();
    s
}

fn go(s: &mut Studio, what: &str, a: Value) -> Value {
    s.ask(what, &a).unwrap_or_else(|e| panic!("{what} {a}: {e}"))
}

fn pull(s: &mut Studio, from: [f64; 2], to: [f64; 2]) {
    go(s, "press", json!({ "x": from[0], "y": from[1], "tol": 4 }));
    for i in 1..=6 {
        let k = f64::from(i) / 6.0;
        go(s, "drag", json!({ "x": from[0] + (to[0] - from[0]) * k, "y": from[1] + (to[1] - from[1]) * k }));
    }
    go(s, "release", json!({ "x": to[0], "y": to[1], "count": 1 }));
}

fn shot(s: &mut Studio) -> Vec<u8> {
    s.draw_canvas(&View { x: 0.0, y: 0.0, scale: 1.0, w: 400, h: 300 }).unwrap().rgba
}

fn at(px: &[u8], x: usize, y: usize) -> [u8; 4] {
    px[(y * 400 + x) * 4..][..4].try_into().unwrap()
}

fn rectangle(s: &mut Studio) {
    go(s, "tool", json!({ "name": "rectangle" }));
    go(s, "color", json!({ "which": "fill", "value": "#ff0000" }));
    go(s, "color", json!({ "which": "stroke" }));
    pull(s, [100.0, 100.0], [200.0, 180.0]);
}

fn kinds(s: &mut Studio) -> Vec<String> {
    s.state()["layers"].as_array().unwrap().iter().map(|l| l["kind"].as_str().unwrap().into()).collect()
}

#[test]
fn a_shape_is_a_layer_and_one_step() {
    let mut s = studio("white");
    let steps = s.p.active().unwrap().history.past_len();
    rectangle(&mut s);
    assert_eq!(kinds(&mut s), ["vector", "pixels"]);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1);
    let px = shot(&mut s);
    assert_eq!(at(&px, 150, 140), [255, 0, 0, 255]);
    assert_eq!(at(&px, 90, 140), [255; 4]);
    go(&mut s, "undo", json!({}));
    assert_eq!(kinds(&mut s), ["pixels"]);
    assert_eq!(at(&shot(&mut s), 150, 140), [255; 4]);
    go(&mut s, "redo", json!({}));
    assert_eq!(at(&shot(&mut s), 150, 140), [255, 0, 0, 255]);
}

#[test]
fn a_vector_layer_moves_and_is_seen_the_same_by_both_engines() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "tool", json!({ "name": "move" }));
    pull(&mut s, [150.0, 140.0], [250.0, 160.0]);
    let px = shot(&mut s);
    assert_eq!(at(&px, 250, 160), [255, 0, 0, 255]);
    assert_eq!(at(&px, 110, 110), [255; 4]);
    let whole = photocraft_compose::render(&s.p.active().unwrap().doc, Rect::from_xywh(0, 0, 400, 300));
    for (x, y) in [(250, 160), (110, 110), (205, 125), (295, 195)] {
        let theirs = whole.px[y * 400 + x].map(|v| (v * 255.0).round() as i32);
        let ours = at(&px, x, y).map(i32::from);
        assert!(theirs.iter().zip(ours).all(|(a, b)| (a - b).abs() <= 2), "at {x},{y}: {theirs:?} and {ours:?}");
    }
}

#[test]
fn art_is_still_art_after_saving() {
    let dir = std::env::temp_dir().join(format!("shade-studio-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    for end in ["pcraft", "psd"] {
        let file = dir.join(format!("a.{end}")).to_string_lossy().into_owned();
        let mut s = studio("white");
        rectangle(&mut s);
        assert!(s.dirty());
        s.save(Some(&file), &json!({})).unwrap();
        assert!(!s.dirty());
        let mut t = Studio::new();
        t.open(&file, &json!({})).unwrap();
        assert_eq!(kinds(&mut t), ["vector", "pixels"], "{end}");
        let id = t.state()["layers"][0]["id"].clone();
        go(&mut t, "choose", json!({ "id": id }));
        let objects = t.state()["objects"].clone();
        assert_eq!(objects.as_array().unwrap().len(), 1, "{end}");
        go(&mut t, "object", json!({ "id": objects[0]["id"] }));
        go(&mut t, "color", json!({ "which": "fill", "value": "#0000ff" }));
        assert_eq!(at(&shot(&mut t), 150, 140), [0, 0, 255, 255], "{end}");
    }
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_stroke_looks_the_same_while_it_is_drawn_and_after() {
    let mut s = studio("white");
    go(&mut s, "color", json!({ "which": "front", "value": "#208040" }));
    for (tool, options) in [("brush", json!({ "smoothing": 0 })), ("burn", json!({})), ("eraser", json!({}))] {
        go(&mut s, "tool", json!({ "name": tool }));
        for (k, v) in options.as_object().unwrap() {
            go(&mut s, "opt", json!({ "key": k, "value": v }));
        }
        let before = shot(&mut s);
        go(&mut s, "press", json!({ "x": 60, "y": 60, "at": [60, 60] }));
        go(&mut s, "ink", json!({ "x": 200, "y": 160, "at": [[90, 70], [140, 110], [200, 160]] }));
        let live = shot(&mut s);
        go(&mut s, "release", json!({ "x": 200, "y": 160 }));
        let after = shot(&mut s);
        assert!(before != live, "{tool} shows nothing");
        // (what works on what it has done itself gets its last dabs at the release)
        let end = |i: usize| tool == "burn" && ((i / 4 % 400) as f64 - 200.0).hypot((i / 1600) as f64 - 160.0) < 90.0;
        let off = live.iter().zip(&after).enumerate().filter(|(i, _)| !end(*i)).map(|(_, (a, b))| a.abs_diff(*b)).max().unwrap();
        assert!(off <= 2, "{tool}: off by {off}");
    }
}

#[test]
fn painting_beside_a_shape_makes_a_layer_for_it() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "tool", json!({ "name": "brush" }));
    pull(&mut s, [20.0, 20.0], [60.0, 20.0]);
    assert_eq!(kinds(&mut s), ["pixels", "vector", "pixels"]);
    go(&mut s, "tool", json!({ "name": "burn" }));
    let id = s.state()["layers"][1]["id"].clone();
    go(&mut s, "choose", json!({ "id": id }));
    assert!(s.ask("press", &json!({ "x": 150, "y": 140 })).unwrap_err().contains("pixel layer"));
}

#[test]
fn typing_is_one_step() {
    let mut s = studio("white");
    let steps = s.p.active().unwrap().history.past_len();
    go(&mut s, "tool", json!({ "name": "text" }));
    go(&mut s, "press", json!({ "x": 60, "y": 90, "tol": 4 }));
    go(&mut s, "release", json!({ "x": 60, "y": 90, "count": 1 }));
    for c in ["S", "h", "a", "d", "e"] {
        go(&mut s, "type", json!({ "text": c }));
    }
    go(&mut s, "key", json!({ "key": "escape" }));
    assert_eq!(kinds(&mut s), ["vector", "pixels"]);
    assert!(s.p.active().unwrap().history.past_len() <= steps + 2);
    let id = s.state()["objects"][0]["name"].clone();
    assert!(id.as_str().unwrap().contains("Shade"), "{id}");
    assert_eq!(s.state()["layers"][0]["name"], "Shade");
    let id = s.state()["objects"][0]["id"].clone();
    go(&mut s, "object", json!({ "id": id }));
    let art = s.state()["art"].clone();
    assert_eq!((&art["text"]["size"], &art["fill"]), (&json!(21.0), &json!("#8a93a3")));
    // text that was never written leaves nothing
    let steps = s.p.active().unwrap().history.past_len();
    go(&mut s, "none", json!({}));
    go(&mut s, "press", json!({ "x": 200, "y": 200, "tol": 4 }));
    go(&mut s, "release", json!({ "x": 200, "y": 200, "count": 1 }));
    go(&mut s, "key", json!({ "key": "escape" }));
    assert_eq!(s.state()["objects"].as_array().unwrap().len(), 1);
    assert!(s.p.active().unwrap().history.past_len() <= steps + 1);
}

#[test]
fn a_dragged_slider_is_one_step() {
    let mut s = studio("white");
    rectangle(&mut s);
    let steps = s.p.active().unwrap().history.past_len();
    for v in [0.9, 0.6, 0.3] {
        go(&mut s, "run", json!({ "id": "layer.setProps", "params": { "opacity": v }, "again": true }));
    }
    go(&mut s, "still", json!({}));
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1);
    assert_eq!(s.state()["layer"]["opacity"], 30.0);
    // the next one stands by itself
    go(&mut s, "run", json!({ "id": "layer.setProps", "params": { "opacity": 1.0 }, "again": true }));
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 2);
}

#[test]
fn pixels_are_moved_sized_and_selected() {
    let mut s = studio("transparent");
    go(&mut s, "color", json!({ "which": "front", "value": "#ff0000" }));
    go(&mut s, "tool", json!({ "name": "rect" }));
    pull(&mut s, [50.0, 50.0], [100.0, 100.0]);
    assert_eq!(s.state()["picked"], json!([50, 50, 50, 50]));
    go(&mut s, "run", json!({ "id": "edit.fill", "params": { "color": "#ff0000" } }));
    go(&mut s, "none", json!({}));
    go(&mut s, "tool", json!({ "name": "move" }));
    pull(&mut s, [75.0, 75.0], [175.0, 75.0]);
    assert_eq!(s.state()["window"]["frame"], json!([150.0, 50.0, 200.0, 100.0]));
    pull(&mut s, [200.0, 100.0], [250.0, 150.0]);
    let px = shot(&mut s);
    assert_eq!(at(&px, 240, 140), [255, 0, 0, 255]);
    assert_eq!(at(&px, 75, 75)[3], 0);
}

#[test]
fn an_effect_is_set_by_what_it_says() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "run", json!({ "id": "layer.layerStyle.dropShadow", "params": { "opacity": 60, "distance": 12, "size": 8, "spread": 20 } }));
    go(&mut s, "run", json!({ "id": "layer.layerStyle.stroke", "params": { "size": 4, "position": "outside", "color": "#00ff00" } }));
    go(&mut s, "run", json!({ "id": "layer.layerStyle.bevelEmboss", "params": {} }));
    let effects = s.state()["layer"]["effects"].as_array().unwrap().clone();
    assert_eq!(effects.len(), 3);
    for (i, e) in effects.iter().enumerate() {
        // put back what it says, and nothing changes
        go(&mut s, "effect", json!({ "index": i, "params": e["params"] }));
        assert_eq!(s.state()["layer"]["effects"][i], *e);
    }
    let shadow = effects.iter().position(|e| e["key"] == "dropShadow").unwrap();
    assert_eq!(effects[shadow]["params"]["opacity"], 60.0);
    assert_eq!(effects[shadow]["params"]["spread"], 20.0);
    go(&mut s, "effect", json!({ "index": shadow, "params": { "size": 30 } }));
    assert_eq!(s.state()["layer"]["effects"][shadow]["params"]["size"], 30.0);
    assert_eq!(s.state()["layer"]["effects"][shadow]["params"]["distance"], 12.0);
    go(&mut s, "effect", json!({ "index": shadow, "params": { "enabled": false } }));
    assert_eq!(s.state()["layer"]["effects"][shadow]["on"], false);
    go(&mut s, "effect", json!({ "index": shadow, "remove": true }));
    assert_eq!(s.state()["layer"]["effects"].as_array().unwrap().len(), 2);
}

/// What the panel offers, with the names it uses for the values.
#[test]
fn everything_offered_can_be_done() {
    let offers = include_str!("offers.json");
    let offers: Value = shade_office_bridge::serde_json::from_str(offers).unwrap();
    let mut s = studio("white");
    go(&mut s, "color", json!({ "which": "front", "value": "#c04020" }));
    go(&mut s, "tool", json!({ "name": "brush" }));
    pull(&mut s, [60.0, 60.0], [300.0, 220.0]);
    for (group, list) in offers.as_object().unwrap() {
        for o in list.as_array().unwrap() {
            let id = o["id"].as_str().unwrap();
            if group == "looks" {
                continue;
            }
            let steps = s.p.active().unwrap().history.past_len();
            let mut p = Map::new();
            for c in o["set"].as_array().into_iter().flatten() {
                if c.get("at").is_some() {
                    continue;
                }
                p.insert(c["key"].as_str().unwrap().into(), c["rest"].clone());
            }
            go(&mut s, "run", json!({ "id": id, "params": p }));
            if group == "adjustments" {
                let kind = id.rsplit('.').next().unwrap();
                let a = s.state()["layer"]["adjustment"].clone();
                assert_eq!(a["kind"], kind);
                for c in o["set"].as_array().into_iter().flatten() {
                    assert!(a["params"].get(c["key"].as_str().unwrap()).is_some(), "{id} has no {}: {a}", c["key"]);
                }
            }
            if s.p.active().unwrap().history.past_len() > steps {
                go(&mut s, "undo", json!({}));
            }
            let want = Want { key: "glimpse:x".into(), arg: json!({ "id": id, "params": o["show"], "size": 64 }) };
            assert!(s.draw(&[&want])[0].is_some());
        }
    }
}

/// Two shapes chosen on a vector layer, over pixels with something on them.
fn furnished() -> Studio {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "brush" }));
    go(&mut s, "color", json!({ "which": "front", "value": "#3366cc" }));
    pull(&mut s, [40.0, 40.0], [300.0, 200.0]);
    s
}

/// Everything that can be found by its name does what it says, or says why it can't. (Writes what each
/// one answered to $EVERY; those that can never work here belong in every.not.)
#[test]
fn every_command_that_is_offered_answers() {
    let mut out = String::new();
    let mut wrong = vec![];
    for shapes in [false, true] {
        let laid = |shapes: bool| {
            let mut s = furnished();
            if shapes {
                rectangle(&mut s);
                pull(&mut s, [160.0, 150.0], [260.0, 240.0]);
                go(&mut s, "tool", json!({ "name": "move" }));
                go(&mut s, "all", json!({}));
            }
            s
        };
        let mut s = laid(shapes);
        let base = s.revision();
        for c in s.every() {
            let id = c["id"].as_str().unwrap();
            if id.starts_with("vec:") != shapes && !(shapes && id.starts_with("fx:")) || id.starts_with("fx:") && !shapes {
                continue;
            }
            let (what, id) = id.split_once(':').unwrap_or(("run", id));
            let t = std::time::Instant::now();
            let r = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| s.ask(what, &json!({ "id": id, "params": {} }))));
            let ms = t.elapsed().as_millis();
            let said = match &r {
                Ok(Ok(_)) => "ok".to_string(),
                Ok(Err(e)) => format!("NO {e}"),
                Err(_) => "PANIC".to_string(),
            };
            // what is still to be said has a control to say it with
            let asks = c["set"].as_array().unwrap().iter().any(|c| c["rest"].is_null());
            if r.is_err() || !asks && ["missing `", "is required", "must be", ": give ", ": pass "].iter().any(|w| said.contains(w)) {
                wrong.push(format!("{what}:{id}: {said}"));
            }
            out += &format!("{what}:{id}\t{}\t{ms}\t{}\t{said}\n", c["can"], c["set"].as_array().unwrap().len());
            if s.revision() != base || r.is_err() || shapes {
                s = laid(shapes);
            }
        }
    }
    if let Ok(p) = std::env::var("EVERY") {
        std::fs::write(p, out).unwrap();
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

fn pixels(s: &mut Studio, tool: &str, opts: Value) -> bool {
    go(s, "tool", json!({ "name": tool }));
    for (k, v) in opts.as_object().unwrap() {
        go(s, "opt", json!({ "key": k, "value": v }));
    }
    let was = shot(s);
    pull(s, [120.0, 90.0], [220.0, 160.0]);
    was != shot(s)
}

#[test]
fn the_newer_brushes_change_pixels_in_one_step() {
    for tool in ["mend", "tint", "mixer", "pattern", "liquify", "past", "brush"] {
        let mut s = furnished();
        go(&mut s, "color", json!({ "which": "front", "value": "#cc3311" }));
        go(&mut s, "tool", json!({ "name": tool }));
        if tool == "mend" {
            go(&mut s, "press", json!({ "x": 60, "y": 60, "alt": true }));
            go(&mut s, "release", json!({ "x": 60, "y": 60 }));
        }
        let steps = s.p.active().unwrap().history.past_len();
        let set = if tool == "brush" { json!({ "scatter": 80, "angle": 30, "roundness": 40, "symmetry": "vertical" }) } else { json!({}) };
        assert!(pixels(&mut s, tool, set), "{tool} did nothing");
        assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1, "{tool}");
        if tool == "brush" {
            let px = shot(&mut s);
            assert!((0..300).any(|y| (0..100).any(|x| at(&px, 399 - x, y) == [0xcc, 0x33, 0x11, 255])), "the other side is drawn as well");
        }
        go(&mut s, "undo", json!({}));
    }
}

#[test]
fn what_is_selected_is_patched_and_carried() {
    for tool in ["patch", "carry"] {
        let mut s = furnished();
        go(&mut s, "run", json!({ "id": "select.rect", "params": { "x": 100, "y": 60, "width": 60, "height": 60 } }));
        assert!(pixels(&mut s, tool, json!({})), "{tool} did nothing");
    }
}

#[test]
fn corners_clicked_one_by_one_select() {
    let mut s = furnished();
    go(&mut s, "tool", json!({ "name": "poly" }));
    for (x, y) in [(50, 50), (150, 50), (150, 150), (50, 150)] {
        go(&mut s, "press", json!({ "x": x, "y": y, "tol": 4 }));
        go(&mut s, "release", json!({ "x": x, "y": y, "count": 1 }));
        go(&mut s, "hover", json!({ "x": x + 5, "y": y }));
    }
    assert_eq!(s.state()["window"]["sketch"]["line"].as_array().unwrap().len(), 5);
    go(&mut s, "key", json!({ "key": "return" }));
    assert_eq!(s.state()["picked"], json!([50, 50, 100, 100]));
}

#[test]
fn a_corner_pulled_with_ctrl_distorts_and_layers_line_up() {
    let mut s = furnished();
    go(&mut s, "run", json!({ "id": "layer.new.layer" }));
    go(&mut s, "run", json!({ "id": "select.rect", "params": { "x": 100, "y": 100, "width": 100, "height": 100 } }));
    go(&mut s, "run", json!({ "id": "edit.fill", "params": { "contents": "color", "color": "#00aa00" } }));
    go(&mut s, "none", json!({}));
    go(&mut s, "tool", json!({ "name": "move" }));
    // five pixels beside the middle: it stops in the middle
    go(&mut s, "press", json!({ "x": 150, "y": 150, "tol": 6 }));
    go(&mut s, "drag", json!({ "x": 198, "y": 150, "tol": 6 }));
    let sketch = s.state()["window"]["sketch"].clone();
    assert_eq!(sketch["guides"][0]["a"][0], json!(200.0));
    assert_eq!(sketch["note"]["text"], json!("dX: 50 px\ndY: 0 px"));
    go(&mut s, "release", json!({ "x": 198, "y": 150 }));
    assert_eq!(s.state()["layer"]["box"], json!([150, 100, 100, 100]));
    go(&mut s, "press", json!({ "x": 250, "y": 200, "tol": 6 }));
    go(&mut s, "drag", json!({ "x": 300, "y": 260, "ctrl": true, "tol": 6 }));
    go(&mut s, "release", json!({ "x": 300, "y": 260, "ctrl": true }));
    let px = shot(&mut s);
    assert_eq!(at(&px, 280, 235), [0, 0xaa, 0, 255]);
    assert_ne!(at(&px, 245, 102), at(&px, 280, 235).map(|v| v ^ 1));
}

#[test]
fn the_newer_shape_tools_draw_shapes() {
    for tool in ["spiral", "arc", "grid", "web", "blob", "stroke"] {
        let mut s = studio("white");
        go(&mut s, "color", json!({ "which": "fill", "value": "#ff0000" }));
        go(&mut s, "color", json!({ "which": "stroke", "value": "#000000" }));
        assert!(pixels(&mut s, tool, json!({})), "{tool} drew nothing");
        assert_eq!(kinds(&mut s)[0], "vector", "{tool}");
    }
}

#[test]
fn a_shape_takes_a_gradient_from_the_tool() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "vec", json!({ "id": "paint.setFill", "params": { "gradient": { "kind": "linear", "stops": [{ "offset": 0, "color": "#ff0000" }, { "offset": 1, "color": "#0000ff" }] } } }));
    go(&mut s, "tool", json!({ "name": "gradient" }));
    pull(&mut s, [150.0, 100.0], [150.0, 180.0]);
    let px = shot(&mut s);
    assert!(at(&px, 150, 105)[0] > 200 && at(&px, 150, 175)[2] > 200, "{:?} {:?}", at(&px, 150, 105), at(&px, 150, 175));
    assert_eq!(kinds(&mut s), ["vector", "pixels"]);
    assert_eq!(s.state()["art"]["gradient"]["stops"][1][1], "#0000ff");
    go(&mut s, "fx", json!({ "id": "distort.roughen", "params": { "size": 10 } }));
    assert_eq!(s.state()["art"]["fx"].as_array().unwrap().len(), 1);
    go(&mut s, "vec", json!({ "id": "effect.remove", "params": { "index": 0 } }));
    assert_eq!(s.state()["art"]["fx"].as_array().unwrap().len(), 0);
    assert!(looks::tip(&json!({ "name": "Hard Round", "w": 120, "h": 40 })).unwrap().rgba.iter().any(|v| *v > 200));
}

/// What the panels offer is taken by the engine as it is written there, and does something.
#[test]
fn every_offer_is_taken() {
    let all: Value = shade_office_bridge::serde_json::from_str(include_str!("offers.json")).unwrap();
    let mut wrong = vec![];
    let filled = |set: &Value| {
        let mut p = json!({});
        for c in set.as_array().unwrap() {
            let (k, v) = (c["key"].as_str().unwrap(), &c["rest"]);
            match &c["at"] {
                Value::Null if v.is_null() => {}
                Value::Null => p[k] = v.clone(),
                Value::Number(n) => {
                    if !p[k].is_array() {
                        p[k] = json!([0, 0, 0, 0, 0, 0, 0, 0]);
                    }
                    p[k][n.as_u64().unwrap() as usize] = v.clone();
                }
                n => p[k][n.as_str().unwrap()] = v.clone(),
            }
        }
        // as many as there are of them
        for (k, l) in p.as_object_mut().unwrap() {
            if let Some(l) = l.as_array_mut() {
                l.truncate(if k.starts_with("hsl") { 8 } else if k == "shadows" || k == "midtones" || k == "highlights" { 3 } else { 4 });
            }
        }
        p
    };
    for (kind, list) in all.as_object().unwrap() {
        // (those for shapes have a test of their own)
        if kind == "looks" {
            continue;
        }
        for o in list.as_array().unwrap() {
            let mut s = furnished();
            let id = o["id"].as_str().unwrap();
            for p in [&o["show"], &o["start"]] {
                if !p.is_null()
                    && let Err(e) = s.ask("run", &json!({ "id": id, "params": p }))
                {
                    wrong.push(format!("{id} shown: {e}"));
                }
            }
            let mut s = furnished();
            let set = filled(&o["set"]);
            let r = if kind == "adjustments" {
                go(&mut s, "run", json!({ "id": id }));
                s.ask("run", &json!({ "id": "layer.setAdjustment", "params": set }))
            } else {
                s.ask("run", &json!({ "id": id, "params": set }))
            };
            if let Err(e) = r {
                wrong.push(format!("{id}: {e}"));
            }
            if let Some(l) = o["live"].as_str() {
                let mut s = furnished();
                if let Err(e) = s.ask("run", &json!({ "id": l, "params": filled(&o["set"]) })) {
                    wrong.push(format!("{l}: {e}"));
                }
            }
        }
    }
    assert!(wrong.is_empty(), "{}", wrong.join("\n"));
}

/// Trying again starts from the shapes that were chosen, though the last trial put others in their place.
#[test]
fn a_trial_on_shapes_can_be_changed() {
    let mut s = studio("white");
    rectangle(&mut s);
    let what = json!({ "id": "object.path.offsetPath", "params": { "offset": 10 }, "again": true });
    go(&mut s, "vec", what.clone());
    let first = s.state()["objects"].to_string();
    go(&mut s, "vec", what.clone());
    go(&mut s, "vec", what);
    assert_eq!(s.state()["objects"].to_string().len(), first.len());
    go(&mut s, "untry", json!({}));
    go(&mut s, "fx", json!({ "id": "distort.roughen", "params": { "size": 5 }, "again": true }));
    go(&mut s, "fx", json!({ "id": "distort.roughen", "params": { "size": 9 }, "again": true }));
    assert_eq!(s.state()["art"]["fx"].as_array().unwrap().len(), 1);
}

/// Several vector layers go into one SVG, in their places; pixels are said to be left out.
#[test]
fn an_svg_has_every_vector_layer() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "vec", json!({ "id": "paint.setFill", "params": { "gradient": { "kind": "linear", "stops": [{ "offset": 0, "color": "#ff0000" }, { "offset": 1, "color": "#0000ff" }] } } }));
    go(&mut s, "fresh", json!({}));
    assert_eq!(kinds(&mut s), ["vector", "vector", "pixels"]);
    assert_eq!(s.state()["objects"].as_array().unwrap().len(), 0);
    go(&mut s, "vec", json!({ "id": "shape.ellipse", "params": { "x": 10, "y": 20, "width": 30, "height": 40 } }));
    assert_eq!(kinds(&mut s), ["vector", "vector", "pixels"]);
    let path = std::env::temp_dir().join(format!("studio-two-{}.svg", std::process::id()));
    let r = go(&mut s, "export", json!({ "path": path.to_str().unwrap() }));
    assert_eq!(r["warnings"][0], "one layer of pixels is left out");
    let art = vectorcraft_svg::import(&std::fs::read_to_string(&path).unwrap()).unwrap();
    std::fs::remove_file(&path).unwrap();
    let b = vectorcraft_render::drawn_bounds(&art, &art.layers[0]).unwrap();
    assert!((b.x0 - 10.0).abs() < 2.0 && (b.y0 - 20.0).abs() < 2.0, "{b:?}");
}

/// Shown alone, the shapes stand on nothing; the document isn't changed by it.
#[test]
fn shapes_can_be_seen_alone() {
    let mut s = studio("white");
    rectangle(&mut s);
    let was = s.revision();
    go(&mut s, "solo", json!({ "on": true }));
    let px = shot(&mut s);
    let alone = (at(&px, 5, 5), at(&px, 150, 140));
    go(&mut s, "solo", json!({}));
    let px = shot(&mut s);
    assert_ne!(alone.0, at(&px, 5, 5));
    assert_eq!(alone.1, at(&px, 150, 140));
    assert_eq!(s.revision(), was);
}

/// Every thing in the libraries that are built in has a picture, and can be used.
#[test]
fn the_libraries_have_pictures() {
    let mut s = studio("white");
    rectangle(&mut s);
    let mut bad = vec![];
    let mut n = 0;
    for (kind, libs, lib, list) in [("style", "graphicStyle.libraries", "graphicStyle.library", "styles"), ("brush", "brush.libraries", "brush.library", "brushes"), ("symbol", "symbol.libraries", "symbol.library", "symbols")] {
        let all = go(&mut s, "peek", json!({ "id": libs }));
        for l in all["libraries"].as_array().unwrap() {
            let got = go(&mut s, "peek", json!({ "id": lib, "params": { "library": l["id"] } }));
            // (two of each: they are made alike)
            for x in got[list].as_array().unwrap().iter().take(2) {
                n += 1;
                let p = s.v.sample(&json!({ "kind": kind, "lib": l["id"], "name": x["name"], "w": 64, "h": 48 }));
                if !p.is_some_and(|p| p.rgba.iter().any(|v| *v > 0)) {
                    bad.push(format!("{kind} {} {}", l["id"], x["name"]));
                }
            }
        }
    }
    println!("{n} pictures");
    assert!(bad.is_empty(), "{}", bad.join("\n"));
}

/// The vector tools do what they are for, dragged or clicked.
#[test]
fn every_vector_tool_does_its_work() {
    let (a, b) = ([100.0, 80.0], [200.0, 180.0]);
    let mid = [150.0, 130.0];
    let mut idle = vec![];
    for (t, ways) in [
        ("turn", vec![(a, b)]), ("resize", vec![(a, b)]), ("rubpath", vec![(a, b)]), ("push", vec![(a, b)]), ("twirl", vec![(a, b)]), ("pinch", vec![(a, b)]), ("swell", vec![(a, b)]), ("scallop", vec![(a, b)]),
        ("spike", vec![(a, b)]), ("wrinkle", vec![(a, b)]), ("sketch", vec![(a, b)]), ("columns", vec![(a, b)]), ("stacked", vec![(a, b)]), ("bars", vec![(a, b)]), ("lines", vec![(a, b)]), ("areas", vec![(a, b)]),
        ("scattered", vec![(a, b)]), ("pie", vec![(a, b)]), ("radar", vec![(a, b)]), ("cutmirror", vec![(a, b)]), ("cutline", vec![(a, b)]), ("cutbox", vec![([130.0, 80.0], [170.0, 200.0])]), ("flare", vec![(a, b), (b, [240.0, 200.0])]),
        ("addpoint", vec![([150.0, 100.0], [150.0, 100.0])]), ("droppoint", vec![([100.0, 100.0], [100.0, 100.0])]), ("turnpoint", vec![([100.0, 100.0], [130.0, 60.0])]), ("bend", vec![([150.0, 100.0], [150.0, 60.0])]),
        ("mesh", vec![(mid, mid)]), ("paintarea", vec![(mid, mid)]), ("fillarea", vec![(mid, mid)]), ("dimension", vec![([100.0, 100.0], [100.0, 100.0]), ([200.0, 100.0], [200.0, 100.0]), ([150.0, 60.0], [150.0, 60.0])]), ("spray", vec![(a, b)]), ("connect", vec![([100.0, 140.0], [40.0, 40.0])]), ("blend", vec![(mid, mid), ([30.0, 40.0], [30.0, 40.0])]),
    ] {
        let mut s = studio("white");
        go(&mut s, "vec", json!({ "id": "shape.ellipse", "params": { "x": 20, "y": 30, "width": 20, "height": 20 } }));
        rectangle(&mut s);
        if t == "spray" {
            go(&mut s, "vec", json!({ "id": "symbol.addFromLibrary", "params": { "library": "basic-shapes" } }));
            let l = go(&mut s, "peek", json!({ "id": "symbol.list" }));
            go(&mut s, "vec", json!({ "id": "symbol.setCurrent", "params": { "name": l["symbols"][0]["name"] } }));
        }
        go(&mut s, "color", json!({ "which": "fill", "value": "#00aa00" }));
        let was = s.v.art().unwrap().clone();
        go(&mut s, "tool", json!({ "name": t }));
        for (p, q) in ways {
            pull(&mut s, p, q);
        }
        if *was == **s.v.art().unwrap() {
            idle.push(format!("{t} {}", s.state()["says"]));
        }
    }
    assert!(idle.is_empty(), "{}", idle.join("\n"));
}


/// Each effect for shapes can be used with its controls, changed, taken off, and has a picture.
#[test]
fn every_look_can_be_given_to_a_shape() {
    let offers: Value = shade_office_bridge::serde_json::from_str(include_str!("offers.json")).unwrap();
    let mut s = studio("white");
    rectangle(&mut s);
    let mut bad = vec![];
    for o in offers["looks"].as_array().unwrap() {
        let id = &o["id"].as_str().unwrap()[3..];
        let mut p = Map::new();
        for c in o["set"].as_array().unwrap() {
            p.insert(c["key"].as_str().unwrap().into(), c["rest"].clone());
        }
        p.extend(o["show"].as_object().unwrap().clone());
        if let Err(e) = s.ask("fx", &json!({ "id": id, "params": p })) {
            bad.push(e);
            continue;
        }
        assert_eq!(s.state()["art"]["fx"][0]["id"], id);
        for c in o["set"].as_array().unwrap() {
            if let Err(e) = s.ask("vec", &json!({ "id": "effect.setParams", "params": { "index": 0, "params": { c["key"].as_str().unwrap(): c["rest"] } } })) {
                bad.push(format!("{id} {}: {e}", c["key"]));
            }
        }
        go(&mut s, "vec", json!({ "id": "effect.setParams", "params": { "index": 0, "visible": false } }));
        assert_eq!(s.state()["art"]["fx"][0]["visible"], false, "{id}");
        go(&mut s, "vec", json!({ "id": "effect.remove", "params": { "index": 0 } }));
        if !s.v.sample(&json!({ "kind": "fx", "name": id, "params": p, "w": 80, "h": 58 })).is_some_and(|p| p.rgba.iter().any(|v| *v > 0)) {
            bad.push(format!("{id} has no picture"));
        }
    }
    assert!(bad.is_empty(), "{}", bad.join("\n"));
}

/// The colors of a drawing are found and changed wherever they are; its fills stand one over another.
#[test]
fn colors_and_fills_of_a_drawing() {
    let mut s = studio("white");
    rectangle(&mut s);
    let l = go(&mut s, "peek", json!({ "id": "recolor.colors" }));
    assert_eq!(l["colors"][0]["hex"], "#ff0000", "{l}");
    go(&mut s, "vec", json!({ "id": "recolor.apply", "params": { "map": [{ "from": [l["colors"][0]["key"]], "to": "#123456" }] } }));
    assert_eq!(s.state()["art"]["fill"], "#123456");
    // nothing chosen: all of the layer, and still nothing chosen after it; dragged, it is one step
    let one = s.state()["objects"][0]["id"].clone();
    go(&mut s, "none", json!({}));
    let steps = s.p.active().unwrap().history.past_len();
    for to in ["#223344", "#445566"] {
        go(&mut s, "vec", json!({ "id": "recolor.apply", "params": { "map": [{ "from": ["#123456"], "to": to }] }, "again": true }));
    }
    go(&mut s, "still", json!({}));
    assert_eq!((s.state()["art"]["count"].as_u64(), s.p.active().unwrap().history.past_len()), (Some(0), steps + 1));
    go(&mut s, "object", json!({ "id": one }));
    assert_eq!(s.state()["art"]["fill"], "#445566");
    go(&mut s, "vec", json!({ "id": "appearance.addStroke" }));
    let n = s.state()["art"]["stack"].as_array().unwrap().len();
    go(&mut s, "vec", json!({ "id": "appearance.setItem", "params": { "index": n - 1, "color": "#00ff00", "weight": 6, "opacity": 50 } }));
    let top = s.state()["art"]["stack"][n - 1].clone();
    assert_eq!((&top["color"], top["width"].as_f64(), top["opacity"].as_f64()), (&json!("#00ff00"), Some(6.0), Some(50.0)), "{top}");
    go(&mut s, "vec", json!({ "id": "appearance.moveItem", "params": { "from": n - 1, "to": n - 2 } }));
    assert_eq!(s.state()["art"]["stack"][n - 2]["color"], "#00ff00");
    go(&mut s, "vec", json!({ "id": "swatch.library.add", "params": { "library": "organic-fades", "names": ["Mist"], "apply": "fill" } }));
    assert_eq!(s.state()["art"]["count"], 1);
    for (id, p) in [("graphicStyle.new", json!({})), ("symbol.new", json!({})), ("symbol.place", json!({}))] {
        go(&mut s, "vec", json!({ "id": id, "params": p }));
    }
}

/// While a slider is dragged only the shapes change; kept it is one step, given up it is none.
#[test]
fn a_trial_on_shapes_is_one_step_or_none() {
    let mut s = studio("white");
    rectangle(&mut s);
    let (was, steps) = (s.revision(), s.p.active().unwrap().history.past_len());
    let fx = |s: &mut Studio, x: i32| go(s, "fx", json!({ "id": "stylize.dropShadow", "params": { "x": x, "y": 9 }, "again": true }));
    fx(&mut s, 5);
    fx(&mut s, 30);
    assert_eq!((s.revision(), s.state()["art"]["fx"].as_array().unwrap().len()), (was, 1));
    assert!(s.dirty());
    go(&mut s, "untry", json!({}));
    assert_eq!((s.revision(), s.state()["art"]["fx"].as_array().unwrap().len(), s.state()["art"]["count"].as_u64()), (was, 0, Some(1)));
    fx(&mut s, 5);
    fx(&mut s, 20);
    go(&mut s, "still", json!({}));
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1);
    assert_eq!(s.state()["art"]["fx"][0]["params"]["x"], 20);
    // anything else keeps it first
    fx(&mut s, 5);
    go(&mut s, "none", json!({}));
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 2);
    go(&mut s, "undo", json!({}));
    go(&mut s, "undo", json!({}));
    assert_eq!(s.p.active().unwrap().history.past_len(), steps);
}

fn write(s: &mut Studio, text: &str) {
    go(s, "tool", json!({ "name": "text" }));
    go(s, "press", json!({ "x": 60, "y": 90, "tol": 4 }));
    go(s, "release", json!({ "x": 60, "y": 90, "count": 1 }));
    go(s, "type", json!({ "text": text }));
}

fn vec(s: &mut Studio, id: &str, params: Value) -> Value {
    go(s, "vec", json!({ "id": id, "params": params }))
}

/// Letters that are marked while writing are the only ones that change.
#[test]
fn marked_letters_change_alone() {
    let mut s = studio("white");
    write(&mut s, "Shade");
    for _ in 0..2 {
        go(&mut s, "key", json!({ "key": "left", "shift": true }));
    }
    assert_eq!(s.state()["art"]["type"]["marked"], json!([3, 5]));
    vec(&mut s, "text.setStyle", json!({ "size": 60 }));
    vec(&mut s, "text.setFormat", json!({ "underline": true }));
    go(&mut s, "color", json!({ "which": "fill", "value": "#ff0000" }));
    let art = s.state()["art"].clone();
    assert_eq!((&art["type"]["marked"], &art["text"]["size"], &art["text"]["underline"]), (&json!([3, 5]), &json!(60.0), &json!(true)), "{art}");
    let id = art["id"].clone();
    let runs = go(&mut s, "peek", json!({ "id": "text.getRange", "params": { "id": id } }))["runs"].clone();
    assert_eq!((runs.as_array().unwrap().len(), &runs[0]["text"], &runs[0]["style"]["size"], &runs[1]["style"]["fill"]["color"]["r"]), (2, &json!("Sha"), &json!(21.0), &json!(1.0)), "{runs}");
}

/// What the text sections of the panel set, and that the state says it back.
#[test]
fn text_has_all_its_details() {
    let mut s = studio("white");
    write(&mut s, "Shade writes\nmore of it");
    go(&mut s, "key", json!({ "key": "escape" }));
    let id = s.state()["objects"][0]["id"].clone();
    go(&mut s, "object", json!({ "id": id }));
    for (k, v) in [
        ("kerning", json!("optical")), ("vScale", json!(120)), ("rotation", json!(10)), ("smallCaps", json!(true)), ("position", json!("superscript")), ("language", json!("de")), ("noBreak", json!(true)), ("leftIndent", json!(12)), ("firstLineIndent", json!(5)),
        ("spaceBefore", json!(4)), ("spaceAfter", json!(6)), ("list", json!("number")), ("number", json!("upperRoman")), ("listLevel", json!(2)), ("hyphenate", json!(true)), ("hyphenLimit", json!(2)), ("wordsLongerThan", json!(7)),
        ("wordSpacing", json!([70, 110, 150])), ("letterSpacing", json!([-5, 0, 10])), ("glyphScaling", json!([95, 100, 105])), ("autoLeading", json!(140)), ("singleWordJustification", json!("alignLeft")), ("romanHangingPunctuation", json!(true)),
        ("composer", json!("singleLine")),
    ] {
        vec(&mut s, "text.setFormat", json!({ k: v }));
    }
    vec(&mut s, "text.setStyle", json!({ "featureChanges": ["tnum", "dlig"], "justify": "center", "strokeWidth": 2 }));
    vec(&mut s, "text.tabs.set", json!({ "stops": [{ "position": 40, "align": "right", "leader": "." }] }));
    let art = s.state()["art"].clone();
    assert_eq!((&art["text"]["position"]["kind"], &art["text"]["features"], &art["para"]["list"]["number"], &art["para"]["tabs"][0]["position"]), (&json!("superscript"), &json!(["dlig", "tnum"]), &json!("upperRoman"), &json!(40.0)), "{art}");
    // a style made of it is put on again
    vec(&mut s, "charStyle.new", json!({ "name": "mine" }));
    vec(&mut s, "paraStyle.new", json!({ "name": "mine" }));
    vec(&mut s, "charStyle.apply", json!({ "name": "mine" }));
    vec(&mut s, "paraStyle.apply", json!({ "name": "mine", "clearOverrides": true }));
    assert_eq!(go(&mut s, "peek", json!({ "id": "paraStyle.list" }))["styles"][1]["name"], "mine");
    // in a box
    vec(&mut s, "type.convertToAreaType", json!({}));
    vec(&mut s, "text.areaOptions", json!({ "columns": 2, "gutter": 9, "inset": 3, "verticalAlign": "center", "firstBaseline": "capHeight", "fit": "autoHeight" }));
    assert_eq!(s.state()["art"]["type"]["area"]["columns"], 2);
    vec(&mut s, "text.areaOptions", json!({ "fit": "none", "width": 300, "columns": 1 }));
    vec(&mut s, "text.fitHeadline", json!({}));
    vec(&mut s, "type.convertToPointType", json!({}));
    vec(&mut s, "type.orientation.vertical", json!({}));
    vec(&mut s, "type.orientation.horizontal", json!({}));
    vec(&mut s, "type.insert", json!({ "char": "emDash" }));
    vec(&mut s, "type.smartPunctuation", json!({ "fractions": true, "spaces": true }));
    vec(&mut s, "text.convertListToText", json!({}));
}

/// Lining up, spacing, turning, outlines and mixing, as the panel sets them.
#[test]
fn shapes_line_up_and_keep_their_details() {
    let mut s = studio("white");
    rectangle(&mut s);
    pull(&mut s, [220.0, 40.0], [260.0, 90.0]);
    pull(&mut s, [300.0, 200.0], [330.0, 260.0]);
    vec(&mut s, "select.all", json!({}));
    let ids: Vec<Value> = s.state()["objects"].as_array().unwrap().iter().map(|o| o["id"].clone()).collect();
    vec(&mut s, "select.key", json!({ "id": ids[0] }));
    assert_eq!(s.state()["art"]["key"], ids[0]);
    vec(&mut s, "object.align", json!({ "vertical": "top", "to": "key" }));
    vec(&mut s, "object.distributeSpacing", json!({ "axis": "horizontal", "spacing": 12 }));
    vec(&mut s, "object.align", json!({ "horizontal": "outsideLeft", "to": "key" }));
    vec(&mut s, "select.key", json!({}));
    for p in [json!({ "horizontal": "left" }), json!({ "vertical": "bottom", "to": "artboard" })] {
        vec(&mut s, "object.distribute", p);
    }
    vec(&mut s, "object.pushTogether", json!({ "axis": "vertical", "spacing": 3 }));
    vec(&mut s, "object.transformEach", json!({ "scaleH": 80, "scaleV": 90, "relative": true, "rotate": 15, "reference": 0 }));
    vec(&mut s, "object.rotate", json!({ "angle": 30, "absolute": true }));
    vec(&mut s, "object.reflect", json!({ "axis": "vertical" }));
    vec(&mut s, "object.transformAgain", json!({}));
    vec(&mut s, "object.setBounds", json!({ "width": 90, "reference": 8, "proportional": true, "strokes": true, "corners": true }));
    vec(&mut s, "object.resetBoundingBox", json!({}));
    vec(&mut s, "paint.setStroke", json!({ "color": "#0000ff" }));
    vec(&mut s, "stroke.set", json!({ "weight": 3, "miterLimit": 7, "dash": [6, 2, 1, 2], "startArrow": "Circle", "arrowAlign": "tip" }));
    vec(&mut s, "stroke.set", json!({ "dashOffset": 2 }));
    vec(&mut s, "stroke.set", json!({ "alignDashes": true }));
    vec(&mut s, "stroke.setAdvanced", json!({ "arrowScale": [150, 80] }));
    vec(&mut s, "stroke.setAdvanced", json!({ "swapArrows": true }));
    vec(&mut s, "transparency.set", json!({ "blend": "Multiply", "isolate": true, "knockout": true }));
    vec(&mut s, "object.setPixelAligned", json!({ "on": true }));
    vec(&mut s, "object.stepAndRepeat", json!({ "rows": 2, "columns": 2, "gap": 4 }));
    vec(&mut s, "object.lock.unselected", json!({}));
    vec(&mut s, "object.unlockAll", json!({}));
    vec(&mut s, "object.hide", json!({}));
    vec(&mut s, "object.showAll", json!({}));
    vec(&mut s, "path.setFillRule", json!({ "rule": "evenOdd" }));
    for id in ["trim", "merge", "outline", "minusBack"] {
        vec(&mut s, &format!("object.pathfinder.{id}"), json!({}));
        go(&mut s, "undo", json!({}));
        vec(&mut s, "select.all", json!({}));
    }
}

fn block(s: &mut Studio, x: i32, y: i32, w: i32, h: i32, color: &str) -> u64 {
    go(s, "run", json!({ "id": "layer.new.layer" }));
    go(s, "run", json!({ "id": "select.rect", "params": { "x": x, "y": y, "width": w, "height": h } }));
    go(s, "run", json!({ "id": "edit.fill", "params": { "contents": "color", "color": color } }));
    go(s, "none", json!({}));
    s.p.active().unwrap().active_layer.unwrap().0
}

fn scratch(name: &str) -> std::path::PathBuf {
    let d = std::env::temp_dir().join(format!("studio-test-{}-{name}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

#[test]
fn a_moved_layer_stops_at_the_others() {
    let mut s = studio("white");
    block(&mut s, 20, 40, 40, 40, "#0000ff");
    block(&mut s, 100, 40, 40, 40, "#00ff00");
    block(&mut s, 250, 150, 40, 40, "#ff0000");
    go(&mut s, "tool", json!({ "name": "move" }));
    // to 3 px beside where the gap would be the same (40 px), and 2 px under the others' upper edge
    go(&mut s, "press", json!({ "x": 260, "y": 160, "tol": 8 }));
    go(&mut s, "drag", json!({ "x": 193, "y": 52, "tol": 8 }));
    go(&mut s, "release", json!({ "x": 193, "y": 52 }));
    let d = s.p.active().unwrap();
    let r = tools::extent(d.doc.layer(d.active_layer.unwrap()).unwrap());
    assert_eq!((r.x0, r.y0), (180, 40));
}

#[test]
fn copies_leave_for_other_programs() {
    let mut s = studio("transparent");
    block(&mut s, 20, 40, 40, 30, "#0000ff");
    go(&mut s, "copy", json!({}));
    let c = go(&mut s, "clip", json!({}));
    let png = std::fs::read(c["png"].as_str().unwrap()).unwrap();
    assert_eq!(&png[1..4], b"PNG");
    // width and height: only what has pixels
    assert_eq!([png[19], png[23]], [40, 30]);
    rectangle(&mut s);
    go(&mut s, "all", json!({}));
    go(&mut s, "copy", json!({}));
    assert!(go(&mut s, "clip", json!({}))["svg"].as_str().unwrap().contains("<svg"));
}

#[test]
fn boards_hold_shapes_and_leave_in_several_sizes() {
    let mut s = studio("white");
    go(&mut s, "run", json!({ "id": "layer.new.artboard", "params": { "rect": [0, 0, 180, 300], "name": "One", "exactFit": true } }));
    go(&mut s, "run", json!({ "id": "layer.new.artboard", "params": { "rect": [200, 0, 200, 300], "name": "Two", "exactFit": true } }));
    rectangle(&mut s);
    // the shape is in the board it was begun on, and not seen on the other
    let doc = s.p.active().unwrap().doc.clone();
    let (two, ..) = doc.artboards()[0];
    let LayerContent::Group(g) = &doc.layer(two).unwrap().content else { panic!() };
    assert_eq!(g.children.len(), 1);
    let px = shot(&mut s);
    assert_eq!(at(&px, 150, 140), [255, 0, 0, 255]);
    assert_eq!(at(&px, 190, 140), [255, 0, 0, 255], "seen between the boards");
    assert_ne!(at(&px, 199, 140), [255; 4]);
    let dir = scratch("boards");
    let r = go(&mut s, "exports", json!({ "dir": dir, "of": "boards", "sizes": [{ "format": "png", "scale": 1 }, { "format": "png", "scale": 2, "suffix": "@2x" }] }));
    assert_eq!(r["files"].as_array().unwrap().len(), 4);
    let big = std::fs::read(dir.join("One@2x.png")).unwrap();
    assert_eq!(u32::from_be_bytes(big[16..20].try_into().unwrap()), 360);
    // never over a file that is there
    go(&mut s, "exports", json!({ "dir": dir, "of": "boards", "sizes": [{ "format": "png", "scale": 1 }] }));
    assert!(dir.join("One 2.png").exists());
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn drawings_leave_as_ai_eps_and_dxf() {
    let mut s = studio("white");
    rectangle(&mut s);
    let dir = scratch("drawings");
    let r = go(&mut s, "exports", json!({ "dir": dir, "sizes": (["svg", "ai", "eps", "dxf"].map(|f| json!({ "format": f, "scale": 1 }))) }));
    for f in r["files"].as_array().unwrap() {
        assert!(std::fs::metadata(f.as_str().unwrap()).unwrap().len() > 200, "{f}");
    }
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn going_into_a_layer_and_back() {
    let mut s = studio("white");
    block(&mut s, 20, 40, 40, 30, "#0000ff");
    go(&mut s, "run", json!({ "id": "layer.smartObjects.convertToSmartObject" }));
    go(&mut s, "dive", json!({}));
    assert_eq!(s.state()["doc"]["deep"], true);
    go(&mut s, "run", json!({ "id": "image.adjustments.invert" }));
    go(&mut s, "rise", json!({ "keep": true }));
    assert_eq!(s.state()["doc"]["deep"], false);
    assert_eq!(at(&shot(&mut s), 30, 50), [255, 255, 0, 255]);
}

#[test]
fn a_mask_is_drawn_inside_its_shape() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "all", json!({}));
    let steps = s.p.active().unwrap().history.past_len();
    go(&mut s, "inside", json!({ "what": "newMask" }));
    assert_eq!(s.state()["inside"], "mask");
    go(&mut s, "tool", json!({ "name": "rectangle" }));
    go(&mut s, "color", json!({ "which": "fill", "value": "#ffffff" }));
    pull(&mut s, [100.0, 100.0], [150.0, 180.0]);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps);
    go(&mut s, "outside", json!({ "keep": true }));
    assert_eq!(s.state()["inside"], Value::Null);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1);
    let px = shot(&mut s);
    assert_eq!(at(&px, 120, 140), [255, 0, 0, 255]);
    assert_eq!(at(&px, 180, 140), [255; 4]);
}

#[test]
fn layers_become_an_animation() {
    let mut s = studio("white");
    block(&mut s, 20, 40, 40, 30, "#0000ff");
    let last = block(&mut s, 120, 40, 40, 30, "#ff0000");
    go(&mut s, "timing", json!({ "fps": 5, "stays": true, "holds": { last.to_string(): 3 } }));
    go(&mut s, "frame", json!({ "id": last }));
    let px = shot(&mut s);
    assert_eq!((at(&px, 30, 50), at(&px, 130, 50)), ([255; 4], [255, 0, 0, 255]));
    go(&mut s, "frame", json!({}));
    let dir = scratch("gif");
    let r = go(&mut s, "animate", json!({ "path": dir.join("a.gif") }));
    assert_eq!(r["frames"], 4);
    assert_eq!(&std::fs::read(dir.join("a.gif")).unwrap()[..3], b"GIF");
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn text_is_found_on_every_layer() {
    let mut s = studio("white");
    for y in [60.0, 160.0] {
        go(&mut s, "fresh", json!({}));
        go(&mut s, "tool", json!({ "name": "text" }));
        go(&mut s, "press", json!({ "x": 40, "y": y, "tol": 4 }));
        go(&mut s, "release", json!({ "x": 40, "y": y, "count": 1 }));
        go(&mut s, "type", json!({ "text": "old name" }));
        go(&mut s, "tool", json!({ "name": "move" }));
    }
    assert_eq!(go(&mut s, "swapText", json!({ "find": "old", "count": true }))["count"], 2);
    assert_eq!(go(&mut s, "swapText", json!({ "find": "old", "replace": "new" }))["count"], 2);
    assert_eq!(go(&mut s, "swapText", json!({ "find": "old", "count": true }))["count"], 0);
}

#[test]
fn a_file_for_every_row() {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "text" }));
    go(&mut s, "press", json!({ "x": 40, "y": 60, "tol": 4 }));
    go(&mut s, "release", json!({ "x": 40, "y": 60, "count": 1 }));
    go(&mut s, "type", json!({ "text": "Name" }));
    go(&mut s, "tool", json!({ "name": "move" }));
    go(&mut s, "all", json!({}));
    go(&mut s, "vec", json!({ "id": "variable.makeTextDynamic" }));
    let v = s.v.s.execute("variable.list", &json!({})).unwrap();
    println!(">> {v}");
    let name = v["variables"][0]["name"].as_str().unwrap().to_string();
    go(&mut s, "vec", json!({ "id": "dataset.import", "params": { "csv": format!("{name}\nAnna\nBo\n") } }));
    println!(">> {}", s.v.s.execute("dataset.list", &json!({})).unwrap());
    let steps = s.p.active().unwrap().history.past_len();
    let dir = scratch("rows");
    let r = go(&mut s, "rows", json!({ "dir": dir, "format": "png" }));
    let f: Vec<Vec<u8>> = r["files"].as_array().unwrap().iter().map(|f| std::fs::read(f.as_str().unwrap()).unwrap()).collect();
    assert_eq!(f.len(), 2);
    assert_ne!(f[0], f[1]);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn ways_of_looking_leave_the_document_alone() {
    let mut s = studio("white");
    block(&mut s, 20, 40, 40, 30, "#00ff00");
    rectangle(&mut s);
    let was = s.p.active().unwrap().history.past_len();
    go(&mut s, "look", json!({ "outline": true }));
    let px = shot(&mut s);
    assert_eq!((at(&px, 150, 140), at(&px, 30, 50)), ([255; 4], [255; 4]));
    go(&mut s, "look", json!({}));
    go(&mut s, "run", json!({ "id": "channel.setVisible", "params": { "channel": "red", "visible": false } }));
    assert_eq!(at(&shot(&mut s), 150, 140), [0, 0, 0, 255]);
    go(&mut s, "run", json!({ "id": "channel.setVisible", "params": { "channel": "composite", "visible": true } }));
    go(&mut s, "run", json!({ "id": "view.proofColors", "params": { "on": true } }));
    let green = at(&shot(&mut s), 30, 50);
    println!(">> green in print {green:?}");
    assert_ne!(green, [0, 255, 0, 255]);
    go(&mut s, "run", json!({ "id": "view.proofColors", "params": { "on": false } }));
    assert_eq!(at(&shot(&mut s), 30, 50), [0, 255, 0, 255]);
    let v = View { x: 0.0, y: 0.0, scale: 1.0, w: 400, h: 300 };
    assert_eq!(at(&s.draw_other("before", &v).unwrap().rgba, 30, 50), [255; 4]);
    assert_eq!(at(&s.draw_other("second", &v).unwrap().rgba, 30, 50), [0, 255, 0, 255]);
    assert_eq!(s.p.active().unwrap().history.past_len(), was);
    assert_eq!(go(&mut s, "histogram", json!({})).as_array().unwrap().len(), 4);
    println!(">> {}", go(&mut s, "check", json!({})));
}

#[test]
fn a_closed_document_leaves_nothing_and_a_template_starts_a_new_one() {
    let mut s = studio("white");
    rectangle(&mut s);
    let dir = scratch("template");
    let to = dir.join("deep/One.pcraft");
    go(&mut s, "keepTemplate", json!({ "path": to }));
    go(&mut s, "close", json!({}));
    assert!(s.p.active().is_none());
    assert!(!s.dirty());
    go(&mut s, "template", json!({ "path": to, "name": "One" }));
    assert!(s.path().is_none());
    assert_eq!(s.title(), "One");
    assert!(s.p.active().unwrap().doc.layers.len() > 1);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn a_brush_is_kept_with_its_settings() {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "brush" }));
    for (k, v) in [("size", 33), ("spacing", 60), ("angle", 25), ("roundness", 40)] {
        go(&mut s, "opt", json!({ "key": k, "value": v }));
    }
    go(&mut s, "opt", json!({ "key": "tiltAngle", "value": true }));
    go(&mut s, "keepBrush", json!({ "name": "Mine" }));
    for k in ["spacing", "angle"] {
        go(&mut s, "opt", json!({ "key": k, "value": 10 }));
    }
    go(&mut s, "opt", json!({ "key": "preset", "value": "Mine" }));
    let o = s.options().clone();
    assert_eq!((o["size"].as_f64(), o["spacing"].as_f64(), o["angle"].as_f64(), o["roundness"].as_f64()), (Some(33.0), Some(60.0), Some(25.0), Some(40.0)));
    // a leaning pen draws, too
    go(&mut s, "press", json!({ "x": 20, "y": 20, "at": [20, 20, 0.8, 40, 10] }));
    go(&mut s, "ink", json!({ "x": 90, "y": 60, "at": [[90, 60, 0.8, 40, 10]] }));
    go(&mut s, "release", json!({ "x": 90, "y": 60 }));
    assert_ne!(at(&shot(&mut s), 55, 40), [255; 4]);
}

#[test]
fn text_is_counted_without_being_changed_and_runs_on() {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "text" }));
    go(&mut s, "press", json!({ "x": 20, "y": 20 }));
    go(&mut s, "drag", json!({ "x": 100, "y": 70 }));
    go(&mut s, "release", json!({ "x": 100, "y": 70 }));
    go(&mut s, "type", json!({ "text": "one two one three one four one five one six one seven" }));
    go(&mut s, "key", json!({ "key": "escape" }));
    go(&mut s, "tool", json!({ "name": "move" }));
    let steps = s.p.active().unwrap().history.past_len();
    assert_eq!(go(&mut s, "swapText", json!({ "find": "ONE", "replace": "x", "count": true }))["count"], 6);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps);
    println!(">> {}", s.about_art()["type"]);
    println!(">> {}", go(&mut s, "nextBox", json!({})));
    let all = go(&mut s, "peek", json!({ "id": "text.thread.info" }));
    assert_eq!(all[0].as_array().map(Vec::len), Some(2), "{all}");
}

#[test]
fn a_recorded_drag_is_one_step() {
    let mut s = studio("white");
    block(&mut s, 20, 40, 40, 30, "#336699");
    go(&mut s, "run", json!({ "id": "actions.record", "params": {} }));
    for v in [5, 10, 20, 30] {
        go(&mut s, "run", json!({ "id": "filter.blur.gaussianBlur", "params": { "radius": v }, "again": true }));
    }
    go(&mut s, "still", json!({}));
    let r = go(&mut s, "run", json!({ "id": "actions.stop" }));
    let name = r["action"].clone();
    println!(">> {}", go(&mut s, "run", json!({ "id": "actions.get", "params": { "action": name } })));
    assert_eq!(r["steps"], 1, "{r}");
}

#[test]
fn layers_are_pulled_by_hand() {
    let mut s = studio("white");
    block(&mut s, 20, 40, 40, 30, "#336699");
    let q = [[20, 40], [60, 40], [60, 70], [20, 70]];
    let was = shot(&mut s);
    go(&mut s, "run", json!({ "id": "edit.perspectiveWarp", "params": { "planes": [{ "src": q, "dst": [[20, 40], [110, 20], [110, 120], [20, 70]] }] }, "again": true }));
    let lean = shot(&mut s);
    assert_ne!(at(&was, 95, 70), at(&lean, 95, 70));
    go(&mut s, "untry", json!({}));
    assert_eq!(was, shot(&mut s));
    let mut pts = vec![];
    for r in 0..4 {
        for c in 0..4 {
            pts.push(json!([20.0 + 40.0 * f64::from(c) / 3.0 + if c == 3 { 30.0 } else { 0.0 }, 40.0 + 10.0 * f64::from(r)]));
        }
    }
    go(&mut s, "run", json!({ "id": "edit.transform.warp", "params": { "style": "custom", "rect": [20, 40, 60, 70], "mesh": { "us": [0, 1], "vs": [0, 1], "points": pts } }, "again": true }));
    assert_ne!(at(&was, 75, 55), at(&shot(&mut s), 75, 55));
}

#[test]
fn shapes_lie_on_the_perspective_grid() {
    let mut s = studio("white");
    go(&mut s, "vec", json!({ "id": "perspective.grid.preset", "params": { "kind": 2 } }));
    go(&mut s, "vec", json!({ "id": "perspective.plane.set", "params": { "plane": "left" } }));
    rectangle(&mut s);
    assert!(s.v.marks(false).to_string().contains("\"net\""));
    // its left and right sides are not equally high: it goes back into the picture
    let b = shot(&mut s);
    let high = |x: usize| (0..300).filter(|y| at(&b, x, *y) != [255; 4]).count();
    let cols: Vec<usize> = (0..400).map(high).filter(|h| *h > 0).collect();
    assert!(cols[4].abs_diff(cols[cols.len() - 5]) > 3, "{cols:?}");
}

fn look(s: &mut Studio, x: f64, y: f64) -> [u8; 4] {
    s.draw_canvas(&View { x, y, scale: 1.0, w: 1, h: 1 }).unwrap().rgba[..4].try_into().unwrap()
}

fn boxes(s: &mut Studio) -> Vec<[i64; 4]> {
    s.state()["doc"]["boards"].as_array().unwrap().iter().map(|b| [0, 1, 2, 3].map(|i| b["box"][i].as_i64().unwrap())).collect()
}

const RED: [u8; 4] = [255, 0, 0, 255];

#[test]
fn what_lies_beside_the_canvas_is_seen_and_taken() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "tool", json!({ "name": "move" }));
    pull(&mut s, [150.0, 140.0], [-150.0, 140.0]);
    assert_eq!(look(&mut s, -150.0, 140.0), RED);
    assert_eq!(look(&mut s, 150.0, 140.0), [255; 4]);
    assert_eq!(look(&mut s, -20.0, 140.0), [0; 4], "the pasteboard is empty");
    // it can be taken from there again
    go(&mut s, "none", json!({}));
    pull(&mut s, [-150.0, 140.0], [150.0, 140.0]);
    assert_eq!(look(&mut s, 150.0, 140.0), RED);
    // and so can pixels
    let id = block(&mut s, 20, 20, 40, 40, "#00ff00");
    go(&mut s, "choose", json!({ "id": id }));
    pull(&mut s, [40.0, 40.0], [40.0, -100.0]);
    // (a photo ends at the canvas, as after a crop; beside artboards it is seen too)
    assert_eq!(look(&mut s, 40.0, -100.0), [0; 4]);
    go(&mut s, "board", json!({ "op": "only" }));
    assert_eq!(look(&mut s, 40.0, -100.0), [0, 255, 0, 255]);
    let px = s.draw_canvas(&View { x: -300.0, y: -200.0, scale: 0.4, w: 400, h: 300 }).unwrap().rgba;
    assert_eq!(at(&px, 136, 40), [0, 255, 0, 255], "at every size");
}

#[test]
fn a_new_document_is_what_was_asked_for() {
    let mut s = Studio::new();
    s.create(&json!({ "width": 300, "height": 200, "dpi": 300, "mode": "cmyk", "depth": 16, "name": " Flyer ", "artboards": 5 })).unwrap();
    let d = s.state()["doc"].clone();
    assert_eq!((&d["name"], &d["mode"], &d["bits"], &d["dirty"]), (&json!("Flyer"), &json!("Cmyk"), &json!(16), &json!(false)));
    let boards: Vec<_> = d["boards"].as_array().unwrap().iter().map(|b| b["box"].clone()).collect();
    assert_eq!(boards.len(), 5);
    for at in [[0, 0], [400, 0], [800, 0], [0, 300], [400, 300]] {
        assert!(boards.contains(&json!([at[0], at[1], 300, 200])), "{boards:?}");
    }
    assert!(s.create(&json!({ "width": 10, "height": 10, "mode": "nonsense" })).is_err());
}

#[test]
fn artboards_are_made_moved_and_sized() {
    let mut s = studio("white");
    rectangle(&mut s);
    let steps = s.p.active().unwrap().history.past_len();
    go(&mut s, "board", json!({ "op": "add" }));
    assert_eq!(boxes(&mut s), [[0, 0, 400, 300], [500, 0, 400, 300]]);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1);
    assert_eq!(look(&mut s, 450.0, 100.0), [0; 4], "nothing between them");
    assert_eq!(look(&mut s, 550.0, 100.0), [255; 4]);
    assert_eq!(look(&mut s, 150.0, 140.0), RED);
    // moved with the tool, past the left edge: the document makes room, and says by how much
    go(&mut s, "tool", json!({ "name": "board" }));
    pull(&mut s, [600.0, 150.0], [-400.0, 150.0]);
    assert_eq!(s.corner, [500, 0]);
    assert_eq!(boxes(&mut s), [[500, 0, 400, 300], [0, 0, 400, 300]]);
    assert_eq!(look(&mut s, 650.0, 140.0), RED);
    // (a window that does not know yet still points at the same place)
    go(&mut s, "hover", json!({ "x": -400, "y": 150, "tol": 4, "c": [0, 0] }));
    assert_eq!(s.cursor, "move");
    go(&mut s, "undo", json!({}));
    assert_eq!(s.corner, [0, 0]);
    go(&mut s, "redo", json!({}));
    assert_eq!(s.corner, [500, 0]);
    // sized by a corner, its contents stay
    pull(&mut s, [600.0, 20.0], [600.0, 20.0]);
    pull(&mut s, [900.0, 300.0], [980.0, 360.0]);
    assert_eq!(boxes(&mut s)[0], [500, 0, 480, 360]);
    assert_eq!(look(&mut s, 650.0, 140.0), RED);
    // drawn beside the others, and a copy pulled out with Alt
    pull(&mut s, [1100.0, 100.0], [1300.0, 200.0]);
    assert!(boxes(&mut s).contains(&[1100, 100, 200, 100]));
    go(&mut s, "press", json!({ "x": 700, "y": 200, "tol": 4, "alt": true }));
    go(&mut s, "drag", json!({ "x": 700, "y": 700 }));
    go(&mut s, "release", json!({ "x": 700, "y": 700 }));
    assert_eq!(boxes(&mut s).len(), 4);
    assert_eq!(look(&mut s, 650.0, 640.0), RED);
}

#[test]
fn things_belong_to_the_artboard_they_are_on() {
    let mut s = studio("white");
    go(&mut s, "board", json!({ "op": "add", "count": 2 }));
    let home = |s: &Studio, i: usize| {
        let d = &s.p.active().unwrap().doc;
        d.layer(d.artboards()[i].0).unwrap().children().unwrap().len()
    };
    // drawn on the first though the last was active
    rectangle(&mut s);
    assert_eq!([home(&s, 0), home(&s, 1), home(&s, 2)], [2, 0, 0]);
    // dropped on the second, in one step
    go(&mut s, "tool", json!({ "name": "move" }));
    let steps = s.p.active().unwrap().history.past_len();
    pull(&mut s, [150.0, 140.0], [650.0, 140.0]);
    assert_eq!([home(&s, 0), home(&s, 1)], [1, 1]);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1);
    assert_eq!(look(&mut s, 650.0, 140.0), RED);
    // one of two shapes goes on alone
    go(&mut s, "tool", json!({ "name": "rectangle" }));
    pull(&mut s, [520.0, 20.0], [560.0, 60.0]);
    assert_eq!(home(&s, 1), 1);
    go(&mut s, "tool", json!({ "name": "move" }));
    go(&mut s, "none", json!({}));
    pull(&mut s, [540.0, 40.0], [1040.0, 40.0]);
    assert_eq!([home(&s, 1), home(&s, 2)], [1, 1]);
    assert_eq!([look(&mut s, 1040.0, 40.0), look(&mut s, 540.0, 40.0), look(&mut s, 650.0, 140.0)], [RED, [255; 4], RED]);
    // painting begins on the board under the brush, and pixels are dropped on another
    go(&mut s, "tool", json!({ "name": "brush" }));
    go(&mut s, "opt", json!({ "key": "size", "value": 40 }));
    pull(&mut s, [560.0, 250.0], [600.0, 250.0]);
    assert_eq!(home(&s, 1), 2);
    go(&mut s, "tool", json!({ "name": "move" }));
    pull(&mut s, [580.0, 250.0], [80.0, 250.0]);
    assert_eq!([home(&s, 0), home(&s, 1)], [2, 1]);
    assert_eq!(look(&mut s, 80.0, 250.0), [0, 0, 0, 255]);
    // to the pasteboard and back
    pull(&mut s, [80.0, 250.0], [-200.0, 250.0]);
    assert_eq!(home(&s, 0), 1);
    let c = s.corner[0] as f64;
    assert!(c > 0.0);
    assert_eq!(look(&mut s, c - 200.0, 250.0), [0, 0, 0, 255]);
}

/// What reaches from one artboard over the next is seen on both, on the screen and in the files.
#[test]
fn artwork_over_two_artboards_is_seen_on_both() {
    let mut s = Studio::new();
    s.create(&json!({ "width": 200, "height": 200, "dpi": 72, "background": "white", "artboards": 2 })).unwrap();
    go(&mut s, "tool", json!({ "name": "rectangle" }));
    pull(&mut s, [50.0, 50.0], [400.0, 150.0]);
    let doc = s.p.active().unwrap().doc.clone();
    let v = crate::view::View { x: 0.0, y: 0.0, scale: 1.0, w: 500, h: 200 };
    let px = crate::view::Canvas::default().draw(&doc, &[], None, &v, 1, None);
    let at = |x: usize, y: usize| <[u8; 4]>::try_from(&px[(y * 500 + x) * 4..][..4]).unwrap();
    let ink = at(100, 100);
    assert_ne!(ink, [255; 4]);
    // on the first, between them, on the second; and paper beside it
    assert_eq!([at(250, 100), at(350, 100), at(199, 100), at(300, 100)], [ink; 4]);
    assert_eq!(at(450, 100), [255; 4]);
    assert_eq!(at(250, 20)[3], 0);
    let dir = std::env::temp_dir().join(format!("shade-studio-boards-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    go(&mut s, "exports", json!({ "dir": dir.to_string_lossy(), "of": "boards", "sizes": [{ "format": "png", "scale": 1 }] }));
    let mut sizes: Vec<_> = std::fs::read_dir(&dir).unwrap().map(|f| photocraft_io::import_file("a.png", &f.unwrap().path(), &photocraft_io::ImportOptions::default(), &photocraft_raster::Interrupt::NONE).unwrap()).collect();
    std::fs::remove_dir_all(&dir).unwrap();
    assert_eq!(sizes.len(), 2);
    for d in sizes.drain(..) {
        let r = photocraft_compose::render(&d.document, photocraft_geom::Rect::new(80, 100, 81, 101));
        assert!(r.px[0][0] < 0.9, "nothing on an exported artboard");
    }
}

/// Shapes have clean edges close up, wherever they lie among the layers and whatever is done to them.
#[test]
fn shapes_are_sharp_close_up() {
    // How many steps lie between ink and paper along a slanted edge: magnified pixels make stairs.
    fn stairs(s: &mut Studio) -> usize {
        let v = crate::view::View { x: 100.3, y: 60.2, scale: 9.0, w: 400, h: 300 };
        let p = s.draw_canvas(&v).unwrap();
        // the edge's place in each row: with stairs it stays for rows on end, then jumps
        let at: Vec<usize> = (0..300).map(|y| (0..400).position(|x| p.rgba[(y * 400 + x) * 4 + 1] < 140).unwrap_or(400)).collect();
        at.windows(2).filter(|w| w[0].abs_diff(w[1]) > 6).count()
    }
    fn slanted(boards: u32) -> Studio {
        let mut s = Studio::new();
        s.create(&json!({ "width": 400, "height": 300, "dpi": 72, "background": "white", "artboards": boards })).unwrap();
        go(&mut s, "tool", json!({ "name": "line" }));
        go(&mut s, "color", json!({ "which": "stroke", "value": "#000000" }));
        pull(&mut s, [104.0, 62.0], [150.0, 100.0]);
        go(&mut s, "vec", json!({ "id": "stroke.set", "params": { "weight": 12 } }));
        s
    }
    for boards in [0, 1, 2] {
        assert_eq!(stairs(&mut slanted(boards)), 0, "{boards} artboards");
    }
    let mut under = slanted(1);
    go(&mut under, "run", json!({ "id": "layer.new.layer" }));
    go(&mut under, "tool", json!({ "name": "brush" }));
    pull(&mut under, [300.0, 200.0], [320.0, 220.0]);
    assert_eq!(stairs(&mut under), 0, "under a painted layer");
    for (id, p) in [("layer.layerStyle.dropShadow", json!({ "distance": 0, "size": 1, "opacity": 10 })), ("layer.groupLayers", json!({})), ("layer.layerMask.revealAll", json!({})), ("layer.setProps", json!({ "blend": "multiply" }))] {
        let mut s = slanted(0);
        go(&mut s, "run", json!({ "id": id, "params": p }));
        assert_eq!(stairs(&mut s), 0, "{id}");
    }
}

/// Drawn close up, a photo looks as it does without shapes, and a part drawn anew fits the rest.
#[test]
fn close_up_changes_only_shapes() {
    let mut s = Studio::new();
    s.create(&json!({ "width": 300, "height": 200, "dpi": 72, "background": "white", "artboards": 0 })).unwrap();
    go(&mut s, "tool", json!({ "name": "line" }));
    pull(&mut s, [10.0, 10.0], [60.0, 45.0]);
    go(&mut s, "run", json!({ "id": "layer.new.layer" }));
    go(&mut s, "tool", json!({ "name": "brush" }));
    go(&mut s, "color", json!({ "which": "fill", "value": "#c02040" }));
    pull(&mut s, [150.0, 100.0], [190.0, 120.0]);
    assert!(s.finish().is_ok());
    let doc = s.p.active().unwrap().doc.clone();
    for scale in [1.25, 1.7, 2.0, 3.3, 4.0, 6.5, 12.0] {
        let v = crate::view::View { x: 140.37, y: 88.61, scale, w: 320, h: 240 };
        let old = crate::view::Canvas::default().draw(&doc, &[], None, &v, 1, None);
        let mut pens = crate::lens::Pens { v: &mut s.v, now: true };
        let new = crate::view::Canvas::default().draw(&doc, &[], None, &v, 1, Some(&mut pens));
        // (the paper itself ends on a whole screen pixel now)
        let edge = |i: usize| {
            let (x, y) = (v.x + (i / 4 % v.w) as f64 / scale, v.y + (i / 4 / v.w) as f64 / scale);
            (x - 300.0).abs() * scale < 2.0 || (y - 200.0).abs() * scale < 2.0
        };
        let far = old.iter().zip(&new).enumerate().filter(|(i, (a, b))| a.abs_diff(**b) > 3 && !edge(*i)).count();
        assert!(far == 0, "{scale}: {far} of {} differ", old.len());
        // only a part of it, over a picture from before
        let mut c = crate::view::Canvas::default();
        c.draw(&doc, &[], None, &v, 1, Some(&mut pens));
        let part = c.draw(&doc, &[], Some(photocraft_geom::Rect::new(160, 100, 175, 112)), &v, 2, Some(&mut pens));
        let far = part.iter().zip(&new).filter(|(a, b)| a.abs_diff(**b) > 1).count();
        assert!(far == 0, "part at {scale}: {far}");
        // moved by whole pixels, with a change
        let moved = crate::view::View { x: v.x - 9.0 / scale, y: v.y + 14.0 / scale, ..v };
        let kept = c.draw(&doc, &[], Some(photocraft_geom::Rect::new(160, 100, 175, 112)), &moved, 3, Some(&mut pens));
        let fresh = crate::view::Canvas::default().draw(&doc, &[], None, &moved, 1, Some(&mut pens));
        let far = kept.iter().zip(&fresh).filter(|(a, b)| a.abs_diff(**b) > 1).count();
        assert!(far == 0, "moved at {scale}: {far}");
    }
}

/// No layer has to be chosen first: shape tools find the shape, brushes make themselves a layer.
#[test]
fn tools_find_their_layer() {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "rectangle" }));
    pull(&mut s, [10.0, 10.0], [50.0, 50.0]);
    let shape = s.v.layer().unwrap();
    go(&mut s, "run", json!({ "id": "layer.new.layer" }));
    let pixels = s.p.active().unwrap().active_layer;
    assert_ne!(pixels, Some(shape));
    go(&mut s, "tool", json!({ "name": "turn" }));
    pull(&mut s, [30.0, 30.0], [30.0, 30.0]);
    assert_eq!(s.p.active().unwrap().active_layer, Some(shape));
    go(&mut s, "tool", json!({ "name": "brush" }));
    let n = s.p.active().unwrap().doc.layers.len();
    pull(&mut s, [20.0, 20.0], [40.0, 40.0]);
    assert_eq!(s.p.active().unwrap().doc.layers.len(), n + 1);
}

/// Two rectangles on one vector layer, the Move tool in hand and nothing chosen.
fn two_shapes() -> Studio {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "rectangle" }));
    pull(&mut s, [20.0, 20.0], [120.0, 80.0]);
    pull(&mut s, [200.0, 150.0], [260.0, 250.0]);
    go(&mut s, "tool", json!({ "name": "move" }));
    go(&mut s, "none", json!({}));
    s
}

fn tap(s: &mut Studio, x: f64, y: f64, more: Value) {
    let mut p = json!({ "x": x, "y": y, "tol": 6, "count": 1 });
    more.as_object().unwrap().iter().for_each(|(k, v)| p[k] = v.clone());
    go(s, "press", p.clone());
    go(s, "release", p);
}

fn outlined(s: &mut Studio, kind: &str) -> usize {
    s.state()["window"]["marks"]["lines"].as_array().unwrap().iter().filter(|l| l["kind"] == kind).count()
}

#[test]
fn a_corner_is_rounded_by_its_handle() {
    let mut s = two_shapes();
    tap(&mut s, 70.0, 50.0, json!({}));
    let w = s.state()["window"]["marks"]["widgets"].clone();
    let own = w.as_array().unwrap().iter().filter(|w| w["form"] == "corner").count();
    assert_eq!(own, 4, "{w}");
    let at = [w[0]["at"][0].as_f64().unwrap(), w[0]["at"][1].as_f64().unwrap()];
    let middle = [70.0, 50.0];
    pull(&mut s, at, [at[0] + (middle[0] - at[0]).signum() * 12.0, at[1] + (middle[1] - at[1]).signum() * 12.0]);
    let art = s.state()["art"].clone();
    assert!(art["live"]["radii"][0].as_f64().unwrap() > 5.0, "{}", art["live"]);
    assert_eq!(art["box"].as_array().unwrap()[2], json!(100.0));
    go(&mut s, "aids", json!({ "smart": true }));
    assert_eq!(s.state()["window"]["marks"]["widgets"], json!([]));
}

#[test]
fn the_shape_clicked_last_is_the_one_aligned_to() {
    let mut s = two_shapes();
    tap(&mut s, 70.0, 50.0, json!({}));
    tap(&mut s, 230.0, 200.0, json!({ "shift": true }));
    assert_eq!(s.state()["art"]["count"], 2);
    assert_eq!(outlined(&mut s, "key"), 0);
    tap(&mut s, 230.0, 200.0, json!({}));
    assert_eq!(outlined(&mut s, "key"), 1);
    vec(&mut s, "object.align", json!({ "to": "auto", "horizontal": "left" }));
    let px = shot(&mut s);
    assert_ne!(at(&px, 205, 50), [255; 4]);
    assert_ne!(at(&px, 205, 200), [255; 4]);
    assert_eq!(at(&px, 50, 50), [255; 4]);
}

#[test]
fn shapes_stop_at_guides_and_in_line_with_other_layers() {
    let mut s = two_shapes();
    go(&mut s, "run", json!({ "id": "view.newGuide", "params": { "orientation": "vertical", "position": 40 } }));
    go(&mut s, "press", json!({ "x": 70, "y": 50, "tol": 8 }));
    go(&mut s, "drag", json!({ "x": 80, "y": 57, "tol": 8 }));
    go(&mut s, "drag", json!({ "x": 87, "y": 57, "tol": 8 }));
    let sketch = s.state()["window"]["sketch"].clone();
    assert_eq!(sketch["guides"][0]["a"][0], json!(40.0), "{sketch}");
    go(&mut s, "release", json!({ "x": 87, "y": 57, "tol": 8 }));
    assert_eq!(s.state()["art"]["box"][0], json!(40.0));
    assert_eq!(s.state()["window"]["sketch"]["guides"], json!([]));
    // held with Ctrl it goes where it is put
    go(&mut s, "aids", json!({ "smart": false, "guides": false }));
    go(&mut s, "press", json!({ "x": 87, "y": 57, "tol": 8 }));
    go(&mut s, "drag", json!({ "x": 90, "y": 57, "tol": 8 }));
    go(&mut s, "release", json!({ "x": 90, "y": 57, "tol": 8 }));
    assert_eq!(s.state()["art"]["box"][0], json!(43.0));
}

/// Three layers of pixels, 40 wide, at different places.
fn three_layers() -> Studio {
    let mut s = studio("white");
    for (x, y) in [(20, 20), (100, 90), (300, 200)] {
        go(&mut s, "run", json!({ "id": "layer.new.layer" }));
        go(&mut s, "run", json!({ "id": "select.rect", "params": { "x": x, "y": y, "width": 40, "height": 40 } }));
        go(&mut s, "run", json!({ "id": "edit.fill", "params": { "contents": "color", "color": "#00aa00" } }));
        go(&mut s, "none", json!({}));
    }
    go(&mut s, "tool", json!({ "name": "move" }));
    tap(&mut s, 30.0, 30.0, json!({}));
    tap(&mut s, 110.0, 100.0, json!({ "shift": true }));
    tap(&mut s, 310.0, 210.0, json!({ "shift": true }));
    s
}

fn places(s: &mut Studio) -> Vec<(bool, bool, bool)> {
    let px = shot(s);
    let on = |x: usize, y: usize| at(&px, x, y) != [255; 4];
    vec![(on(30, 30), on(110, 100), on(310, 210))]
}

#[test]
fn several_layers_align_to_the_key_one_and_are_spaced() {
    let mut s = three_layers();
    assert_eq!(s.state()["together"]["count"], 3);
    tap(&mut s, 110.0, 100.0, json!({}));
    assert!(s.state()["together"]["key"].is_u64());
    assert_eq!(outlined(&mut s, "key"), 1);
    go(&mut s, "align", json!({ "axis": "horizontal", "way": "left", "to": "selection" }));
    let px = shot(&mut s);
    assert!([30, 100, 210].iter().all(|y| at(&px, 110, *y) != [255; 4]));
    assert_eq!(at(&px, 30, 30), [255; 4]);
    // one step back takes all of it back
    go(&mut s, "undo", json!({}));
    assert_eq!(places(&mut s), [(true, true, true)]);
    go(&mut s, "space", json!({ "axis": "horizontal", "gap": 10 }));
    let px = shot(&mut s);
    assert!(at(&px, 51, 30) != [255; 4] && at(&px, 110, 100) != [255; 4] && at(&px, 151, 210) != [255; 4]);
    assert_eq!((at(&px, 48, 30), at(&px, 145, 210)), ([255; 4], [255; 4]));
    // a second click takes the key back, and one beside them lets go
    tap(&mut s, 110.0, 100.0, json!({}));
    assert!(s.state()["together"]["key"].is_null());
    tap(&mut s, 380.0, 20.0, json!({}));
    assert!(s.state()["together"].is_null());
}

#[test]
fn layers_of_shapes_are_moved_together() {
    let mut s = two_shapes();
    go(&mut s, "run", json!({ "id": "layer.new.layer" }));
    go(&mut s, "tool", json!({ "name": "ellipse" }));
    pull(&mut s, [300.0, 20.0], [360.0, 80.0]);
    go(&mut s, "tool", json!({ "name": "move" }));
    tap(&mut s, 330.0, 50.0, json!({}));
    tap(&mut s, 70.0, 50.0, json!({ "shift": true }));
    assert_eq!(s.state()["together"]["count"], 2, "{}", s.state()["layers"]);
    pull(&mut s, [330.0, 50.0], [330.0, 110.0]);
    let px = shot(&mut s);
    assert!(at(&px, 330, 110) != [255; 4] && at(&px, 70, 110) != [255; 4]);
    assert_eq!((at(&px, 330, 50), at(&px, 70, 50)), ([255; 4], [255; 4]));
}

fn theme() -> Value {
    json!({ "dark": "#1e2127", "light": "#d7dae0", "hues": ["#e06c75", "#e5c07b", "#98c379", "#61afef", "#c678dd"] })
}

/// What is used of a library is in the theme's colors, as its picture was, and is one step.
#[test]
fn library_things_take_the_themes_colors() {
    let mut s = studio("white");
    rectangle(&mut s);
    let red = s.state()["art"]["fill"].clone();
    let libs = go(&mut s, "peek", json!({ "id": "graphicStyle.libraries" }));
    let lib = libs["libraries"].as_array().unwrap().iter().find(|l| l["name"] == "Shadows and Glows").unwrap()["id"].clone();
    let steps = s.p.active().unwrap().history.past_len();
    let mut used = |s: &mut Studio, tint: Value| {
        go(s, "kit", json!({ "kind": "style", "lib": lib, "name": "Hard Shadow", "tint": tint }));
        s.state()["art"]["fill"].clone()
    };
    let themed = used(&mut s, theme());
    assert_ne!(themed, red);
    assert_eq!(s.p.active().unwrap().history.past_len(), steps + 1);
    go(&mut s, "undo", json!({}));
    assert_eq!(s.state()["art"]["fill"], red);
    // in either order each has its own colors, and is kept once
    let own = used(&mut s, Value::Null);
    assert_ne!(own, themed);
    for _ in 0..2 {
        assert_eq!(used(&mut s, theme()), themed);
        assert_eq!(used(&mut s, Value::Null), own);
    }
    let kept = go(&mut s, "peek", json!({ "id": "graphicStyle.list" }))["styles"].to_string();
    assert_eq!(kept.matches("\"name\":\"Hard Shadow").count(), 2, "{kept}");
    for kind in ["brush", "symbol"] {
        let l = go(&mut s, "peek", json!({ "id": format!("{kind}.libraries") }));
        let id = l["libraries"][0]["id"].clone();
        let got = go(&mut s, "peek", json!({ "id": format!("{kind}.library"), "params": { "library": id } }));
        let name = got[if kind == "brush" { "brushes" } else { "symbols" }][0]["name"].clone();
        for tint in [Value::Null, theme(), theme()] {
            go(&mut s, "kit", json!({ "kind": kind, "lib": id, "name": name, "tint": tint }));
        }
    }
}

/// The commands the panels are made of are there, and quickly.
#[test]
fn the_panels_commands_exist() {
    let mut s = studio("white");
    rectangle(&mut s);
    let ids: Vec<String> = include_str!("../../Commands.qml").split('"').filter(|w| w.contains('.') && w.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | ':'))).map(str::to_string).collect();
    assert!(ids.len() > 60, "{}", ids.len());
    let from = std::time::Instant::now();
    let got = go(&mut s, "some", json!({ "ids": ids }));
    println!("{} commands in {:?}", ids.len(), from.elapsed());
    let there: Vec<&str> = got.as_array().unwrap().iter().filter_map(|c| c["id"].as_str()).collect();
    let gone: Vec<&String> = ids.iter().filter(|i| !there.contains(&i.as_str())).collect();
    assert!(gone.is_empty(), "{gone:?}");
}

/// Objects collected as assets are written as files, and none over another.
#[test]
fn assets_are_written_as_files() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "vec", json!({ "id": "assets.add" }));
    let l = go(&mut s, "peek", json!({ "id": "assets.list" }));
    let id = l["assets"][0]["id"].clone();
    let dir = std::env::temp_dir().join(format!("studio-assets-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let want = json!({ "dir": dir, "ids": [id], "formats": [{ "format": "png", "scale": 1 }, { "format": "png", "scale": 2 }, { "format": "svg" }] });
    for n in [3, 6] {
        let got = go(&mut s, "assets", want.clone());
        assert_eq!(got["files"].as_array().unwrap().len(), 3, "{got}");
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), n);
    }
    std::fs::remove_dir_all(&dir).unwrap();
}

/// Image Trace makes shapes with a preset's settings, and can hide what it traced.
#[test]
fn a_layer_is_traced_with_settings() {
    let mut s = studio("white");
    go(&mut s, "run", json!({ "id": "layer.new.layer" }));
    go(&mut s, "run", json!({ "id": "select.rect", "params": { "x": 40, "y": 40, "width": 80, "height": 60 } }));
    go(&mut s, "run", json!({ "id": "edit.fill", "params": { "contents": "color", "color": "#203040" } }));
    let presets = go(&mut s, "peek", json!({ "id": "imageTrace.presets" }));
    let p = &presets["presets"][0];
    go(&mut s, "trace", json!({ "preset": p["name"], "params": p["params"], "hide": true }));
    let l = s.state()["layers"].clone();
    assert_eq!(l[0]["kind"], "vector", "{l}");
    assert_eq!(l[1]["visible"], false, "{l}");
}

/// What Clone Source is set to is what the Clone Stamp paints.
#[test]
fn the_clone_stamp_scales_its_source() {
    for (scale, blue) in [(100, false), (200, true)] {
        let mut s = studio("white");
        go(&mut s, "run", json!({ "id": "select.rect", "params": { "x": 40, "y": 40, "width": 40, "height": 40 } }));
        go(&mut s, "run", json!({ "id": "edit.fill", "params": { "contents": "color", "color": "#0000ff" } }));
        go(&mut s, "none", json!({}));
        go(&mut s, "tool", json!({ "name": "clone" }));
        for (k, v) in [("size", 100), ("hardness", 100)] {
            go(&mut s, "opt", json!({ "key": k, "value": v }));
        }
        go(&mut s, "press", json!({ "x": 60, "y": 60, "alt": true }));
        go(&mut s, "run", json!({ "id": "cloneSource.set", "params": { "width": scale, "height": scale } }));
        pull(&mut s, [200.0, 60.0], [201.0, 60.0]);
        let px = shot(&mut s);
        assert_eq!(at(&px, 200, 60), [0, 0, 255, 255], "{scale}");
        assert_eq!(at(&px, 230, 60) == [0, 0, 255, 255], blue, "{scale}: {:?}", at(&px, 230, 60));
    }
}

/// The Stroke panel shows the stroke an edit goes to, also a group's and the next object's.
#[test]
fn a_group_says_its_stroke() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "color", json!({ "which": "stroke", "value": "#cc3344" }));
    go(&mut s, "vec", json!({ "id": "stroke.set", "params": { "weight": 12, "cap": "round" } }));
    assert_eq!(s.state()["art"]["line"]["width"], 12.0);
    go(&mut s, "vec", json!({ "id": "object.group" }));
    assert_eq!(s.state()["art"]["group"], true);
    go(&mut s, "vec", json!({ "id": "stroke.set", "params": { "weight": 20 } }));
    let line = s.state()["art"]["line"].clone();
    assert_eq!((&line["width"], &line["cap"]), (&json!(20.0), &json!("round")));
    go(&mut s, "vec", json!({ "id": "paint.setFill", "params": { "gradient": { "kind": "freeform", "stops": [{ "offset": 0, "color": "#ff0000" }, { "offset": 1, "color": "#0000ff" }] } } }));
    go(&mut s, "vec", json!({ "id": "object.ungroup" }));
    let g = s.state()["art"]["gradient"].clone();
    assert!(g["free"]["points"].as_array().is_some_and(|p| p.len() > 1), "{g}");
    assert_eq!(g["free"]["points"][0]["color"], "#ff0000");
    go(&mut s, "vec", json!({ "id": "paint.setStroke", "params": { "gradient": { "kind": "linear", "method": "hue-clockwise", "spread": "reflect", "stops": [{ "offset": 0, "color": "#ff0000" }, { "offset": 1, "color": "#0000ff" }] } } }));
    let g = s.state()["art"]["lineGradient"].clone();
    assert_eq!((&g["method"], &g["spread"]), (&json!("hue-clockwise"), &json!("reflect")));
    go(&mut s, "vec", json!({ "id": "select.none" }));
    go(&mut s, "vec", json!({ "id": "stroke.set", "params": { "weight": 7 } }));
    assert_eq!(s.state()["art"]["line"]["width"], 7.0);
    go(&mut s, "vec", json!({ "id": "stroke.set", "params": { "weight": 9 } }));
    assert_eq!(s.state()["art"]["line"]["width"], 9.0);
}

#[test]
fn a_second_click_on_text_goes_on_writing() {
    let mut s = studio("white");
    let click = |s: &mut Studio, at: [f64; 2], count: u32| {
        go(s, "press", json!({ "x": at[0], "y": at[1], "tol": 4 }));
        go(s, "release", json!({ "x": at[0], "y": at[1], "tol": 4, "count": count }));
    };
    go(&mut s, "tool", json!({ "name": "text" }));
    click(&mut s, [60.0, 90.0], 1);
    go(&mut s, "type", json!({ "text": "Shade" }));
    go(&mut s, "key", json!({ "key": "escape" }));
    for tool in ["move", "node"] {
        go(&mut s, "tool", json!({ "name": tool }));
        click(&mut s, [70.0, 84.0], 1);
        assert_eq!(s.state()["typing"], false);
        click(&mut s, [70.0, 84.0], 2);
        assert_eq!((&s.state()["typing"], &s.state()["tool"]["name"]), (&json!(true), &json!("text")));
        go(&mut s, "type", json!({ "text": "x" }));
        go(&mut s, "key", json!({ "key": "escape" }));
        assert_eq!((&s.state()["typing"], &s.state()["tool"]["name"]), (&json!(false), &json!(tool)));
    }
    let name = s.state()["objects"][0]["name"].to_string();
    assert_eq!((s.state()["objects"].as_array().unwrap().len(), name.matches('x').count()), (1, 2), "{name}");
}

#[test]
fn strokes_are_stacked_and_the_chosen_one_is_edited() {
    let mut s = studio("white");
    rectangle(&mut s);
    go(&mut s, "vec", json!({ "id": "stroke.set", "params": { "weight": 4 } }));
    go(&mut s, "vec", json!({ "id": "appearance.addStroke" }));
    let rows = |s: &mut Studio| s.state()["art"]["stack"].as_array().unwrap().iter().map(|i| format!("{}{}", i["kind"].as_str().unwrap(), i["width"])).collect::<Vec<_>>();
    let n = rows(&mut s).len();
    assert_eq!(rows(&mut s).iter().filter(|r| r.starts_with("stroke")).count(), 2);
    go(&mut s, "vec", json!({ "id": "appearance.setActiveItem", "params": { "index": n - 1 } }));
    assert_eq!(s.state()["art"]["row"], n - 1);
    go(&mut s, "vec", json!({ "id": "stroke.set", "params": { "weight": 12 } }));
    let now = rows(&mut s);
    assert_eq!(s.state()["art"]["line"]["width"], 12.0);
    assert!(now[n - 1].starts_with("stroke12") && now[..n - 1].iter().all(|r| !r.contains("12")), "{now:?}");
    go(&mut s, "vec", json!({ "id": "appearance.moveItem", "params": { "from": n - 1, "to": 0 } }));
    assert!(rows(&mut s)[0].starts_with("stroke12"));
}

#[test]
fn a_quick_mask_is_painted_into_a_selection() {
    let mut s = studio("white");
    go(&mut s, "run", json!({ "id": "select.editInQuickMaskMode" }));
    assert_eq!(s.state()["doc"]["masking"], json!(true));
    go(&mut s, "color", json!({ "which": "front", "value": "#000000" }));
    go(&mut s, "tool", json!({ "name": "brush" }));
    pull(&mut s, [100.0, 150.0], [300.0, 150.0]);
    assert_eq!(kinds(&mut s), ["pixels"], "nothing is made for it");
    let v = View { x: 0.0, y: 0.0, scale: 1.0, w: 400, h: 300 };
    let red = view::veil(&s.p.active().unwrap().doc, &v).unwrap();
    assert!(at(&red, 200, 150)[3] > 100 && at(&red, 200, 20)[3] == 0, "{:?} {:?}", at(&red, 200, 150), at(&red, 200, 20));
    assert_eq!(at(&shot(&mut s), 200, 150), [255; 4], "the picture is as it was");
    go(&mut s, "run", json!({ "id": "select.editInQuickMaskMode" }));
    let sel = s.p.active().unwrap().doc.selection.clone().unwrap();
    assert!(sel.rgba(200, 150)[0] < 0.1 && sel.rgba(200, 20)[0] > 0.9);
}

#[test]
fn the_newest_tools_do_their_work() {
    let mut s = studio("white");
    let picked = |s: &mut Studio| s.state()["picked"].clone();
    go(&mut s, "tool", json!({ "name": "row" }));
    tap(&mut s, 50.0, 60.0, json!({}));
    assert_eq!(picked(&mut s), json!([0, 60, 400, 1]));
    go(&mut s, "tool", json!({ "name": "column" }));
    tap(&mut s, 50.0, 60.0, json!({}));
    assert_eq!(picked(&mut s), json!([50, 0, 1, 300]));
    go(&mut s, "none", json!({}));
    go(&mut s, "tool", json!({ "name": "selbrush" }));
    pull(&mut s, [100.0, 100.0], [200.0, 100.0]);
    let b = picked(&mut s);
    assert!((b[2].as_i64().unwrap() - 180).abs() <= 4 && (b[3].as_i64().unwrap() - 80).abs() <= 4, "{b}");
    go(&mut s, "none", json!({}));
    // a dark square: the magnetic lasso drawn loosely around it finds its edge
    block(&mut s, 100, 100, 120, 100, "#202020");
    go(&mut s, "tool", json!({ "name": "magnet" }));
    go(&mut s, "press", json!({ "x": 97, "y": 97, "tol": 4 }));
    for (x, y) in [(130, 104), (160, 96), (190, 103), (223, 97), (217, 130), (224, 170), (222, 203), (180, 196), (140, 204), (96, 203), (104, 160), (97, 120)] {
        go(&mut s, "drag", json!({ "x": x, "y": y }));
    }
    go(&mut s, "release", json!({ "x": 97, "y": 97, "count": 1 }));
    let b = picked(&mut s);
    assert!((b[0].as_i64().unwrap() - 100).abs() <= 4 && (b[2].as_i64().unwrap() - 120).abs() <= 6, "{b}");
    go(&mut s, "none", json!({}));
    for tool in ["backrub", "oldart"] {
        assert!(pixels(&mut s, tool, json!({})), "{tool}");
    }
    for (tool, key) in [("sampler", "samplers"), ("count", "counts")] {
        go(&mut s, "tool", json!({ "name": tool }));
        tap(&mut s, 50.0, 60.0, json!({}));
        tap(&mut s, 150.0, 60.0, json!({}));
        let n = |s: &mut Studio| { let v = s.state()["doc"][key].clone(); if key == "counts" { v[0]["at"].as_array().map_or(0, Vec::len) } else { v.as_array().unwrap().len() } };
        assert_eq!(n(&mut s), 2, "{tool}");
        tap(&mut s, 150.0, 60.0, json!({ "alt": true }));
        assert_eq!(n(&mut s), 1, "{tool}");
    }
}

#[test]
fn a_plane_is_cropped_straight_and_an_edge_made_level() {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "leancrop" }));
    for (x, y) in [(320.0, 60.0), (350.0, 250.0), (60.0, 240.0), (90.0, 50.0)] {
        tap(&mut s, x, y, json!({}));
    }
    let d = s.state()["doc"].clone();
    assert!(d["w"].as_i64().unwrap() < 330 && d["h"].as_i64().unwrap() < 300, "{} {}", d["w"], d["h"]);
    let mut s = studio("transparent");
    block(&mut s, 100, 100, 120, 100, "#202020");
    s.ruler = Some([100.0, 100.0, 200.0, 120.0]);
    go(&mut s, "level", json!({}));
    let l = s.state()["layer"]["box"].clone();
    assert!(l[2].as_i64().unwrap() > 125, "it turned: {l}");
    go(&mut s, "undo", json!({}));
    assert_eq!(s.state()["layer"]["box"], json!([100, 100, 120, 100]), "in one step");
}

#[test]
fn artboards_fit_their_artwork_and_stand_in_rows() {
    let mut s = Studio::new();
    s.create(&json!({ "width": 400, "height": 300, "dpi": 72, "background": "white", "artboards": 3 })).unwrap();
    rectangle(&mut s);
    let id = s.state()["doc"]["board"].clone();
    go(&mut s, "board", json!({ "op": "tidy", "columns": 2, "spacing": 40 }));
    let mut b = boxes(&mut s);
    b.sort();
    let (x, y) = (b[0][0], b[0][1]);
    assert_eq!(b, [[x, y, 400, 300], [x, y + 340, 400, 300], [x + 440, y, 400, 300]]);
    go(&mut s, "board", json!({ "op": "fit", "id": id }));
    let of = s.state()["doc"]["boards"].as_array().unwrap().iter().find(|b| b["id"] == id).unwrap()["box"].clone();
    assert!((of[2].as_i64().unwrap() - 100).abs() <= 2 && (of[3].as_i64().unwrap() - 80).abs() <= 2, "{of}");
}

#[test]
fn snapshots_and_every_filter_with_its_controls() {
    let mut s = studio("white");
    let first = s.state()["doc"]["snaps"].as_array().unwrap().len();
    block(&mut s, 100, 100, 120, 100, "#c04020");
    go(&mut s, "run", json!({ "id": "history.newSnapshot", "params": { "name": "Red" } }));
    let l = s.state()["doc"]["snaps"].clone();
    assert_eq!(l.as_array().unwrap().len(), first + 1);
    go(&mut s, "delete", json!({}));
    go(&mut s, "run", json!({ "id": "history.selectSnapshot", "params": { "snapshot": l[first]["id"] } }));
    assert_eq!(kinds(&mut s).len(), 2);
    // every control's value at its ends is one the engine takes
    let offers = go(&mut s, "offers", json!({}));
    let mut bad = vec![];
    for f in offers["filters"].as_array().unwrap().iter().filter(|f| f["id"].as_str().unwrap().contains(".gallery.") || f["id"] == "filter.blurGallery.fieldBlur") {
        for end in ["rest", "from", "to"] {
            let mut p = json!({});
            for c in f["set"].as_array().unwrap() {
                let v = if c[end].is_null() { &c["rest"] } else { &c[end] };
                p[c["key"].as_str().unwrap()] = v.clone();
            }
            if let Err(e) = s.ask("run", &json!({ "id": f["id"], "params": p })) {
                bad.push(format!("{} {end}: {e}", f["id"]));
            }
        }
    }
    assert!(bad.is_empty(), "{bad:#?}");
}

#[test]
fn a_shape_that_was_not_written_in_stays_one() {
    let mut s = studio("white");
    go(&mut s, "tool", json!({ "name": "rectangle" }));
    pull(&mut s, [50.0, 50.0], [250.0, 200.0]);
    let (was, steps) = (s.state()["art"]["kind"].clone(), s.p.active().unwrap().history.past_len());
    for tool in ["pathtext", "areatext"] {
        go(&mut s, "tool", json!({ "name": tool }));
        tap(&mut s, 100.0, 50.0, json!({}));
        go(&mut s, "tool", json!({ "name": "move" }));
        assert_eq!((s.state()["art"]["kind"].clone(), s.p.active().unwrap().history.past_len()), (was.clone(), steps), "{tool}");
    }
    // patch and move work on what lies under them, or say that they can't
    for tool in ["patch", "carry"] {
        go(&mut s, "tool", json!({ "name": tool }));
        pull(&mut s, [60.0, 60.0], [200.0, 120.0]);
    }
}
