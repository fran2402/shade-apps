# shade-audio

Record, edit, restore, mix and export sound. The window is Shade (`../common`, with the panels' controls of `../office/ui`);
the engine is storytold's [SoundCraft](https://github.com/storytold/soundcraft) (MIT or Apache-2.0), at a pinned commit.

    ./install.sh            # needs Rust 1.100+, ALSA, the Qt the other apps use, network the first time; the first build is long
    shade-audio [file]      # a .scraft session or an audio file; `shade-audio demo:` opens a mixed session to try things on

- One app, no modes: a sound opened on its own fills the window as a large waveform over its spectrum. In a session with several
  tracks a double-click on a clip does the same for its track, Esc goes back to all of them.
- Effects at the left are applied to the selection ("apply") or played over the track ("add to rack"), where they can be changed
  later. With nothing selected in the waveform view they are applied to all of it.
- Restoration (noise print, hum, clicks, spectral gain and repair) is written here (`engine/src/restore.rs`), as are the spectrum and
  the analysis (`spectrum.rs`): SoundCraft has none of its own.
- Ripple edit is SoundCraft's Shuffle mode: on for a single file, off for a session.
- Loudness normalization on export never passes the true peak limit: material with high peaks stays below the target.
- An audio file that is opened becomes a session: Save writes a .scraft, Export writes audio. The file itself is never changed.
- MIDI and instrument tracks are played and mixed, their notes can't be edited. Surround, video and scripting of the engine aren't offered.
- Icons for sound are drawn in `../common/qml/Signs.qml` (`"=audio…"`).
- Unsaved work is kept in `~/.local/share/shade-audio` and offered on the home screen.

| Keys | |
|---|---|
| Space, Shift+Space, K | play or stop, record, stop where the playhead is |
| T V R Y E | time selection, move, razor, slip, spectral marquee |
| S, M, Ctrl+T, Delete | split, marker, trim to selection, delete |
| G, Q, L, D | snap to grid, ripple edit, loop, spectral display |
| Z, Shift+Z | selection to zero crossings, zoom to selection |
| = - \\ | zoom in, out, to fit |
| Ctrl+K | every command and effect by name |

Tests: `cd engine && cargo test --release --lib`.
