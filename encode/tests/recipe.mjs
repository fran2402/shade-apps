// Runs what recipe.js makes through the real programs: node tests/recipe.mjs clip.mkv [HandBrakeCLI]
// A third argument picks the checks whose name matches it (a regular expression), to run parts side by side.
// The clip needs two sound tracks and four seconds or more; a small one is quicker. Everything is written to a folder of its own in /tmp.
import { execFile } from "node:child_process";
import { readFileSync, writeFileSync, mkdtempSync, mkdirSync, rmSync, readdirSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const names = ["fit", "tracks", "captions", "useEncoder", "forHandBrake", "handBrake", "ffmpeg", "source", "outside", "ext", "encoders", "lengthOf", "readClock"];
const R = new Function(readFileSync(new URL("../recipe.js", import.meta.url), "utf8").replace(".pragma library", "") + "\nreturn {" + names.join() + "}")();
const clip = process.argv[2], hb = process.argv[3] || "HandBrakeCLI", dir = mkdtempSync(join(tmpdir(), "shade-encode-"));
const run = (cmd, args) => new Promise(done => execFile(cmd, args.map(String), { maxBuffer: 1 << 28 }, (e, out, err) => done({ code: e ? e.code || 1 : 0, out, err })));
const block = (t, name) => { const i = t.indexOf(name + ": {"); return i < 0 ? null : JSON.parse(t.slice(i + name.length + 2, t.indexOf("\n}\n", i) + 2)) };
const probe = async f => JSON.parse((await run("ffprobe", ["-v", "error", "-show_streams", "-show_format", "-of", "json", f])).out || "{}");
let bad = 0;
const check = (what, ok, more) => { if (!ok) bad++; console.log((ok ? "ok    " : "WRONG ") + what + (ok ? "" : "  " + (more || ""))) };

const scan = block((await run(hb, ["--json", "--scan", "-t", "0", "-i", clip])).out, "JSON Title Set");
const src = R.source(clip, scan.TitleList[0], "clip");
check("scan", src.seconds > 1 && src.w > 0 && src.audio.length === 2, JSON.stringify(src).slice(0, 300));
const preset = JSON.parse(await run(hb, ["-Z", "Fast 1080p30", "--preset-export", "x"]).then(r => r.out.slice(r.out.indexOf("{")))).PresetList[0];
const srt = join(dir, "a.srt");
writeFileSync(srt, "1\n00:00:00,500 --> 00:00:02,000\nHello\n");

async function encode(name, p, change, expect) {
    const o = { p: R.fit(p) };
    o.audio = R.tracks(src, o.p); o.subs = R.captions(src, o.p);
    if (change) change(o);
    const own = join(dir, name.replace(/\W+/g, "_")); mkdirSync(own);
    const k = R.outside[(o.p.xFf || {}).kind], file = join(own, k && k.many ? "f_%05d." + R.ext(o.p) : "o." + R.ext(o.p));
    let r;
    if (k) r = await run("ffmpeg", R.ffmpeg(src, o, file));
    else { const pf = join(own, "p.json"); writeFileSync(pf, JSON.stringify(R.forHandBrake(src, o))); r = await run(hb, R.handBrake(src, o, file, pf)) }
    const made = readdirSync(own).filter(f => f !== "p.json");
    if (r.code || !made.length) { check(name, false, (r.err || "").split("\n").filter(l => /rror|nvalid|nknown/.test(l)).slice(-3).join(" | ") || "no file"); return }
    const f = await probe(join(own, made[0])), v = f.streams.find(s => s.codec_type === "video"), a = f.streams.filter(s => s.codec_type === "audio"), s = f.streams.filter(s => s.codec_type === "subtitle");
    let why = ""; try { why = expect({ v, a, s, f: f.format, made, size: statSync(join(own, made[0])).size }) } catch (e) { why = String(e) }
    check(name, why === true, JSON.stringify({ v: v && [v.codec_name, v.width, v.height, v.pix_fmt, v.r_frame_rate], a: a.map(x => [x.codec_name, x.channels, x.sample_rate, x.tags]), s: s.length, d: f.format && f.format.duration, n: made.length }));
}
const P = (o) => Object.assign({}, preset, o), use = (id, o) => R.useEncoder(P(o), id);
const work = [];
for (const id of Object.keys(R.encoders)) work.push(["video " + id, use(id, { FileFormat: R.encoders[id].into[0], PictureHeight: 270, PictureWidth: 480 }), null, x => !!x.v && x.v.height === 270]);
work.push(["part of it", P({}), o => { o.range = { from: 1, to: 3 } }, x => Math.abs(x.f.duration - 2) < 0.25]);
work.push(["two sound tracks", P({ FileFormat: "av_mkv", AudioTrackSelectionBehavior: "all" }), o => { o.audio[1].encoder = "flac16"; o.audio[1].mix = "mono"; o.audio[0].name = "Main, one"; o.audio[0].fx = { loudnorm: "i=-16:lra=11:tp=-1.5", acompressor: "light" } }, x => x.a.length === 2 && x.a[1].codec_name === "flac" && x.a[1].channels === 1 && x.a[0].tags.title === "Main  one"]);
work.push(["no sound", P({}), o => { o.audio = [] }, x => x.a.length === 0]);
work.push(["subtitle file", P({ FileFormat: "av_mkv" }), o => { o.subs = [{ file: srt, lang: "eng", usual: true }] }, x => x.s.length === 1 && x.s[0].tags.language === "eng" && x.s[0].disposition.default === 1]);
work.push(["subtitle burned in", P({}), o => { o.subs = [{ file: srt, lang: "eng", burn: true }] }, x => x.s.length === 0]);
work.push(["target size", P({ xTarget: 1 }), null, x => x.size > 3e5 && x.size < 1.15e6]);
work.push(["custom crop", P({ PictureCropMode: 3, PictureAutoCrop: false, PictureTopCrop: 60, PictureBottomCrop: 60, PictureLeftCrop: 0, PictureRightCrop: 0 }), null, x => x.v.height === src.h - 120]);
work.push(["no crop, turned", P({ PictureCropMode: 2, PictureRotate: "angle=90:hflip=0" }), null, x => x.v.height > x.v.width]);
work.push(["filters", P({ PictureDenoiseFilter: "nlmeans", PictureDenoisePreset: "light", PictureSharpenFilter: "unsharp", PictureSharpenPreset: "light", PictureDeblockPreset: "light", PictureDebandPreset: "default", PictureDeinterlaceFilter: "bwdif", PictureColorspacePreset: "bt709", PictureHeight: 180, PictureWidth: 320 }), null, x => x.v.height === 180]);
work.push(["WebM", P({ FileFormat: "av_webm" }), null, x => x.v.codec_name === "vp9" && x.a[0].codec_name === "opus"]);
for (const kind of Object.keys(R.outside)) { const k = R.outside[kind]; work.push(["ffmpeg " + kind, { xFf: Object.assign({ kind }, k.d, k.fields.includes("loud") ? { loud: -16 } : {}) }, o => { o.range = { from: 1, to: 3 } }, x => k.many ? x.made.length > 40 && x.made.length < 60 : Math.abs((x.f.duration || 2) - 2) < 0.3]) }
const only = new RegExp(process.argv[4] || '.'); work.splice(0, work.length, ...work.filter(w => only.test(w[0])));
let next = 0;
await Promise.all(Array.from({ length: 5 }, async () => { while (next < work.length) await encode(...work[next++]) }));
rmSync(dir, { recursive: true });
console.log(bad ? bad + " wrong" : "all right");
process.exit(bad ? 1 : 0);
