//! What the panels do, held against answers worked out by hand; and every kind of file.
use shade_office_bridge::client::Client;
use shade_office_bridge::serde_json::{Value, json};
use shade_office_grid::Grid;

fn book(rows: &[&[&str]]) -> Client {
    let mut c = Client::new::<Grid>();
    c.ask("new", json!({})).unwrap();
    for (r, row) in rows.iter().enumerate() {
        for (k, v) in row.iter().enumerate().filter(|(_, v)| !v.is_empty()) {
            c.ask("commit", json!({ "cell": format!("{}{}", (b'A' + k as u8) as char, r + 1), "input": v })).unwrap();
        }
    }
    c
}
fn read(c: &mut Client, range: &str) -> Value {
    whole(c.run("sheet.read", json!({ "range": range })).unwrap()["values"].clone())
}
// 3.0 as 3
fn whole(v: Value) -> Value {
    match v {
        Value::Array(l) => l.into_iter().map(whole).collect(),
        Value::Number(n) if n.as_f64().is_some_and(|x| x.fract() == 0.0) => json!(n.as_f64().unwrap() as i64),
        v => v,
    }
}
fn sales() -> Client {
    book(&[&["who", "what", "n"], &["Ann", "tea", "3"], &["Bob", "tea", "10"], &["Ann", "milk", "5"], &["Cy", "tea", "1"], &["Bob", "milk", "2"]])
}

#[test]
fn formulas_come_out_right() {
    let mut c = book(&[&["3", "10", "x"], &["5", "1", "y"], &["2", "4", "x"]]);
    for (i, (f, want)) in [
        ("=SUM(A1:B3)", json!(25)), ("=AVERAGE(A1:A3)", json!(10.0 / 3.0)), ("=SUMIF(C1:C3,\"x\",B1:B3)", json!(14)), ("=COUNTIF(C1:C3,\"x\")", json!(2)),
        ("=VLOOKUP(5,A1:C3,3,FALSE)", json!("y")), ("=INDEX(B1:B3,MATCH(2,A1:A3,0))", json!(4)), ("=IF(A1>2,\"big\",\"small\")", json!("big")), ("=ROUND(STDEV.S(A1:A3),4)", json!(1.5275)),
        ("=PMT(0.05/12,360,-200000)", json!(1073.6432460242781)), ("=DATE(2026,2,28)+1", json!(46082)), ("=TEXT(0.256,\"0.0%\")", json!("25.6%")), ("=LEFT(\"abcdef\",3)&\"-\"&LEN(\"four\")", json!("abc-4")),
        ("=IFERROR(1/0,\"none\")", json!("none")), ("=XLOOKUP(10,B1:B3,C1:C3)", json!("x")), ("=MEDIAN(A1:B3)", json!(3.5)), ("=SUMPRODUCT(A1:A3,B1:B3)", json!(43)), ("=MOD(-7,3)", json!(2)), ("=NPV(0.1,100,100)", json!(173.55371900826444)),
    ].into_iter().enumerate() {
        c.ask("commit", json!({ "cell": format!("F{}", i + 1), "input": f })).unwrap();
        let got = read(&mut c, &format!("F{}", i + 1))[0][0].clone();
        let same = match (got.as_f64(), want.as_f64()) { (Some(a), Some(b)) => (a - b).abs() < 1e-6, _ => got == want };
        assert!(same, "{f}: {got}, not {want}");
    }
    c.ask("commit", json!({ "cell": "A1", "input": "13" })).unwrap();
    assert_eq!(read(&mut c, "F1")[0][0], 35, "worked out again");
}

