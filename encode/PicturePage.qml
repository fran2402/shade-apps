import QtQuick
import Shade
import ShadeOffice
import "recipe.js" as R

// How large the picture gets, what is cut off it, what is put around it.
PanelPage {
    id: g
    required property var app
    readonly property var p: app.out && !R.isFf(app.out.p) ? app.out.p : ({})
    readonly property var src: app.job ? app.job.src : ({ w: 0, h: 0, crop: [0, 0, 0, 0] })
    readonly property string turn: p.PictureRotate || "angle=0:hflip=0"
    readonly property int angle: Number((/angle=(\d+)/.exec(turn) || [0, 0])[1])
    readonly property bool flip: /hflip=1/.test(turn)
    readonly property var sizes: [[0, 0, "Source size"], [7680, 4320, "4320p, 8K"], [3840, 2160, "2160p, 4K"], [2560, 1440, "1440p"], [1920, 1080, "1080p"], [1280, 720, "720p"], [1024, 576, "576p"], [854, 480, "480p"], [640, 360, "360p"]]
    readonly property var size: sizes.find(s => s[0] === (p.PictureWidth || 0) && s[1] === (p.PictureHeight || 0)) || sizes.find(s => s[1] === (p.PictureHeight || 0) && s[1] > 0)
    Part {
        icon: "frame-corners"; text: "size"; context: g.src.w + " × " + g.src.h
        Pick { name: "resolution limit"; from: g.sizes.map(s => [s[1], s[2]]).concat(g.size ? [] : [[-1, "Custom"]]); now: g.size ? g.size[1] : -1; onPicked: (v) => { const s = g.sizes.find(s => s[1] === v); if (s) g.app.put({ PictureWidth: s[0], PictureHeight: s[1], PictureUseMaximumSize: true }) } }
        Pairs { model: [{ name: "width", value: g.p.PictureWidth || "auto" }, { name: "height", value: g.p.PictureHeight || "auto" }]; onTyped: (i, v) => g.app.put(i ? { PictureHeight: Math.max(0, Math.round(v / 2) * 2) } : { PictureWidth: Math.max(0, Math.round(v / 2) * 2) }) }
        SwitchLine { name: "enlarge smaller videos"; on: g.p.PictureAllowUpscaling === true; onToggled: (v) => g.app.put({ PictureAllowUpscaling: v }) }
        SwitchLine { name: "keep aspect ratio"; on: g.p.PictureKeepRatio === true; onToggled: (v) => g.app.put({ PictureKeepRatio: v }) }
        Pick { name: "pixel aspect"; from: [["off", "Square pixels"], ["auto", "Automatic"], ["loose", "Close to source"], ["custom", "Custom"]]; now: g.p.PicturePAR; onPicked: (v) => g.app.put({ PicturePAR: v }) }
        Pairs { visible: g.p.PicturePAR === "custom"; model: [{ name: "pixel width", value: g.p.PicturePARWidth }, { name: "pixel height", value: g.p.PicturePARHeight }]; onTyped: (i, v) => { if (v >= 1) g.app.put(i ? { PicturePARHeight: Math.round(v) } : { PicturePARWidth: Math.round(v) }) } }
        Pick { name: "divisible by"; from: [[2, "2"], [4, "4"], [8, "8"], [16, "16"]]; now: g.p.PictureModulus; onPicked: (v) => g.app.put({ PictureModulus: v }) }
    }
    Part {
        icon: "crop"; text: "crop"
        Pick { name: "mode"; from: [[0, "Automatic"], [1, "Conservative"], [2, "None"], [3, "Custom"]]; now: g.p.PictureCropMode; onPicked: (v) => { const c = v === 3 && g.p.PictureCropMode !== 3 ? { PictureTopCrop: g.src.crop[0], PictureBottomCrop: g.src.crop[1], PictureLeftCrop: g.src.crop[2], PictureRightCrop: g.src.crop[3] } : {}; g.app.put(Object.assign({ PictureCropMode: v, PictureAutoCrop: v < 2 }, c)) } }
        Pairs { visible: g.p.PictureCropMode === 3; model: ["Top", "Bottom", "Left", "Right"].map(n => ({ name: n, value: g.p["Picture" + n + "Crop"] || 0 })); onTyped: (i, v) => { const o = {}, n = ["Top", "Bottom", "Left", "Right"][i], most = (i < 2 ? g.src.h : g.src.w) - 32 - (g.p["Picture" + ["Bottom", "Top", "Right", "Left"][i] + "Crop"] || 0); o["Picture" + n + "Crop"] = Math.max(0, Math.min(most, Math.round(v / 2) * 2)); g.app.put(o) } }
        Txt { visible: g.p.PictureCropMode < 2; width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: Array.from(g.src.crop).some(c => c > 0) ? "Black bars found: " + g.src.crop[0] + " top, " + g.src.crop[1] + " bottom, " + g.src.crop[2] + " left, " + g.src.crop[3] + " right" : "No black bars found" }
    }
    Part {
        icon: "arrows-clockwise"; text: "rotate"
        Choices { columns: 4; model: [0, 90, 180, 270].map(a => ({ text: a + "°", id: a, on: g.angle === a })); onPicked: (i, m) => g.app.put({ PictureRotate: "angle=" + m.id + ":hflip=" + (g.flip ? 1 : 0) }) }
        SwitchLine { name: "flip horizontally"; on: g.flip; onToggled: (v) => g.app.put({ PictureRotate: "angle=" + g.angle + ":hflip=" + (v ? 1 : 0) }) }
    }
    Part {
        icon: "rectangle"; text: "borders"
        Pick { name: "add borders"; from: [["none", "None"], ["fill", "Fill the size"], ["letterbox", "Top and bottom"], ["pillarbox", "Left and right"], ["custom", "Custom"]]; now: g.p.PicturePadMode; onPicked: (v) => g.app.put({ PicturePadMode: v }) }
        Pick { visible: g.p.PicturePadMode !== "none"; name: "color"; from: [["black", "Black"], ["darkslategray", "Dark gray"], ["slategray", "Gray"], ["white", "White"]]; now: g.p.PicturePadColor; onPicked: (v) => g.app.put({ PicturePadColor: v }) }
        Pairs { visible: g.p.PicturePadMode === "custom"; model: ["Top", "Bottom", "Left", "Right"].map(n => ({ name: n, value: g.p["PicturePad" + n] || 0 })); onTyped: (i, v) => { const o = {}; o["PicturePad" + ["Top", "Bottom", "Left", "Right"][i]] = Math.max(0, Math.round(v / 2) * 2); g.app.put(o) } }
        Txt { visible: g.p.PicturePadMode === "fill"; width: parent.width; wrapMode: Text.Wrap; color: Theme.textMuted; font.pixelSize: Theme.fsSmall; text: "Every video gets exactly the size set above" }
    }
}
