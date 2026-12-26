.pragma library
// What is known about formats, and how a command is made of the settings of an output. No QML in
// here: tests/recipe.mjs runs it as it is.
//
// The settings `p` of an output are a HandBrake preset, field for field as its own JSON has them, so
// that presets go in and out unchanged. What HandBrake has no field for is ours and starts with "x"
// (xTarget: MB, xFf: an output ffmpeg makes); it is taken out before HandBrake sees it.

const containers = [["av_mp4", "MP4", "mp4"], ["av_mkv", "MKV", "mkv"], ["av_mov", "QuickTime", "mov"], ["av_webm", "WebM", "webm"]];
const speeds = "ultrafast superfast veryfast faster fast medium slow slower veryslow placebo".split(" ");
const av1 = ["10", "9", "8", "7", "6", "5", "4", "3", "2", "1", "0", "-1"];
const levels264 = "auto 1.0 1b 1.1 1.2 1.3 2.0 2.1 2.2 3.0 3.1 3.2 4.0 4.1 4.2 5.0 5.1 5.2 6.0 6.1 6.2".split(" ");
const levels265 = "auto 1.0 2.0 2.1 3.0 3.1 4.0 4.1 5.0 5.1 5.2 6.0 6.1 6.2".split(" ");
const levelsAv1 = "auto 2.0 2.1 2.2 2.3 3.0 3.1 3.2 3.3 4.0 4.1 4.2 4.3 5.0 5.1 5.2 5.3 6.0 6.1 6.2 6.3".split(" ");
// q: [best, worst, step, usual]; passes: can be told a bitrate in several passes
const x264 = { presets: speeds, tunes: ["", "film", "animation", "grain", "stillimage", "psnr", "ssim", "fastdecode", "zerolatency"], levels: levels264, q: [0, 51, 0.5, 21], passes: true, turbo: true, into: ["av_mp4", "av_mkv", "av_mov"] };
const x265 = { presets: speeds, tunes: ["", "psnr", "ssim", "grain", "zerolatency", "fastdecode", "animation"], levels: levels265, q: [0, 51, 0.5, 23], passes: true, turbo: true, into: ["av_mp4", "av_mkv", "av_mov"] };
const svt = { presets: av1, tunes: ["", "vq", "psnr", "ssim", "iq", "ms-ssim", "vmaf", "fastdecode"], levels: levelsAv1, q: [0, 63, 1, 30], passes: true, into: ["av_mp4", "av_mkv", "av_webm"] };
const vp9 = { presets: "veryfast faster fast medium slow slower veryslow".split(" "), tunes: ["", "screen", "film"], q: [0, 63, 0.5, 31], passes: true, into: ["av_mkv", "av_webm", "av_mp4"] };
const encoders = {
    x264: Object.assign({ name: "H.264", profiles: ["auto", "baseline", "main", "high", "high422", "high444"] }, x264),
    x264_10bit: Object.assign({ name: "H.264 10-bit", profiles: ["auto", "high10", "high422", "high444"] }, x264),
    x265: Object.assign({ name: "H.265 (HEVC)", profiles: ["auto", "main", "mainstillpicture", "main444-8", "main444-intra"] }, x265),
    x265_10bit: Object.assign({ name: "H.265 10-bit", profiles: ["auto", "main10", "main422-10", "main444-10"] }, x265),
    x265_12bit: Object.assign({ name: "H.265 12-bit", profiles: ["auto", "main12", "main422-12", "main444-12"] }, x265),
    svt_av1: Object.assign({ name: "AV1", profiles: ["auto", "main"] }, svt),
    svt_av1_10bit: Object.assign({ name: "AV1 10-bit", profiles: ["auto", "main"] }, svt),
    VP9: Object.assign({ name: "VP9", profiles: ["auto"] }, vp9),
    VP9_10bit: Object.assign({ name: "VP9 10-bit", profiles: ["auto"] }, vp9),
    VP8: { name: "VP8", presets: vp9.presets, tunes: [""], profiles: ["auto"], q: [0, 63, 0.5, 10], passes: true, into: ["av_mkv", "av_webm"] },
    ff_prores: { name: "ProRes", profiles: ["proxy", "lt", "standard", "hq", "4444", "4444xq"], into: ["av_mov", "av_mkv"] },
    dnxhr: { name: "DNxHR", profiles: ["lb", "sq", "hq"], into: ["av_mov", "av_mkv"] },
    dnxhr_10bit: { name: "DNxHR 10-bit", profiles: ["hqx", "444"], into: ["av_mov", "av_mkv"] },
    ffv1: { name: "FFV1 (lossless)", presets: ["default", "preservation"], profiles: ["auto"], into: ["av_mkv"] },
    mpeg4: { name: "MPEG-4", profiles: ["auto"], q: [1, 31, 1, 6], passes: true, into: ["av_mp4", "av_mkv", "av_mov"] },
    mpeg2: { name: "MPEG-2", profiles: ["auto", "simple", "main", "high", "422"], q: [1, 31, 1, 6], passes: true, into: ["av_mp4", "av_mkv", "av_mov"] },
    theora: { name: "Theora", profiles: ["auto"], q: [63, 0, 1, 45], passes: true, into: ["av_mkv"] }
};
// graphics cards' own, where this HandBrake has them
const hardware = { nvenc: "NVIDIA", qsv: "Intel", vce: "AMD" };
function encoder(id) {
    if (encoders[id]) return encoders[id];
    const m = /^(nvenc|qsv|vce)_(h264|h265|av1|vp9)(_10bit)?$/.exec(id || "");
    const n = m ? ({ h264: "H.264", h265: "H.265", av1: "AV1", vp9: "VP9" })[m[2]] + (m[3] ? " 10-bit" : "") + " (" + hardware[m[1]] + ")" : id || "";
    return { name: n, hardware: true, presets: m && m[1] === "nvenc" ? ["fastest", "faster", "fast", "medium", "slow", "slower", "slowest"] : ["speed", "balanced", "quality"], profiles: ["auto"], q: [0, 51, 0.5, 24], into: ["av_mp4", "av_mkv", "av_mov"] };
}