#[test]
fn sorts_filters_totals_and_tidies() {
    let mut c = sales();
    c.run("data.sort", json!({ "range": "A1:C6", "header": true, "keys": [{ "column": "A", "order": "asc" }, { "column": "C", "order": "desc" }] })).unwrap();
    assert_eq!(read(&mut c, "A2:C6"), json!([["Ann", "milk", 5], ["Ann", "tea", 3], ["Bob", "tea", 10], ["Bob", "milk", 2], ["Cy", "tea", 1]]));
    c.ask("go", json!({ "reference": "A1" })).unwrap();
    c.run("data.filter", json!({})).unwrap();
    c.run("data.filterBy", json!({ "column": "C", "custom": { "op": ">", "value": "2" } })).unwrap();
    c.ask("commit", json!({ "cell": "F1", "input": "=SUBTOTAL(109,C2:C6)" })).unwrap();
    assert_eq!(read(&mut c, "F1")[0][0], 18, "only what the filter leaves");
    c.run("data.clearFilter", json!({})).unwrap();
    assert_eq!(read(&mut c, "F1")[0][0], 21);

    let mut c = sales();
    c.run("data.removeDuplicates", json!({ "range": "A1:C6", "columns": ["A"], "header": true })).unwrap();
    assert_eq!(read(&mut c, "A1:A4"), json!([["who"], ["Ann"], ["Bob"], ["Cy"]]));
    c.run("edit.undo", json!({})).unwrap();
    assert_eq!(read(&mut c, "A6")[0][0], "Bob");

    let mut c = book(&[&["a,b,c"], &["1,2,3"]]);
    c.run("data.textToColumns", json!({ "range": "A1:A2", "delimiters": [","] })).unwrap();
    assert_eq!(read(&mut c, "A1:C2"), json!([["a", "b", "c"], [1, 2, 3]]));

    let mut c = book(&[&["Ada Lovelace", "Ada"], &["Alan Turing"], &["Emmy Noether"]]);
    c.ask("go", json!({ "reference": "B1:B3" })).unwrap();
    c.run("data.flashFill", json!({ "range": "B1:B3" })).unwrap();
    assert_eq!(read(&mut c, "B1:B3"), json!([["Ada"], ["Alan"], ["Emmy"]]));

    let mut c = book(&[&["1", "Mon"], &["3"]]);
    c.run("edit.autoFill", json!({ "source": "A1:A2", "target": "A1:A5" })).unwrap();
    c.run("edit.autoFill", json!({ "source": "B1", "target": "B1:B3" })).unwrap();
    assert_eq!(read(&mut c, "A1:B5"), json!([[1, "Mon"], [3, "Tue"], [5, "Wed"], [7, null], [9, null]]));
    let r = c.run("edit.replace", json!({ "what": "Tue", "with": "Sat", "all": true })).unwrap();
    assert_eq!((r["replaced"].clone(), read(&mut c, "B2")[0][0].clone()), (json!(1), json!("Sat")));
}

#[test]
fn asks_what_if_and_keeps_rules() {
    let mut c = book(&[&["7", "=A1*3+1"]]);
    let r = c.run("data.goalSeek", json!({ "set": "B1", "to": 100, "changing": "A1" })).unwrap();
    assert!((r["value"].as_f64().unwrap() - 33.0).abs() < 0.01, "{r}");
    c.run("data.scenarioAdd", json!({ "name": "low", "changing": "A1", "values": [2] })).unwrap();
    c.run("data.scenarioShow", json!({ "name": "low" })).unwrap();
    assert_eq!(read(&mut c, "B1")[0][0], 7);
    c.ask("go", json!({ "reference": "D1" })).unwrap();
    c.run("data.validation", json!({ "type": "list", "formula1": "yes,no" })).unwrap();
    assert!(c.ask("commit", json!({ "cell": "D1", "input": "maybe" })).is_err(), "not in the list");
    c.ask("commit", json!({ "cell": "D1", "input": "yes" })).unwrap();
    c.run("review.protectSheet", json!({})).unwrap();
    assert!(c.ask("commit", json!({ "cell": "A1", "input": "9" })).is_err(), "the sheet is locked");
    c.run("review.unprotectSheet", json!({})).unwrap();
    c.ask("commit", json!({ "cell": "A1", "input": "9" })).unwrap();
}

#[test]
fn a_pivot_table_adds_up() {
    let mut c = sales();
    c.run("insert.pivotTable", json!({ "source": "Sheet1!$A$1:$C$6", "destination": "Sheet1!H3", "rows": ["who"], "columns": ["what"], "values": ["n"] })).unwrap();
    let t = read(&mut c, "H3:K9").to_string();
    for want in ["\"Ann\",5,3,8", "\"Bob\",2,10,12", "7,14,21"] {
        assert!(t.contains(want), "{want} in {t}");
    }
    c.ask("commit", json!({ "cell": "C2", "input": "30" })).unwrap();
    c.run("pivot.refresh", json!({})).unwrap();
    assert!(read(&mut c, "H3:K9").to_string().contains("7,41,48"));
}

