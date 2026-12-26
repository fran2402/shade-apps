# shade-encode

A queue that turns videos into other formats. HandBrakeCLI encodes (`sudo pacman -S handbrake-cli`); ffmpeg writes
what HandBrake doesn't: audio files, GIF and WebP, image sequences, MXF, AVI, and the video files for DVD and Blu-ray.

- `recipe.js`: what is known about formats, and the commands. The settings of an output are a HandBrake preset, field for
  field, so presets go in and out of HandBrake. Fields of our own start with `x` and are taken out first.
- `encoder.h/.cpp`: one run of a program: progress, pause (SIGSTOP), stop, log.
- `Main.qml`: the queue, the watch folders, what the parts share. An output is made as `.name.part-N.ext` and gets its name
  when it is whole; a file that is there is never overwritten.
- `~/.local/share/shade-encode`: `queue.json`, `presets.json`, `favorites.json`, `logs/`.
- One window has the queue: a later start hands its files to it over a socket (`main.cpp`, `$XDG_RUNTIME_DIR/shade-encode`)
  and ends. Both go through `take()` in `Main.qml`. `--preset --name --folder --subtitles --start --once`: see `--help`.
- `~/.cache/shade-encode/from-film`: masters from Shade Film's export page. Only files in there are deleted: with `--once`
  when every output of it is done, else when it is removed from the queue.
- Shade Film shows the presets too: it compiles this `recipe.js` in and reads `presets.json` and `favorites.json`.
- `SHADE_HANDBRAKE=/path/HandBrakeCLI` uses another HandBrake.

Test: `node tests/recipe.mjs clip.mkv [HandBrakeCLI] [pattern]` encodes a short clip (two audio tracks) with every codec,
filter group and format, and looks at the results with ffprobe.

Keys: Ctrl+O add · Ctrl+Return start or pause · Ctrl+D duplicate · Ctrl+S save as preset · Delete remove · Ctrl+B / Ctrl+I panels · Ctrl+F presets.
