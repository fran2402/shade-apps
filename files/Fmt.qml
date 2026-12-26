pragma Singleton
import QtQuick
import Shade

// How files read: sizes, dates, git letters and tag colours, the same in every panel.
QtObject {
    function size(b) {
        if (b === undefined || b === null || b < 0) return "—";
        const u = ["B", "KB", "MB", "GB", "TB"];
        let i = 0, v = b;
        while (v >= 1024 && i < u.length - 1) { v /= 1024; ++i; }
        return (i === 0 || v >= 10 ? Math.round(v) : v.toFixed(1)) + " " + u[i];
    }
    // Today 20:58 · Yesterday 09:10 · 24 Nov 16:40 · 12 Oct 2025
    function when(d) {
        if (!d || isNaN(d.getTime())) return "";
        const now = new Date();
        const day = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const days = Math.round((today - day) / 86400000);
        const hm = Qt.formatTime(d, "HH:mm");
        if (days === 0) return "Today " + hm;
        if (days === 1) return "Yesterday " + hm;
        if (d.getFullYear() === now.getFullYear()) return Qt.formatDate(d, "d MMM") + " " + hm;
        return Qt.formatDate(d, "d MMM yyyy");
    }
    function whenLong(d) {
        if (!d || isNaN(d.getTime())) return "";
        return when(d) + (d.getFullYear() === new Date().getFullYear() ? "" : " " + Qt.formatTime(d, "HH:mm"));
    }
    function gitColor(code) {
        return code === "M" ? Theme.yellow : code === "A" || code === "U" ? Theme.green
             : code === "D" || code === "C" ? Theme.red : Theme.secondary;
    }
    readonly property var tagColors: [Theme.primary, Theme.secondary, Theme.tertiary, Theme.orange, Theme.green, Theme.yellow, Theme.red]
    function tagColor(i) { return tagColors[i % tagColors.length]; }
    // what a repository's folder carries inside its icon
    function repoMark(repo) {
        return repo === "github" ? "github-logo" : repo === "gitlab" ? "gitlab-logo" : repo === "git" ? "git-branch" : "";
    }
    // folder: a folder drawn in the accent (repositories keep their own colour)
    function iconColor(icon, folder) {
        return icon === "github-logo" ? Theme.textPrimary : icon === "gitlab-logo" || icon === "git-branch" ? Theme.orange
             : folder ? Theme.primary : icon === "file-pdf" ? Theme.red : icon === "file-image" || icon === "file-svg" ? Theme.green
             : icon === "file-zip" ? Theme.orange : Theme.textMuted;
    }
    // what the thumbnail provider can draw: pictures, documents (MuPDF), a video's frame / music's cover (ffmpeg)
    readonly property var pageRe: /\.(pdf|epub|cbz|xps|oxps|fb2|mobi|docx|xlsx|pptx|hwpx)$/i
    readonly property var mediaRe: /\.(mp4|mkv|webm|mov|avi|m4v|mpe?g|wmv|flv|ogv|mp3|flac|m4a|ogg|opus)$/i
    function isPage(name) { return pageRe.test(name || "") }
    function hasPicture(m) {
        return !!m && !m.isDir && (m.icon === "file-image" || m.icon === "file-svg" || isPage(m.name) || mediaRe.test(m.name));
    }
    function thumb(m, width) {
        return hasPicture(m) ? "image://thumb/" + Math.round(width) + "/" + m.modified.getTime() + "/" + encodeURIComponent(m.path) : "";
    }
    // a document's page (thumbs.cpp reads the number after the date)
    function page(m, width, n) { return "image://thumb/" + Math.round(width) + "/" + m.modified.getTime() + "." + n + "/" + encodeURIComponent(m.path); }
    // whether a path is a folder: from the last listing it was seen in (Main sets it)
    property var isDir: (p) => false
    // the deepest place a path is under: a phone, Nextcloud, a drive, home (null: only /)
    function rootOf(p) {
        let best = null;
        for (const r of Ops.roots.concat([{ path: homePath, name: homePath.split("/").pop(), icon: "house", remote: false }]))
            if ((p === r.path || p.startsWith(r.path + "/")) && (!best || r.path.length > best.path.length)) best = r;
        return best;
    }
    // a folder's name, or the place's own (a phone's storage is "Pixel 7", not "0")
    function label(p) {
        const r = rootOf(p);
        return r && r.path === p ? r.name : p.split("/").pop() || "/";
    }
    // on another machine (a phone, rclone, sshfs …): nothing that reads every file, like measuring
    function isRemote(p) { const r = rootOf(p); return !!r && !!r.remote }
    // ~/thesis for paths under home
    // sizes and dates start with the biggest / newest
    function bigFirst(sortKey) { return sortKey === "size" || sortKey === "modified" || sortKey === "created"; }
    // what the two directions are called: [ascending, descending]
    function directions(sortKey) {
        return sortKey === "size" ? ["Smallest first", "Largest first"]
             : sortKey === "modified" || sortKey === "created" ? ["Oldest first", "Newest first"] : ["A to Z", "Z to A"];
    }
    function tilde(p) { return p && p.startsWith(homePath) ? "~" + p.slice(homePath.length) : p; }
}
