# shade-film

Cut, title, grade, mix and export a film. The window is Shade (`../common`, with the panels' controls of `../office/ui`);
the engine is storytold's [FilmCraft](https://github.com/storytold/filmcraft) (MIT or Apache-2.0), at a pinned commit.

    ./install.sh            # needs Rust 1.100+, ALSA, the Qt the other apps use, network the first time; the first build is long
    shade-film [file]       # a .fcproj, a video, a timeline of another editor; `shade-film demo:` opens a film to try things on

- No menus along the top. What can be brought in is at the left (media, files, effects, titles, words, screenplay, voice), what a thing
  is set to at the right (clip, color, sound, mixer, markers, history, sequence, export), the film under both.
- Names: the word every video editor uses (proxy, render, ripple delete, interpret footage), one word per thing, never a description of it.
- **Ctrl+K finds everything**: all of the engine's commands and effects by name. Those that need to be told something ask
  for it in a form made from the engine's own description of them, so nothing it can do is out of reach.
- Effects, transitions and looks are shown as they would make this very picture.
- Click the film's name at the top for the project as a whole: missing files, small copies to edit with, taking everything
  along in one folder, copies kept, room it takes, what went wrong. Kept templates stand on the start page.
- Media can be pictures, a list, a table with columns, or laid out by hand. Shift+T (or a double-click on a cut) opens the
  trim view; the columns under the picture compare it with another moment.
- Colors never come from the engine: `engine/src/state.rs` sends a label as `@Name` ("" when nobody chose one) and `Main.qml` turns
  it into the theme's (`labels`, `trackInk`, `kindInk`, `tone`). Picture tracks take turns through the Material accents, sound
  tracks through the terminal's colors; a color chosen by hand stays.
- Exports go through Shade Encode (`../encode`): the film is rendered to a ProRes 422 HQ master (`engine/src/outside.rs`), captions beside
  it as SRT, and handed over with preset, name and folder. "Quick export" is FilmCraft's own encoder and its queue.
- In quick export, H.265, AV1 and AVI are made by `ffmpeg` from a ProRes master that is deleted afterwards (normal color, not HDR); DivX, Xvid
  and DV files are converted to ProRes beside the original when they are brought in. Without `ffmpeg` neither is offered.
- Settings > Keys changes any key, or takes the keys of another editor.

| Keys | |
|---|---|
| Space, J K L | play; back, stop, forward |
| I O, M | in, out, marker |
| V, C | choose, split (the other tools name theirs) |
| , . | put the source in, or over what is there |
| Ctrl+K, Ctrl+, | find anything, settings |
| Ctrl+B, Ctrl+I | the left and the right panel |
| Ctrl+E, Ctrl+S | export, save |

## How it is put together

`engine/` is a static library behind the office apps' bridge (`../office/engine/bridge`). `state.rs` tells the window what
there is, `lib.rs` answers it, `pictures.rs`/`sample.rs` draw (monitors, thumbnails, scopes, previews), `player.rs` and
`ahead.rs` play, `outside.rs` has `ffmpeg` do what FilmCraft can't. Every change goes through a FilmCraft command (`app.run(id, params)`), so undo and automation see all of it.

`engine/examples/drive.rs` runs a script against the engine without a window; `dump.rs` lists its commands.

A layer of a title has two numbers: the `graphics.*` commands count the layers alone, `effects.*` count all effects of the clip.
