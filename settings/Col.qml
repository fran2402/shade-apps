pragma Singleton
import QtQuick
import Shade

// Color arithmetic for the pickers: palette roles, HSL, contrast (WCAG), OKLCH and what a color
// looks like with color blindness. A color setting is stored as text: "#rrggbb", "#rrggbbaa", or a
// palette role with an opacity, "primary:0.6", which keeps following the wallpaper.
QtObject {
    // the roles a color can follow, in the order the picker shows them
    readonly property var roles: [
        ["primary", "accents, buttons, the active edge"], ["secondary", "quieter accents, chips"],
        ["tertiary", "sliders, meters, highlights"], ["ink", "text on the accent"],
        ["text", "body text and icons"], ["muted", "captions, hints, times"],
        ["outline", "edges and dividers"], ["ground", "behind solid surfaces"],
        ["success", "done, connected, synced"], ["warning", "warnings, modified"], ["error", "errors, danger buttons"]]
    // role → the theme key wallcolors.py fills (and colors.overrides replaces)
    readonly property var themeKey: ({ primary: "primary", secondary: "secondary", tertiary: "tertiary", ink: "primaryInk",
        text: "textPrimary", muted: "textFaint", ground: "base", success: "green", warning: "yellow", error: "red" })
    function role(name) {
        switch (name) {
        case "primary": return Theme.primary
        case "secondary": return Theme.secondary
        case "tertiary": return Theme.tertiary
        case "ink": return Theme.primaryInk
        case "text": return Theme.textPrimary
        case "muted": return Theme.textFaint
        case "outline": return Qt.rgba(0x95 / 255, 0x9b / 255, 0xa4 / 255, 1)
        case "ground": return Theme.base
        case "success": return Theme.green
        case "warning": return Theme.yellow
        case "error": return Theme.red
        }
        return Theme.textPrimary
    }
    readonly property var presets: ["#e06c75", "#e5918b", "#e5a46b", "#e5c07b", "#d9b77e", "#c5cb7e", "#98c379", "#8dd5be", "#56b6c2", "#93b3d8",
                                    "#61afef", "#aac3ff", "#c678dd", "#eda8ed", "#e8a0b4", "#ffffff", "#d7dae0", "#959ba4", "#4b5263", "#000000"]

    // ── stored text ↔ color
    function isRole(spec) { return typeof spec === "string" && /^[a-z]+(:[0-9.]+)?$/.test(spec) && spec !== "default" }
    function roleOf(spec) { return isRole(spec) ? spec.split(":")[0] : "" }
    // "#rrggbbaa" is ours (CSS order); Qt reads 8 hex digits as #aarrggbb, so parse it here
    function parse(text) {
        const t = String(text).trim();
        const m = /^#?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})?$/i.exec(t);
        if (m) return Qt.rgba(parseInt(m[1], 16) / 255, parseInt(m[2], 16) / 255, parseInt(m[3], 16) / 255, m[4] ? parseInt(m[4], 16) / 255 : 1);
        return Qt.color(t.length ? t : "#000000");
    }
    function col(c) {
        if (c === undefined || c === null || c === "") return Qt.rgba(0, 0, 0, 1);
        if (typeof c === "string") return parse(c);
        return c.r !== undefined ? Qt.rgba(c.r, c.g, c.b, c.a) : Qt.color(String(c));
    }
    function resolve(spec, fallback) {
        if (spec === undefined || spec === null || spec === "" || spec === "default") return fallback !== undefined ? col(fallback) : role("outline");
        if (isRole(spec)) {
            const p = spec.split(":"), c = role(p[0]), a = p.length > 1 ? Number(p[1]) : 1;
            return Qt.rgba(c.r, c.g, c.b, a);
        }
        return parse(spec);
    }
    function alpha(spec) { return resolve(spec).a }
    function hx(n) { const v = Math.round(Math.max(0, Math.min(1, n)) * 255).toString(16); return v.length < 2 ? "0" + v : v }
    function hex(c, withAlpha) { c = col(c); return "#" + hx(c.r) + hx(c.g) + hx(c.b) + (withAlpha && c.a < 0.999 ? hx(c.a) : "") }
    function hypr(c) { c = col(c); return "rgba(" + hx(c.r) + hx(c.g) + hx(c.b) + hx(c.a) + ")" }
    function qml(c) { c = col(c); return "#" + hx(c.a) + hx(c.r) + hx(c.g) + hx(c.b) }
    function rgb(c) { c = col(c); return Math.round(c.r * 255) + ", " + Math.round(c.g * 255) + ", " + Math.round(c.b * 255) }
    function hsl(c) { c = col(c); return [Math.max(0, c.hslHue) * 360, c.hslSaturation, c.hslLightness] }
    function fromHsl(h, s, l, a) { return Qt.hsla(((h % 360) + 360) % 360 / 360, Math.max(0, Math.min(1, s)), Math.max(0, Math.min(1, l)), a === undefined ? 1 : a) }
    function withAlpha(c, a) { c = col(c); return Qt.rgba(c.r, c.g, c.b, a) }

    // ── contrast
    function lin(x) { return x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4) }
    function luminance(c) { c = col(c); return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) }
    function ratio(a, b) { const x = luminance(a), y = luminance(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) }
    function grade(r) { return r >= 7 ? "AAA" : r >= 4.5 ? "AA" : r >= 3 ? "large" : "fail" }
    function gradeColor(g) { return g === "fail" ? Theme.red : g === "large" ? Theme.orange : Theme.green }

    // ── OKLCH, as wallcolors.py thinks of color
    function oklch(c) {
        c = col(c);
        const r = lin(c.r), g = lin(c.g), b = lin(c.b);
        const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
        const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
        const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
        const L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
        const A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
        const B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
        return [L, Math.sqrt(A * A + B * B), (Math.atan2(B, A) * 180 / Math.PI + 360) % 360];
    }
    // OKLCH → color, the chroma reduced until it fits sRGB (lightness and hue kept), as wallcolors.py's hex_oklch
    function fromOklch(L, C, h) {
        function lab(c) {
            const a = c * Math.cos(h * Math.PI / 180), b = c * Math.sin(h * Math.PI / 180);
            const l = Math.pow(L + 0.3963377774 * a + 0.2158037573 * b, 3);
            const m = Math.pow(L - 0.1055613458 * a - 0.0638541728 * b, 3);
            const s = Math.pow(L - 0.0894841775 * a - 1.2914855480 * b, 3);
            return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s];
        }
        const fits = (v) => v.every(x => x >= -1e-5 && x <= 1 + 1e-5);
        let v = lab(C);
        if (!fits(v)) {
            let lo = 0, hi = C;
            for (let i = 0; i < 20; i++) { const mid = (lo + hi) / 2; if (fits(lab(mid))) lo = mid; else hi = mid }
            v = lab(lo);
        }
        return Qt.rgba(enc(v[0]), enc(v[1]), enc(v[2]), 1);
    }
    function oklchText(c) { const o = oklch(c); return (o[0] * 100).toFixed(1) + "% " + o[1].toFixed(3) + " " + o[2].toFixed(0) + "°" }

    // ── color blindness (Machado 2009, full severity) and grayscale
    readonly property var cvdMats: ({
        protanopia: [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]],
        deuteranopia: [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]],
        tritanopia: [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]],
        grayscale: [[0.2126, 0.7152, 0.0722], [0.2126, 0.7152, 0.0722], [0.2126, 0.7152, 0.0722]] })
    function enc(x) { x = Math.max(0, Math.min(1, x)); return x <= 0.0031308 ? x * 12.92 : 1.055 * Math.pow(x, 1 / 2.4) - 0.055 }
    function cvd(c, kind) {
        c = col(c);
        const v = [lin(c.r), lin(c.g), lin(c.b)], m = cvdMats[kind];
        return Qt.rgba(enc(m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2]), enc(m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2]),
                       enc(m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2]), 1);
    }
    // a readable ink for text drawn on c
    function ink(c) { return luminance(c) > 0.35 ? "#1e2127" : "#e8eaed" }
}
