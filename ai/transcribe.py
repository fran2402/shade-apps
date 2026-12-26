"""shade-transcribe's worker: faster-whisper on the CPU, progress as JSON lines on stdout."""
import json
import os
import sys
import threading
import time

ROOT = os.path.expanduser("~/.local/share/shade/ai/whisper")


def say(**kw):
    print(json.dumps(kw), flush=True)


def folder_size(path):
    total = 0
    for base, _dirs, files in os.walk(path):
        for f in files:
            try:
                total += os.path.getsize(os.path.join(base, f))
            except OSError:
                pass
    return total


def setup(name):
    from faster_whisper import utils
    repo = utils._MODELS.get(name)
    if not repo:
        sys.exit("no whisper model called " + name)
    out = os.path.join(ROOT, "models", name)
    os.makedirs(out, exist_ok=True)
    total = 0
    try:
        from huggingface_hub import HfApi
        info = HfApi().model_info(repo, files_metadata=True)
        total = sum((s.size or 0) for s in info.siblings)
    except Exception:
        pass
    done = threading.Event()

    def watch():
        while not done.is_set():
            say(status="downloading " + name, done=folder_size(out), total=total)
            time.sleep(0.7)
    threading.Thread(target=watch, daemon=True).start()
    utils.download_model(name, output_dir=out)
    done.set()
    say(status="ready", done=total, total=total)


# Who speaks when (sherpa-onnx: pyannote segmentation + a speaker embedding, both small ONNX
# models, offline, CPU), so each subtitle line takes its speaker's colour. Fetched on first use
# into the same folder; when that fails the subtitles are made all the same, in one colour.
VOICES = os.path.join(ROOT, "models", "voices")
VOICE_FILES = {
    "segmentation.onnx": ("https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-segmentation-models/"
                          "sherpa-onnx-pyannote-segmentation-3-0.tar.bz2", "sherpa-onnx-pyannote-segmentation-3-0/model.onnx"),
    "embedding.onnx": ("https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/"
                       "3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx", None),
}
# light enough to read on a dark picture, apart enough to tell at a glance
COLOURS = ["#ffe27a", "#8fd3ff", "#a6e3a1", "#ffb38a", "#c5b4ff", "#ff9ea8", "#9ff0e0", "#f5c2e7"]


