.pragma library
// What an attachment is, from its name (and MIME type when known): how it previews, its icon.

function ext(name) {
    const i = (name || "").lastIndexOf(".");
    return i > 0 ? name.slice(i + 1).toLowerCase() : "";
}

// image · pdf · video · audio · text (previewed in the app) · other (opened outside)
function kind(name, type) {
    const e = ext(name), t = (type || "").toLowerCase();
    if (["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "avif", "heic"].indexOf(e) >= 0 || t.startsWith("image/")) return "image";
    if (e === "pdf" || t === "application/pdf") return "pdf";
    if (["mp4", "webm", "mov", "mkv", "m4v"].indexOf(e) >= 0 || t.startsWith("video/")) return "video";
    if (["mp3", "m4a", "ogg", "opus", "wav", "flac", "aac"].indexOf(e) >= 0 || t.startsWith("audio/")) return "audio";
    if (["txt", "csv", "md", "log", "json", "xml", "yaml", "yml", "ini", "conf"].indexOf(e) >= 0 || t === "text/plain" || t === "text/csv") return "text";
    return "other";
}

function icon(name, type) {
    const e = ext(name);
    const byExt = { zip: "file-zip", rar: "file-zip", "7z": "file-zip", gz: "file-zip", tar: "file-zip",
                    doc: "file-doc", docx: "file-doc", odt: "file-doc", rtf: "file-doc",
                    xls: "file-xls", xlsx: "file-xls", ods: "file-xls", csv: "file-csv",
                    html: "file-html", htm: "file-html", md: "file-md", svg: "file-svg" };
    if (byExt[e]) return byExt[e];
    const k = kind(name, type);
    return { image: "file-image", pdf: "file-pdf", video: "file-video", audio: "file-audio", text: "file-text" }[k] || "file";
}

// Gmail's colours for the kinds, so a PDF reads as one at a glance
function tint(name, type) {
    const e = ext(name), k = kind(name, type);
    if (k === "pdf") return "#ea4335";
    if (k === "image") return "#d93025";
    if (["doc", "docx", "odt", "rtf"].indexOf(e) >= 0) return "#4285f4";
    if (["xls", "xlsx", "ods", "csv"].indexOf(e) >= 0) return "#0f9d58";
    if (["ppt", "pptx", "odp"].indexOf(e) >= 0) return "#f4b400";
    if (k === "video" || k === "audio") return "#a142f4";
    return "#8a8f98";
}