const sounds = {
    av_aac: { name: "AAC", rates: true, into: ["av_mp4", "av_mkv", "av_mov"] },
    ac3: { name: "Dolby Digital (AC-3)", rates: true, into: ["av_mp4", "av_mkv", "av_mov"] },
    eac3: { name: "Dolby Digital Plus (E-AC-3)", rates: true, into: ["av_mp4", "av_mkv", "av_mov"] },
    truehd: { name: "Dolby TrueHD", into: ["av_mp4", "av_mkv"] },
    mp3: { name: "MP3", rates: true, into: ["av_mp4", "av_mkv", "av_mov"] },
    opus: { name: "Opus", rates: true, into: ["av_mp4", "av_mkv", "av_webm"] },
    vorbis: { name: "Vorbis", rates: true, into: ["av_mkv", "av_webm"] },
    flac16: { name: "FLAC 16-bit", into: ["av_mp4", "av_mkv"] },
    flac24: { name: "FLAC 24-bit", into: ["av_mp4", "av_mkv"] },
    alac16: { name: "ALAC 16-bit", into: ["av_mp4", "av_mkv", "av_mov"] },
    alac24: { name: "ALAC 24-bit", into: ["av_mp4", "av_mkv", "av_mov"] },
    pcm16: { name: "PCM 16-bit", into: ["av_mkv", "av_mov"] },
    pcm24: { name: "PCM 24-bit", into: ["av_mkv", "av_mov"] },
    copy: { name: "Passthrough", copies: true, into: ["av_mp4", "av_mkv", "av_mov", "av_webm"] }
};
function sound(id) { return /^copy:/.test(id) ? { name: "Passthrough " + id.slice(5).toUpperCase(), copies: true, into: sounds.copy.into } : sounds[id] || { name: id, into: [] } }
const mixes = [["", "Automatic"], ["mono", "Mono"], ["left_only", "Left only"], ["right_only", "Right only"], ["stereo", "Stereo"], ["dpl2", "Dolby Pro Logic II"], ["5point1", "5.1"], ["6point1", "6.1"], ["7point1", "7.1"]];