def voice_setup():
    """sherpa-onnx in the venv and its two models; False if either can't be had."""
    import subprocess
    try:
        import sherpa_onnx  # noqa: F401
    except ImportError:
        say(status="fetching the voice separator", done=0, total=0)
        p = subprocess.run([sys.executable, "-m", "pip", "install", "--quiet", "--disable-pip-version-check", "sherpa-onnx"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, check=False)
        if p.returncode != 0:
            return False
    import tarfile
    import urllib.request
    os.makedirs(VOICES, exist_ok=True)
    for name, (url, member) in VOICE_FILES.items():
        dest = os.path.join(VOICES, name)
        if os.path.exists(dest):
            continue
        say(status="fetching the voice models", done=0, total=0)
        tmp = dest + ".part"
        try:
            urllib.request.urlretrieve(url, tmp)
            if member:
                with tarfile.open(tmp, "r:bz2") as t:
                    src = t.extractfile(member)
                    with open(dest + ".x", "wb") as f:
                        f.write(src.read())
                os.remove(tmp)
                os.replace(dest + ".x", dest)
            else:
                os.replace(tmp, dest)
        except Exception:
            for f in (tmp, dest + ".x"):
                if os.path.exists(f):
                    os.remove(f)
            return False
    return True


def voices(audio):
    """[(start, end, speaker)] for the whole sound, or [] when they can't be told apart."""
    if not voice_setup():
        return []
    import sherpa_onnx
    threads = max(1, (os.cpu_count() or 4) - 2)
    cfg = sherpa_onnx.OfflineSpeakerDiarizationConfig(
        segmentation=sherpa_onnx.OfflineSpeakerSegmentationModelConfig(
            pyannote=sherpa_onnx.OfflineSpeakerSegmentationPyannoteModelConfig(model=os.path.join(VOICES, "segmentation.onnx")),
            num_threads=threads),
        embedding=sherpa_onnx.SpeakerEmbeddingExtractorConfig(model=os.path.join(VOICES, "embedding.onnx"), num_threads=threads),
        clustering=sherpa_onnx.FastClusteringConfig(num_clusters=-1, threshold=0.7),
        min_duration_on=0.3, min_duration_off=0.5)
    if not cfg.validate():
        return []
    sd = sherpa_onnx.OfflineSpeakerDiarization(cfg)
    total = len(audio) / 16000

    def progress(done, all_, *_):
        say(status="telling the voices apart", done=total * done / max(1, all_), total=total)
        return 0
    say(status="telling the voices apart", done=0, total=total)
    try:
        res = sd.process(audio, callback=progress).sort_by_start_time()
    except Exception:
        return []
    return [(r.start, r.end, r.speaker) for r in res]


def speaker_of(turns, a, b):
    """The speaker heard most between a and b, or None."""
    best, most = None, 0.0
    for s, e, spk in turns:
        if e <= a:
            continue
        if s >= b:
            break
        o = min(b, e) - max(a, s)
        if o > most:
            best, most = spk, o
    return best


def srt_time(t):
    ms = int(round(t * 1000))
    h, ms = divmod(ms, 3600000)
    m, ms = divmod(ms, 60000)
    s, ms = divmod(ms, 1000)
    return f"{h:02}:{m:02}:{s:02},{ms:03}"


def decode(media):
    """The sound as 16 kHz mono floats, by ffmpeg: whatever the container, and no PyAV (its API
    moves faster than faster-whisper follows)."""
    import subprocess
    import numpy as np
    p = subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-i", media, "-vn", "-ac", "1", "-ar", "16000", "-f", "f32le", "-"],
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    if p.returncode != 0 or not p.stdout:
        sys.exit("couldn't read the sound: " + (p.stderr.decode(errors="replace").strip().splitlines() or ["no audio"])[-1])
    return np.frombuffer(p.stdout, dtype=np.float32).copy()


def transcribe(args):
    media = args[0]
    opt = {"--model": "large-v3-turbo", "--out": media.rsplit(".", 1)[0] + ".srt", "--lang": None}
    translate = "--translate" in args
    for i, a in enumerate(args):
        if a in opt and i + 1 < len(args):
            opt[a] = args[i + 1]
    from faster_whisper import WhisperModel
    path = os.path.join(ROOT, "models", opt["--model"])
    if not os.path.exists(os.path.join(path, "model.bin")):
        sys.exit("the model isn't here: Settings → Local AI → Speech to text")
    say(status="reading the sound", done=0, total=0)
    audio = decode(media)
    turns = voices(audio)
    # one voice is no reason for colour; more get theirs in order of first speaking
    order = []
    for _s, _e, spk in turns:
        if spk not in order:
            order.append(spk)
    if len(order) < 2:
        turns = []
    say(status="loading the model", done=0, total=0)
    model = WhisperModel(path, device="cpu", compute_type="int8", cpu_threads=max(1, (os.cpu_count() or 4) - 2))
    segments, info = model.transcribe(audio, language=opt["--lang"], task="translate" if translate else "transcribe",
                                      vad_filter=True, beam_size=1)
    say(status="transcribing", language=info.language, done=0, total=info.duration)
    tmp = opt["--out"] + ".part"
    with open(tmp, "w", encoding="utf-8") as f:
        for n, seg in enumerate(segments, 1):
            text = seg.text.strip()
            spk = speaker_of(turns, seg.start, seg.end) if turns else None
            if spk is not None:
                text = f'<font color="{COLOURS[order.index(spk) % len(COLOURS)]}">{text}</font>'
            f.write(f"{n}\n{srt_time(seg.start)} --> {srt_time(seg.end)}\n{text}\n\n")
            f.flush()
            say(status="transcribing", language=info.language, done=seg.end, total=info.duration)
    os.replace(tmp, opt["--out"])
    say(status="done", language=info.language, out=opt["--out"], speakers=len(order) if turns else 1, done=info.duration, total=info.duration)


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    if a[0] == "--setup":
        setup(a[1] if len(a) > 1 else "large-v3-turbo")
        voice_setup()
    else:
        transcribe(a)
