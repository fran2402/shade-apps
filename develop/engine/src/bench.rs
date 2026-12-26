//! engine-bench PHOTO [W H]: how long a slider drag takes to draw, without Qt.
#[path = "core.rs"]
#[allow(dead_code)]
mod core;
#[path = "view.rs"]
#[allow(dead_code)]
mod view;

use core::{Ask, Tell};
use std::sync::mpsc::channel;
use std::time::Instant;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let Some(path) = args.first().cloned() else { return eprintln!("engine-bench PHOTO [W H]") };
    let n = |i: usize, d: usize| args.get(i).and_then(|s| s.parse().ok()).unwrap_or(d);
    let (tx, rx) = channel();
    let (ask, _t) = core::start(move |t| drop(tx.send(t)));
    let wait = || loop {
        match rx.recv() {
            Ok(Tell::Picture { w, h, facts, .. }) => return (w, h, facts["ms"].as_f64().unwrap_or(0.0), facts["draft"] == true),
            Ok(Tell::Failed(e)) => { eprintln!("{e}"); std::process::exit(1) }
            Ok(_) => {}
            Err(_) => std::process::exit(1),
        }
    };
    let _ = ask.send(Ask::View { w: n(1, 1600), h: n(2, 1000), part: None });
    let from = Instant::now();
    let _ = ask.send(Ask::Open { path, edits: std::env::temp_dir().join("engine-bench.json") });
    let (w, h, ..) = wait();
    println!("opened, {w} × {h}: {:.0} ms", from.elapsed().as_secs_f64() * 1e3);
    for control in ["light.exposure", "light.shadows", "wb.temp", "color.vibrance"] {
        let top = if control == "light.exposure" { 1.0 } else { 60.0 };
        let _ = ask.send(Ask::Begin { label: control.into() });
        let (mut ms, mut size) = (vec![], 0);
        for i in 1..=30 {
            let _ = ask.send(Ask::Set { control: control.into(), value: top * f64::from(i) / 30.0 });
            loop {
                let (dw, _, t, draft) = wait();
                if draft { ms.push(t); size = dw; break }
            }
        }
        let _ = ask.send(Ask::End);
        let (full, fw) = loop { let (fw, _, t, draft) = wait(); if !draft { break (t, fw) } };
        ms.sort_by(f64::total_cmp);
        println!("{control:16} draft {:5.0} ms (slowest {:.0}, {size} px wide), full {full:.0} ms, {fw} px", ms[ms.len() / 2], ms[ms.len() - 1]);
    }
}