// the filters, as fields of the preset: [field, name, choices]
const strengths = [["ultralight", "Ultralight"], ["light", "Light"], ["medium", "Medium"], ["strong", "Strong"]];
const more = strengths.concat([["stronger", "Stronger"], ["verystrong", "Very strong"]]);
const off = [["off", "Off"]], own = [["custom", "Custom"]];
const filters = [
    { icon: "rows", name: "Deinterlace", lines: [
        ["PictureDetelecine", "Detelecine", off.concat([["default", "On"]], own), "PictureDetelecineCustom"],
        ["PictureCombDetectPreset", "Interlace detection", off.concat([["default", "Default"], ["permissive", "Less sensitive"], ["fast", "Fast"]], own), "PictureCombDetectCustom"],
        ["PictureDeinterlaceFilter", "Deinterlace", off.concat([["deinterlace", "Yadif"], ["decomb", "Decomb"], ["bwdif", "Bwdif"]])],
        ["PictureDeinterlacePreset", "Method", { deinterlace: [["default", "Default"], ["skip-spatial", "Skip spatial check"], ["bob", "Bob"]].concat(own), decomb: [["default", "Default"], ["bob", "Bob"], ["eedi2", "EEDI2"], ["eedi2bob", "EEDI2 bob"]].concat(own), bwdif: [["default", "Default"], ["bob", "Bob"]].concat(own) }, "PictureDeinterlaceCustom", "PictureDeinterlaceFilter"]] },
    { icon: "broom", name: "Noise", lines: [
        ["PictureDenoiseFilter", "Denoise", off.concat([["nlmeans", "NLMeans"], ["hqdn3d", "HQDN3D"], ["bm3d", "BM3D"]])],
        ["PictureDenoisePreset", "Strength", { nlmeans: strengths.concat(own), hqdn3d: strengths.concat(own), bm3d: [["medium", "Medium"], ["strong", "Strong"]].concat(own) }, "PictureDenoiseCustom", "PictureDenoiseFilter"],
        ["PictureDenoiseTune", "Tune", { nlmeans: [["none", "None"], ["film", "Film"], ["grain", "Grain"], ["highmotion", "High motion"], ["animation", "Animation"], ["tape", "Tape"], ["sprite", "Sprite"]] }, "", "PictureDenoiseFilter"],
        ["PictureChromaSmoothPreset", "Chroma smooth", off.concat(more, own), "PictureChromaSmoothCustom"]] },
    { icon: "=toolsharpen", name: "Detail", lines: [
        ["PictureSharpenFilter", "Sharpen", off.concat([["unsharp", "Unsharp"], ["lapsharp", "Lapsharp"]])],
        ["PictureSharpenPreset", "Strength", { unsharp: more.concat(own), lapsharp: more.concat(own) }, "PictureSharpenCustom", "PictureSharpenFilter"],
        ["PictureSharpenTune", "Tune", { unsharp: [["none", "None"], ["ultrafine", "Ultrafine"], ["fine", "Fine"], ["medium", "Medium"], ["coarse", "Coarse"], ["verycoarse", "Very coarse"]], lapsharp: [["none", "None"], ["film", "Film"], ["grain", "Grain"], ["animation", "Animation"], ["sprite", "Sprite"]] }, "", "PictureSharpenFilter"],
        ["PictureDeblockPreset", "Deblock", off.concat(more, own), "PictureDeblockCustom"],
        ["PictureDebandPreset", "Deband", off.concat([["default", "On"]], own), "PictureDebandCustom"]] },
    { icon: "=colorbalance", name: "Color", lines: [
        ["PictureColorspacePreset", "Convert to", off.concat([["bt709", "BT.709 (SDR)"], ["bt2020", "BT.2020"], ["bt601-6-525", "BT.601 NTSC"], ["bt601-6-625", "BT.601 PAL"]], own), "PictureColorspaceCustom"],
        ["VideoColorRange", "Range", [["auto", "Same as source"], ["limited", "Limited"], ["full", "Full"]]],
        ["VideoPasshtruHDRDynamicMetadata", "Dynamic HDR metadata", [["all", "Keep"], ["hdr10plus", "HDR10+ only"], ["dolbyvision", "Dolby Vision only"], ["none", "Remove"]]]] }
];
// per track: [key, name, choices]; the choices are what HandBrake is told
const soundFilters = [
    ["loudnorm", "Loudness", [["", "Off"], ["i=-14:lra=11:tp=-1", "-14 LUFS, streaming"], ["i=-16:lra=11:tp=-1.5", "-16 LUFS, podcast"], ["i=-23:lra=7:tp=-2", "-23 LUFS, broadcast"]]],
    ["acompressor", "Compressor", [["", "Off"], ["light", "Light"], ["moderate", "Moderate"], ["strong", "Strong"], ["nightmode", "Night mode"]]],
    ["dialoguenhance", "Dialogue boost", [["", "Off"], ["original=1:enhance=1:voice=2", "Light"], ["original=0.8:enhance=2:voice=4", "Strong"]]],
    ["afftdn", "Noise reduction", [["", "Off"], ["noise_reduction=12:noise_floor=-50", "Light"], ["noise_reduction=24:noise_floor=-40", "Strong"]]],
    ["agate", "Noise gate", [["", "Off"], ["light", "Light"], ["moderate", "Moderate"], ["strong", "Strong"]]],
    ["adeclick", "Declick", [["", "Off"], ["window=55:overlap=75:arorder=2:threshold=2:burst=2", "On"]]],
    ["adeclip", "Declip", [["", "Off"], ["window=55:overlap=75:arorder=8:threshold=10", "On"]]],
    ["alimiter", "Limiter", [["", "Off"], ["level_in=1:level_out=1:limit=0.9:attack=5:release=50", "On"]]],
    ["crossfeed", "Headphone crossfeed", [["", "Off"], ["strength=0.2:range=0.5:slope=0.5", "On"]]],
    ["stereowiden", "Stereo width", [["", "Off"], ["delay=20:feedback=0.3:crossfeed=0.3:drymix=0.8", "On"]]]
];