#[test]
fn every_kind_of_file_and_a_password() {
    let dir = std::env::temp_dir().join(format!("shade-grid-right-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let at = |n: &str| dir.join(n).to_string_lossy().into_owned();
    for ext in ["xlsx", "csv"] {
        let mut c = sales();
        c.ask("commit", json!({ "cell": "D2", "input": "=C2*2" })).unwrap();
        if ext == "csv" { c.run("file.exportCsv", json!({ "path": at("a.csv") })).unwrap() } else { c.ask("save", json!({ "path": at(&format!("a.{ext}")) })).unwrap() };
        let mut d = Client::new::<Grid>();
        d.ask("open", json!({ "path": at(&format!("a.{ext}")) })).unwrap();
        assert_eq!(read(&mut d, "A2:D3"), json!([["Ann", "tea", 3, 6], ["Bob", "tea", 10, null]]), "{ext}");
        // and again, under the same name, over what was there
        d.ask("commit", json!({ "cell": "C2", "input": "4" })).unwrap();
        d.ask("save", json!({ "path": at(&format!("a.{ext}")) })).unwrap_or_else(|e| panic!("{ext}: {e}"));
        let mut e = Client::new::<Grid>();
        e.ask("open", json!({ "path": at(&format!("a.{ext}")) })).unwrap();
        assert_eq!(read(&mut e, "C2")[0][0], 4, "{ext}");
    }
    // (GridCraft opens files with a password but can't write them)
    let mut c = sales();
    c.ask("save", json!({ "path": at("p.xlsx") })).unwrap();
    std::fs::write(at("p.xlsx"), craft_offcrypto::encrypt(&std::fs::read(at("p.xlsx")).unwrap(), "s3cret").unwrap()).unwrap();
    let mut d = Client::new::<Grid>();
    assert!(d.ask("open", json!({ "path": at("p.xlsx") })).unwrap_err().to_lowercase().contains("password"));
    assert!(d.ask("open", json!({ "path": at("p.xlsx"), "password": "wrong" })).unwrap_err().to_lowercase().contains("password"));
    d.ask("open", json!({ "path": at("p.xlsx"), "password": "s3cret" })).unwrap();
    assert_eq!(read(&mut d, "C3")[0][0], 10);
    let e = &mut d;
    e.run("file.exportPdf", json!({ "path": at("a.pdf") })).unwrap();
    assert!(std::fs::read(at("a.pdf")).unwrap().starts_with(b"%PDF"));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn bars_follow_the_numbers() {
    let mut c = Client::new::<Grid>();
    c.ask("new", json!({})).unwrap();
    for (i, n) in [10, 20, 40].iter().enumerate() {
        c.run("cell.set", json!({ "cell": format!("A{}", i + 1), "input": n.to_string() })).unwrap();
        c.run("cell.set", json!({ "cell": format!("B{}", i + 1), "input": (n * 100).to_string() })).unwrap();
    }
    c.run("home.conditionalFormat", json!({ "range": "A1:A3", "rule": { "type": "dataBar" } })).unwrap();
    let bars = |c: &Client| -> Vec<f64> { c.state["window"]["cells"].as_array().unwrap().iter().filter(|x| x["c"] == 0).filter_map(|x| x["bar"][0].as_f64()).collect() };
    let first = bars(&c);
    assert_eq!(first.len(), 3);
    // another rule leaves these as they were
    c.run("home.conditionalFormat", json!({ "range": "B1:B3", "rule": { "type": "iconSet", "set": "3Arrows" } })).unwrap();
    assert_eq!(bars(&c), first);
    // a bigger number makes the others shorter
    c.ask("commit", json!({ "cell": "A1", "input": "400" })).unwrap();
    let now = bars(&c);
    assert!(now[0] > now[2] && now[2] < first[2], "{first:?} {now:?}");
}