// ── what HandBrake doesn't write: ffmpeg does. fields: which settings the format page shows
const outside = {
    mp3: { name: "MP3", group: "Audio", ext: "mp3", fields: ["kbps", "rate", "mix", "loud"], args: f => ["-vn", "-c:a", "libmp3lame", "-b:a", f.kbps + "k"], d: { kbps: 256 } },
    m4a: { name: "AAC", group: "Audio", ext: "m4a", fields: ["kbps", "rate", "mix", "loud"], args: f => ["-vn", "-c:a", "aac", "-b:a", f.kbps + "k", "-movflags", "+faststart"], d: { kbps: 256 } },
    opus: { name: "Opus", group: "Audio", ext: "opus", fields: ["kbps", "mix", "loud"], args: f => ["-vn", "-c:a", "libopus", "-b:a", f.kbps + "k"], d: { kbps: 160 } },
    flac: { name: "FLAC", group: "Audio", ext: "flac", fields: ["rate", "mix", "loud"], args: () => ["-vn", "-c:a", "flac"], d: {} },
    wav: { name: "WAV", group: "Audio", ext: "wav", fields: ["bits", "rate", "mix", "loud"], args: f => ["-vn", "-c:a", "pcm_s" + (f.bits || 24) + "le"], d: { bits: 24 } },
    gif: { name: "Animated GIF", group: "Images", ext: "gif", fields: ["fps", "width"], picture: true, args: () => ["-an", "-loop", "0"], graph: v => v + ",split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4", d: { fps: 15, width: 640 } },
    webp: { name: "Animated WebP", group: "Images", ext: "webp", fields: ["fps", "width", "quality"], picture: true, args: f => ["-an", "-c:v", "libwebp_anim", "-loop", "0", "-q:v", f.quality], d: { fps: 20, width: 720, quality: 75 } },
    png: { name: "PNG sequence", group: "Images", ext: "png", many: true, fields: ["fps", "width"], picture: true, args: () => ["-an"], d: { fps: 0, width: 0 } },
    jpg: { name: "JPEG sequence", group: "Images", ext: "jpg", many: true, fields: ["fps", "width", "quality"], picture: true, args: f => ["-an", "-q:v", Math.round(31 - f.quality * 0.29)], d: { fps: 0, width: 0, quality: 90 } },
    tiff: { name: "TIFF sequence", group: "Images", ext: "tiff", many: true, fields: ["fps", "width"], picture: true, args: () => ["-an"], d: { fps: 0, width: 0 } },
    mxf: { name: "MXF, XDCAM HD422", group: "Broadcast and disc", ext: "mxf", fields: ["standard"], args: f => ["-vf", "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:-1:-1,setsar=1,fps=" + rateOf(f) + ",format=yuv422p", "-c:v", "mpeg2video", "-b:v", "50M", "-minrate", "50M", "-maxrate", "50M", "-bufsize", "36408333", "-g", f.standard === "ntsc" ? 15 : 12, "-bf", 2, "-c:a", "pcm_s24le", "-ar", 48000], d: { standard: "pal" } },
    avi: { name: "AVI, Xvid", group: "Broadcast and disc", ext: "avi", fields: ["quality", "width"], picture: true, args: f => ["-c:v", "mpeg4", "-vtag", "xvid", "-q:v", Math.max(1, Math.round(31 - f.quality * 0.3)), "-c:a", "libmp3lame", "-b:a", "192k"], d: { quality: 90, width: 0, fps: 0 } },
    dvd: { name: "DVD video", group: "Broadcast and disc", ext: "mpg", fields: ["standard", "wide"], args: f => ["-target", f.standard + "-dvd", "-aspect", f.wide === false ? "4:3" : "16:9"], frame: f => { const h = f.standard === "ntsc" ? 480 : 576, a = f.wide === false ? 4 / 3 : 16 / 9, w = Math.round(h * a / 2) * 2; return "scale=" + w + ":" + h + ":force_original_aspect_ratio=decrease,pad=" + w + ":" + h + ":-1:-1,scale=720:" + h }, d: { standard: "pal", wide: true } },
    bluray: { name: "Blu-ray video", group: "Broadcast and disc", ext: "m2ts", fields: ["standard", "mbps"], args: f => ["-vf", "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:-1:-1,setsar=1,fps=" + (f.standard === "ntsc" ? "24000/1001" : "24") + ",format=yuv420p", "-c:v", "libx264", "-preset", "slow", "-profile:v", "high", "-level", "4.1", "-b:v", f.mbps + "M", "-maxrate", "40M", "-bufsize", "30M", "-x264-params", "bluray-compat=1:force-cfr=1:keyint=24:open-gop=1:slices=4:aud=1:nal-hrd=vbr", "-c:a", "ac3", "-b:a", "640k", "-ar", 48000, "-f", "mpegts", "-mpegts_m2ts_mode", 1], d: { standard: "ntsc", mbps: 25 } }
};
function rateOf(f) { return f.standard === "ntsc" ? "30000/1001" : "25" }

// what HandBrake says of its presets: the graphics cards' encoders in its --help, the list of
// --preset-list (without those that need a card which isn't here), one preset of --preset-export
function cardsIn(help) { const m = help.match(/\b(nvenc|qsv|vce)_(h264|h265|av1|vp9)(_10bit)?\b/g) || []; return m.filter((x, i) => m.indexOf(x) === i) }
function presetsIn(text, cards) {
    const l = [], card = (k) => cards.some(c => c.indexOf(k) === 0); let group = "";
    for (const s of text.split("\n")) {
        if (/^\S.*\/$/.test(s)) group = s.slice(0, -1);
        else if (/^ {4}\S/.test(s) && group.length) l.push({ name: s.trim(), group: group, note: "" });
        else if (/^ {8}\S/.test(s) && l.length) l[l.length - 1].note += (l[l.length - 1].note.length ? " " : "") + s.trim();
    }
    return l.filter(p => p.group !== "CLI Defaults" && (/NVENC/.test(p.name) ? card("nvenc") : /QSV/.test(p.name) ? card("qsv") : /VCN/.test(p.name) ? card("vce") : !/ MF |VideoToolbox/.test(p.name)));
}
function presetIn(text) { try { return JSON.parse(text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1)).PresetList[0] || null } catch (e) { return null } }
// every preset there is: one's own (as presets.json keeps them), HandBrake's, what ffmpeg makes
function presetList(mine, stock) {
    return Array.from(mine || []).map(m => ({ name: m.name, group: "My presets", own: true, note: says(m.p) })).concat(stock, Object.keys(outside).map(k => ({ name: outside[k].name, group: outside[k].group, kind: k, note: "" })));
}

function clone(o) { return JSON.parse(JSON.stringify(o)) }
function isFf(p) { return !!(p && p.xFf) }
function ext(p) { if (isFf(p)) return outside[p.xFf.kind].ext; const c = containers.find(c => c[0] === p.FileFormat); return c ? c[2] : "mp4" }
function lengthOf(src, o) {
    const all = src.seconds || 0, r = (o && o.range) || {};
    if (r.chapters && (src.chapters || []).length) return src.chapters.slice(r.chapters[0] - 1, r.chapters[1]).reduce((s, c) => s + c.seconds, 0);
    return Math.max(0, Math.min(all || Infinity, r.to > 0 ? r.to : all) - (r.from || 0));
}

// what goes together with the container; the rest of the settings stay
function fit(p) {
    p = clone(p);
    if (isFf(p)) return p;
    if (encoder(p.VideoEncoder).into.indexOf(p.FileFormat) < 0) useEncoder(p, p.FileFormat === "av_webm" ? "VP9" : p.FileFormat === "av_mkv" ? "x265_10bit" : "x264");
    for (const t of p.AudioList || []) if (sound(t.AudioEncoder).into.indexOf(p.FileFormat) < 0) t.AudioEncoder = p.FileFormat === "av_webm" ? "opus" : p.FileFormat === "av_mov" && /flac/.test(t.AudioEncoder) ? "alac24" : "av_aac";
    if (sound(p.AudioEncoderFallback || "").into.indexOf(p.FileFormat) < 0) p.AudioEncoderFallback = p.FileFormat === "av_webm" ? "opus" : "av_aac";
    return p;
}
// another encoder: what the last one was told means nothing to it
function useEncoder(p, id) {
    const e = encoder(id), was = encoder(p.VideoEncoder), l = e.presets || [];
    p.VideoEncoder = id;
    if (l.indexOf(p.VideoPreset) < 0) p.VideoPreset = l === av1 ? "6" : l.indexOf("medium") >= 0 ? "medium" : l[0] || "auto";
    if ((e.tunes || [""]).indexOf(p.VideoTune) < 0) p.VideoTune = "";
    if ((e.profiles || []).indexOf(p.VideoProfile) < 0) p.VideoProfile = e.profiles[0] === "proxy" ? "standard" : e.profiles[0];
    if ((e.levels || ["auto"]).indexOf(p.VideoLevel) < 0) p.VideoLevel = "auto";
    if (was.presets !== e.presets || was.tunes !== e.tunes) p.VideoOptionExtra = "";
    if (!e.passes) p.VideoMultiPass = false;
    if (!e.q) p.VideoQualityType = 2;
    if (e.q && (!was.q || was.q.join() !== e.q.join())) p.VideoQualitySlider = e.q[3];
    return p;
}

// the tracks a source gets under a preset, spelled out so that each can be changed
function tracks(src, p) {
    if (isFf(p)) return (src.audio || []).length ? [{ from: 1 }] : [];
    const all = src.audio || [], langs = Array.from(p.AudioLanguageList || []).filter(l => l !== "any"), any = !langs.length;
    if (!all.length || p.AudioTrackSelectionBehavior === "none") return [];
    let l = all.filter(t => any || langs.indexOf(t.lang) >= 0);
    if (!l.length) l = all.slice(0, 1);
    if (p.AudioTrackSelectionBehavior !== "all") l = any ? l.slice(0, 1) : langs.map(x => l.find(t => t.lang === x)).filter(t => t);
    const out = [], kinds = p.AudioList || [];
    l.forEach((t, i) => (p.AudioSecondaryEncoderMode && i ? kinds.slice(0, 1) : kinds).forEach(k => out.push({ from: t.n, encoder: k.AudioEncoder, kbps: k.AudioTrackQualityEnable ? 0 : k.AudioBitrate, quality: k.AudioTrackQualityEnable ? k.AudioTrackQuality : -1, mix: k.AudioMixdown === "none" ? "" : k.AudioMixdown || "", rate: k.AudioSamplerate || "auto", gain: k.AudioTrackGainSlider || 0, drc: k.AudioTrackDRCSlider || 0, name: "", fx: {} })));
    return out;
}
function captions(src, p) {
    const all = src.subs || [], how = p.SubtitleTrackSelectionBehavior || "none", langs = Array.from(p.SubtitleLanguageList || []).filter(l => l !== "any");
    if (how === "none" || isFf(p)) return [];
    const l = all.filter(t => !langs.length || langs.indexOf(t.lang) >= 0);
    return (how === "all" ? l : l.slice(0, 1)).map(t => ({ from: t.n, burn: false, forced: false, usual: false, name: "" }));
}

function kbpsFor(src, o) {
    const secs = lengthOf(src, o), snd = (o.audio || []).reduce((s, t) => s + (t.kbps > 0 ? t.kbps : 192), 0);
    return secs > 0 ? Math.max(50, Math.floor(o.p.xTarget * 8000 * 0.985 / secs - snd)) : 0;
}
// the preset as HandBrake reads it, under a name of ours
function forHandBrake(src, o) {
    const p = clone(o.p);
    if (p.xTarget > 0) { p.VideoQualityType = 1; p.VideoAvgBitrate = kbpsFor(src, o); p.VideoMultiPass = true }
    for (const k of Object.keys(p)) if (k.charAt(0) === "x" && !/^x264/.test(k)) delete p[k];
    return { PresetList: [Object.assign(p, { PresetName: "shade", Folder: false, Default: false, ChildrenArray: [], Type: 1 })], VersionMajor: 78, VersionMinor: 0, VersionMicro: 0 };
}
const plain = s => String(s || "").replace(/[,"\\\n]/g, " ").trim();
// the arguments for HandBrakeCLI. `sample`: { from, seconds } encodes only that piece
function handBrake(src, o, file, presetFile, sample) {
    const a = ["--json", "--no-stdin", "--preset-import-file", presetFile, "-Z", "shade", "-i", src.path, "-t", String(src.title || 1), "-o", file];
    const r = o.range || {};
    if (sample) a.push("--start-at", "seconds:" + sample.from, "--stop-at", "seconds:" + sample.seconds);
    else if (r.chapters) a.push("-c", r.chapters[0] + "-" + r.chapters[1]);
    else {
        if (r.from > 0) a.push("--start-at", "seconds:" + r.from);
        if (r.to > 0) a.push("--stop-at", "seconds:" + +(r.to - (r.from || 0)).toFixed(3));
    }
    if (o.angle > 1) a.push("--angle", String(o.angle));
    const t = o.audio || [];
    if (!t.length) a.push("-a", "none");
    else {
        const row = (flag, f, usual) => { const l = t.map(f); if (l.some(v => v !== usual)) a.push(flag, l.join(",")) };
        a.push("-a", t.map(x => x.from).join(","), "-E", t.map(x => x.encoder).join(","));
        row("-B", x => sound(x.encoder).rates && x.kbps > 0 ? x.kbps : "", "");
        row("-Q", x => sound(x.encoder).rates && !(x.kbps > 0) && x.quality >= 0 ? x.quality : "", "");
        row("-6", x => sound(x.encoder).copies ? "" : x.mix || "", "");
        row("-R", x => sound(x.encoder).copies ? "auto" : x.rate || "auto", "auto");
        row("--gain", x => sound(x.encoder).copies ? 0 : x.gain || 0, 0);
        row("-D", x => sound(x.encoder).copies ? 0 : x.drc || 0, 0);
        row("-A", x => plain(x.name), "");
        for (const f of soundFilters) { const l = t.map(x => sound(x.encoder).copies ? "" : (x.fx || {})[f[0]] || ""); if (l.some(v => v)) a.push("--" + f[0] + "=" + l.join(",")) }
    }
    const s = (o.subs || []).filter(x => x.from !== undefined), at = f => s.findIndex(f) + 1;
    a.push("-s", s.length ? s.map(x => x.from).join(",") : "none");
    if (s.length) {
        a.push("--subtitle-burned=" + (at(x => x.burn) || "none"), "--subtitle-default=" + (at(x => x.usual && !x.burn) || "none"));
        const forced = s.map((x, i) => x.forced ? i + 1 : 0).filter(n => n);
        if (forced.length) a.push("--subtitle-forced=" + forced.join(","));
        if (s.some(x => x.name)) a.push("-S", s.map(x => plain(x.name)).join(","));
    }
    for (const k of ["srt", "ssa"]) {
        const l = (o.subs || []).filter(x => x.file && (k === "ssa") === /\.(ass|ssa)$/i.test(x.file));
        if (!l.length) continue;
        a.push("--" + k + "-file", l.map(x => x.file).join(","), "--" + k + "-lang", l.map(x => x.lang || "und").join(","), "--" + k + "-offset", l.map(x => Math.round(x.offset || 0)).join(","));
        if (k === "srt") a.push("--srt-codeset", l.map(x => x.codeset || "UTF-8").join(","));
        const b = l.findIndex(x => x.burn) + 1, d = l.findIndex(x => x.usual && !x.burn) + 1;
        if (b) a.push("--" + k + "-burn=" + b);
        if (d) a.push("--" + k + "-default=" + d);
    }
    return a;
}
// the arguments for ffmpeg
function ffmpeg(src, o, file) {
    const f = Object.assign({}, outside[o.p.xFf.kind].d, o.p.xFf), k = outside[f.kind], r = o.range || {}, a = ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats"];
    let from = r.from || 0, to = r.to || 0;
    if (r.chapters && (src.chapters || []).length) { const at = n => src.chapters.slice(0, n).reduce((s, c) => s + c.seconds, 0); from = at(r.chapters[0] - 1); to = at(r.chapters[1]) }
    if (from > 0) a.push("-ss", from);
    if (to > 0) a.push("-t", +(to - from).toFixed(3));
    a.push("-i", src.path);
    const sounds_ = o.audio && o.audio.length ? o.audio[0].from - 1 : 0;
    if (k.group === "Audio") a.push("-map", "0:a:" + sounds_);
    else if (k.group === "Images") a.push("-map", "0:v:0");
    else { a.push("-map", "0:v:0"); if (o.audio && o.audio.length) a.push("-map", "0:a:" + sounds_ + "?") }
    if (k.picture) {
        const v = [f.fps > 0 ? "fps=" + f.fps : "", f.width > 0 ? "scale='min(" + f.width + ",iw)':-2:flags=lanczos" : ""].filter(x => x).join(",");
        if (k.graph) a.push("-vf", k.graph(v || "null")); else if (v) a.push("-vf", v);
    }
    if (k.frame) a.push("-vf", k.frame(f));
    a.push(...k.args(f));
    if (f.loud) a.push("-af", "loudnorm=I=" + f.loud + ":TP=-1.5:LRA=11" + (f.kind === "flac" ? ",aresample=" + (f.rate > 0 ? f.rate : 48000) + ",asetnsamples=4096:p=0" : ""));      // FLAC wants even frames
    if (f.rate > 0) a.push("-ar", f.rate); else if (f.loud && k.group === "Audio" && f.kind !== "opus") a.push("-ar", 48000);
    if (f.mix > 0) a.push("-ac", f.mix);
    a.push(file);
    return a.map(String);
}

// what an output is, in a few words
function says(p) {
    if (isFf(p)) { const k = outside[p.xFf.kind], f = Object.assign({}, k.d, p.xFf); return [k.name, k.fields.indexOf("kbps") >= 0 ? f.kbps + " kbit/s" : "", f.width > 0 ? "up to " + f.width + " px" : "", f.fps > 0 ? f.fps + " fps" : ""].filter(x => x).join(" · ") }
    const c = containers.find(c => c[0] === p.FileFormat), h = p.PictureHeight, e = encoder(p.VideoEncoder);
    return [c ? c[1] : "", e.name, h > 0 ? "up to " + h + "p" : "source size", p.xTarget > 0 ? p.xTarget + " MB" : !e.q ? p.VideoProfile : p.VideoQualityType === 1 ? p.VideoAvgBitrate + " kbit/s" : "quality " + p.VideoQualitySlider].join(" · ");
}
// a title of HandBrake's scan as it is kept
function source(path, t, name) {
    const g = t.Geometry || {}, d = t.Duration || {}, c = t.Color || {}, secs = (d.Ticks || 0) / 90000 || (d.Hours || 0) * 3600 + (d.Minutes || 0) * 60 + (d.Seconds || 0);
    return { path: path, title: t.Index || 1, name: name, seconds: secs, w: g.Width || 0, h: g.Height || 0, par: g.PAR && g.PAR.Den ? g.PAR.Num / g.PAR.Den : 1, fps: t.FrameRate && t.FrameRate.Den ? t.FrameRate.Num / t.FrameRate.Den : 0, codec: t.VideoCodec || "", bits: c.BitDepth || 8,
        hdr: c.Transfer === 16 ? "HDR10" : c.Transfer === 18 ? "HLG" : "", interlaced: t.InterlaceDetected === true, crop: Array.from(t.Crop || [0, 0, 0, 0]), angles: t.AngleCount || 1,
        audio: Array.from(t.AudioList || []).map((a, i) => ({ n: a.TrackNumber || i + 1, text: a.Description || a.Language, lang: a.LanguageCode || "und" })),
        subs: Array.from(t.SubtitleList || []).map((s, i) => ({ n: s.TrackNumber || i + 1, text: s.Language || "Unknown", lang: s.LanguageCode || "und", kind: s.SourceName || s.Format || "" })),
        chapters: Array.from(t.ChapterList || []).map(c => ({ name: c.Name || "", seconds: ((c.Duration || {}).Ticks || 0) / 90000 || ((c.Duration || {}).Hours || 0) * 3600 + ((c.Duration || {}).Minutes || 0) * 60 + ((c.Duration || {}).Seconds || 0) })) };
}
function clock(s) { s = Math.max(0, Math.round(s)); const two = n => (n < 10 ? "0" : "") + n, h = Math.floor(s / 3600); return (h ? h + ":" + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ":" + two(s % 60) }
function readClock(t) { const l = String(t).trim().split(":").map(Number); return l.some(isNaN) ? NaN : l.reduce((s, n) => s * 60 + n, 0) }
function bytes(n) { return n >= 1e9 ? (n / 1e9).toFixed(2) + " GB" : n >= 1e6 ? (n / 1e6).toFixed(n < 1e7 ? 1 : 0) + " MB" : Math.max(1, Math.round(n / 1e3)) + " KB" }
