# shade apps

Desktop apps in the shade design language: glass windows that the compositor blurs, colours
that follow the wallpaper (the same `wallcolors.py` the bar runs), Maple Mono (SemiBold at its lightest) and Phosphor icons.

| app | what it is |
|---|---|
| `shade-pdf` | PDF / EPUB / XPS / CBZ viewer on MuPDF: thumbnails, outline, search, highlights and notes saved into the PDF |
| `shade-edit` | markdown editor, formatted as you type, saved as plain GitHub-flavoured markdown |
| `shade-files` | file manager: list or thumbnail grid, big previews, git status, tags, phones and cloud mounts, search through names and contents |
| `shade-settings` | settings for the whole desktop: Hyprland, the shell, network, sound, phone, power, apps, storage, updates |
| `shade-video` | video player on libmpv: subtitles (tracks, files, size, box, timing), chapters on the time line, a queue, A–B loop, picture in picture |
| `shade-photos` | a folder of pictures with a strip; edit: crop and turn, seven adjustments, looks; saving keeps the original |
| `shade-organizer` | mail (Herald's IMAP accounts), the calendar and tasks (chroncal) on one page |
| `shade-weather` | the forecast in detail (now, the next hours, 16 days, sun, moon, air, pollen, five models side by side) and a weather map: radar, satellite and twelve model layers over time |
| `shade-maps` | vector maps of OpenStreetMap, always light: search, places with photos and hours, directions with stops, lists, layers, 3D, measuring |

All are C++ with Qt Quick: no interpreter, pages render on worker threads.

## Build and install

```sh
sudo pacman -S --needed cmake qt6-base qt6-declarative libmupdf
sudo pacman -S --needed ripgrep libarchive git ffmpeg    # shade-files: content search, zip / extract, git, video frames
sudo pacman -S --needed pacman-contrib brightnessctl power-profiles-daemon bluez-utils   # shade-settings (optional: hyprsunset kdeconnect fprintd wluma)
sudo pacman -S --needed mpv ffmpeg                       # shade-video: libmpv; ffmpeg for the frames on the time line
sudo pacman -S --needed perl-image-exiftool              # shade-photos: the camera's details, kept when saving (optional)
sudo pacman -S --needed python-yaml                      # shade-organizer: reads Herald's accounts (the calendar uses chroncal, as the shell does)
sudo pacman -S --needed qt6-webengine qt6-positioning    # shade-weather, shade-maps: the map (MapLibre GL in Chromium), locating (optional: kdeconnect, to send a place to the phone)
./install.sh                    # → ~/.local/bin/shade-* + .desktop files
```

or by hand: `cmake -S . -B build && cmake --build build -j` and run `build/pdf/shade-pdf file.pdf`,
`build/editor/shade-edit note.md`, `build/files/shade-files ~/folder`.

## Hyprland

The windows are transparent (`Theme.panel` = 2 % of the glass colour), so with
`decoration.blur.enabled` they get the same blur as the shell's popups. The app ids are
`shade-pdf`, `shade-edit` and `shade-files` if you want window rules for them. Hyprland draws the 2 px border and
the 5 px rounding, as for every window.

## Layout

```
common/        QML module "Shade": Theme (tokens), Palette (wallpaper colours), Store (settings),
               Icon (Phosphor bold / fill / duotone), Button, IconButton, Seg, Field, Section,
               Header, Divider, Popup, Tip, Scroll
pdf/           PdfDocument (MuPDF), PageProvider (threaded page images), Main / PageView / Sidebar
editor/        DocumentHandler (formatting, shortcuts), markdownwriter (QTextDocument → markdown),
               Main / Files / BlockMenu
files/         FolderModel (listing, sorting, selection, git status, search), FileOps (copy / move
               queue, trash, archives, places, drives, KDE Connect, tags), ThumbProvider (MuPDF
               first pages, pictures), Main / Places / FileView / Preview / Crumbs / Menu
video/         MpvItem (libmpv drawn into the scene with OpenGL), Frames (ffmpeg stills, ffprobe facts),
               Main / Controls / Seek / SubMenu / AudioMenu / Side
photos/        Editor (the adjustments on a worker thread, image://shadeedit), Main / Viewer /
               CropCanvas / EditPanel / Details / Strip / ShareMenu
organizer/     organizer-mail.py (IMAP / SMTP, JSON lines over stdin / stdout), Mail (that helper as a
               QML singleton), Calendar (chroncal's CLI), Main / Sidebar / MailList / Reader / Week /
               Agenda / Compose / EventEdit
settings/      Sys (commands, files, D-Bus, drives, .desktop files), Hypr (hyprctl + its own config
               file), Cfg (the shared settings.json), Updates; one P<Page>.qml per page, built from
               SRow / Toggle / Slide / Drop / Group / Well / Kv / Keys / Chip / Meter / Note
```

Colours: `Palette` reads `~/.config/quickshell/wall/config.json`, runs
`~/.config/quickshell/shade/scripts/wallcolors.py` (or `$SHADE_DIR/scripts/…`) and caches the
result in `~/.cache/shade-apps/palette.json`, so a window opens in the right colours at once and
follows every wallpaper change.

## shade-pdf

| key | |
|---|---|
| Ctrl+O · drop a file | open |
| Ctrl+F, Enter / F3, Shift+F3 | find, next, previous |
| V · H · N | select text · highlighter · note |
| 1 – 5 | highlighter colour |
| drag | select (Ctrl+C copies) or highlight, depending on the tool |
| Ctrl+S | write highlights and notes into the file (incremental save when the PDF allows it) |
| Ctrl+Z · Ctrl+Shift+Z / Ctrl+Y | undo · redo highlights and notes (added, edited, deleted) |
| Ctrl+wheel, Ctrl± · Ctrl+0 · Ctrl+9 | zoom · fit width · fit page |
| J / K, Space, PgUp/PgDn, Home/End | scroll |
| Ctrl+B · Ctrl+Shift+B | thumbnails · outline & notes |
| click a note on the page | read it, edit it, change its colour or delete it (Ctrl+Enter saves) |

Each file reopens at the page and zoom it was left at. Links inside the document jump; web links
open in the browser. Closing with unsaved annotations asks first. When another program rewrites
the file (a LaTeX run), the viewer reloads it in place, keeping the zoom and the spot on the page;
with unsaved annotations it asks first.

## shade-edit

Type markdown and it turns into formatting: `# ` heading, `- ` list, `1. ` numbered,
`[ ] ` task, `> ` quote, ` ```lang ` + Enter code block. `/` on an empty line opens the block
menu. Enter on an empty item ends a list / quote / code block; Backspace at the start of a block
turns it back into a paragraph.

| key | |
|---|---|
| Ctrl+B / I / U, Ctrl+Shift+X, Ctrl+E, Ctrl+K | bold, italic, underline, strikethrough, code, link |
| Ctrl+0 – 3 | paragraph, heading 1 – 3 |
| Ctrl+Shift+8 / 7 / 9 | bullets, numbers, tasks |
| Ctrl+Enter, or click the box | tick a task |
| Ctrl+click | follow a link (`.md` links open in the editor) |
| Ctrl+Shift+M | markdown source |
| Ctrl+\\ | focus mode (hide the side panels) |
| Ctrl+N / O / S / Shift+S | new, open, save, save as |

Notes with a file save themselves a moment after you stop typing (only after an edit; opening a
file never rewrites it). Saving goes through a temporary file, so a crash never leaves half a note.

Known limits: math (`$…$`), footnotes and raw HTML aren't rendered, and may come back escaped
or dropped when a note containing them is edited and saved; the first save of a file also
normalises its markdown (list markers, table separators, escapes). Keep a copy (or git) of
notes that use those until they're supported.

## shade-files

| key | |
|---|---|
| ↑ ↓ · → · ← (list) | move · into the selected folder (its first item selected) · up, back out |
| Enter · double click | open (a folder: go in) |
| Alt+← · Alt+→ · Alt+↑ / Backspace · Alt+Home | back · forward · up · home (mouse back / forward buttons too) |
| Ctrl+L · click the path | type a path (`~` works) |
| Ctrl+F | search below this folder: names, and the text inside files (ripgrep) |
| type letters | jump to the first name starting with them |
| click · Ctrl+click · Shift+click / Shift+arrows · Ctrl+A | select one · add · range · all |
| Ctrl+C · Ctrl+X · Ctrl+V | copy · cut · paste files (the clipboard works with other file managers) |
| drag onto a folder, a place, the trash, another window or another app | move (Ctrl: copy); the drag carries a card with the first item and how many |
| F2 · Ctrl+Shift+N | rename · new folder |
| Ctrl+P | pin the selected folder (else this one) to places; again: unpin |
| Delete · Shift+Delete | to the trash · delete for good (asks) |
| Ctrl+1 · Ctrl+2 · Ctrl+H · Ctrl+I | list · grid · dotfiles · details panel |
| Ctrl+Alt+T | a terminal here (`$TERMINAL`, else kitty) |
| F5 | reread the folder, drives and phones |

There is no right-click menu: what a file allows is in the details panel on the right, and with
nothing selected the panel holds the folder's own actions (new folder, new file, paste, terminal,
pin). The panel shows the selection big: pictures; PDFs, EPUBs, Word / Excel /
PowerPoint files and SVGs as their first page (MuPDF); a video's frame or a song's cover (ffmpeg);
any text file (by its contents, not its name: .txt, .go, configs, no extension) as nvim shows it,
in your nvim config's colours (its first 1000 lines, plain until nvim is done; kept in
~/.cache/shade-apps/highlight); an archive's files as a tree. Below that: size
(folders are measured in the background, except on phones and network mounts), date, git state,
permissions, tags, and open, open with, rename, send to phone, compress / extract,
trash. Inside the trash they become put back and delete. When the window narrows, places go first;
the details panel stays until the folder needs the room.

Places lists pinned folders under the standard ones; click a pin's icon to give it another, × to
unpin. Devices lists the drives, linked folders (rclone mounts such as Nextcloud, sshfs, NFS / SMB,
GVfs shares) and phones over KDE Connect: a click on a connected phone mounts its storage and opens
it, and the path bar calls it by the phone's name. Drives are reread every 15 s on a worker thread,
so a network mount that hangs doesn't freeze the window.

Copies and moves run one after another on a worker thread, with progress, time left and a stop
button in the corner; a name that is taken gets ` (2)`. Tags (the tag button) live in
`~/.config/shade/shade-files.conf`, follow files you rename or move here, and a tag with no files
left goes away. Git status shows for each file and folder inside a repository, with the branch in
the path bar. The folder, view, sort and window size are kept.

Files dragged in from other apps land in the folder under the pointer (or the open folder,
outlined while you hover, with "move into" / "copy into" its name).

**As the system's file manager.** `install.sh` also installs `shade-files --service`, started by
D-Bus when an app asks for it:

- `org.freedesktop.FileManager1`: apps' "show in folder" opens shade-files with the file selected.
- the file chooser portal (`shade.portal`): apps' open / save / choose-folder dialogs become a
  shade-files window (app id `shade-files-chooser`, floated by a Hyprland window rule) with a bar
  at the bottom: the name to save under, the app's file types (the funnel), cancel and
  open / save. Enter or a double click on a file chooses it; Esc cancels.

To make it all the default:

```sh
xdg-mime default shade-files.desktop inode/directory
xdg-mime default shade-pdf.desktop application/pdf
xdg-mime default shade-edit.desktop text/markdown text/x-markdown text/plain
# ~/.config/xdg-desktop-portal/hyprland-portals.conf, under [preferred]:
#   org.freedesktop.impl.portal.FileChooser=shade
systemctl --user restart xdg-desktop-portal
```

Apps use the portal's dialog when they go through xdg-desktop-portal: Chromium / Electron apps
(VS Code, Discord …), Firefox-based browsers with `widget.use-xdg-desktop-portal.file-picker = 1`,
GTK apps with `GDK_DEBUG=portals` (GTK 4) or `GTK_USE_PORTAL=1` (GTK 3), Flatpaks. Qt apps on qt6ct
keep their own dialog.

## shade-settings

`shade-settings [page]` (page: appearance, lock, notify, accounts, display, workspaces, keyboard,
mouse, network, sound, phone, power, apps, storage, updates, about). Ctrl+F or `/` searches every
setting, Ctrl+PgUp / PgDn walks the pages.

Where each setting goes:

- **Hyprland** (glass, rounding, gaps, layout, monitors, keyboard, mouse, cursor, window rules,
  animations): applied at once with `hyprctl keyword` and kept in `~/.config/hypr/shade-settings.conf`.
  For them to survive a restart, hyprland.conf needs `source = ~/.config/hypr/shade-settings.conf`
  as its **last** line; the app shows a banner with a button that appends it. It never edits
  hyprland.conf otherwise, and keeps any line you add to its own file by hand.
- **The shell** (`~/.config/shade/settings.json`, flat keys such as `idle.timeout`): the shell
  watches the file. Wired today: do not disturb (`ipc call shade setDnd true|false`, `dndState`),
  the idle timeout, night-light temperature, muted apps, popup length and sound (it lists the
  apps that sent notifications in `~/.cache/shade/notify-apps.json`). Stored for the shell to pick
  up next: wallpaper rotation, bar modules and seconds, lock-screen options, dim / suspend,
  workspace count, volume step, power auto-saver, update interval.
- **The system** through its own tools: nmcli, bluetoothctl, pactl, kdeconnect-cli (D-Bus for its
  plugins and battery), powerprofilesctl, brightnessctl, hyprsunset, xdg-mime, XDG autostart.
  Root-only changes (battery care, lid and power-button actions in
  `/etc/systemd/logind.conf.d/50-shade.conf`, clearing the package cache) go through `pkexec` and
  ask for the password each time.
- **The shade apps** (font, interface size): their shared `Store`.

## shade-video

`shade-video [files or links…]`: one file plays and its folder becomes the queue; several: just
those. mpv underneath, so every format and hardware decoding (`hwdec=auto-safe`); links play
through yt-dlp when it's installed. It remembers where you stopped, the subtitle and audio track,
and their delays, for each file (`~/.local/state/shade-video/watch_later`).

Subtitles: the tracks in the file and `.srt` / `.ass` / `.vtt` files beside it are found
(`movie.en.srt` next to `movie.mkv`); others load from the menu or by dropping them on the picture.
Size, a dark box behind the text and the timing (Z / X) are in the menu; the text steps up out of
the controls' way. Hovering the time line shows a frame from there (ffmpeg, cached in
`~/.cache/shade-video`) and the chapter's name.

Keys: Space / K play · ← → 5 s · J L 10 s · Shift+← → 1 min · ↑ ↓ volume · M mute · F full screen ·
I picture in picture (a small pinned window, through hyprctl) · C / V cycle / hide subtitles ·
A audio · [ ] speed · , . frame by frame · PgUp PgDn chapters · N P next / previous · B A–B loop ·
S save the frame (Pictures/Screenshots) · Tab the side panel · Ctrl+O open · Ctrl+U a link.

## shade-photos

`shade-photos [picture or folder]`: the picture large, its folder in the strip. Scroll to zoom
where the pointer is, double click for actual pixels, ← → (or swipe) for the next one, F5 for a
slideshow, Del to the trash. Details shows the camera's data with exiftool: when, camera and lens,
exposure, the place (opens the map).

E (or the edit switch) edits: crop (free, the picture's shape, 1:1, 4:5, 3:2, 16:9; drag the
corners or the middle), turn and flip, exposure / contrast / highlights / shadows / saturation /
warmth / vignette (double click one: back to 0), auto, six looks. Ctrl+Z / Ctrl+Shift+Z undo and
redo. Save writes over the photo after keeping the original in `~/.local/share/shade-photos/originals`
(Details → "bring back the original"); save copy writes `…-edited.jpg` next to it. The camera's
data comes along when exiftool is installed. Share: to a phone over KDE Connect, the clipboard,
the shell's wallpaper, its folder, GIMP / Krita / darktable when installed.

## shade-organizer

Mail, calendar and tasks on one page. Mail uses the accounts Herald knows (`~/.herald/conf.yaml`,
every `kind: mail` / `provider: imap` source; SMTP from its `smtp:` block, else `smtp.` + the IMAP
host on 587), so there is nothing to set up. `organizer-mail.py` (installed in
`share/shade-organizer`) talks IMAP and SMTP for the app; messages read are cached in
`~/.cache/shade-organizer`.

- Folders by role (inbox, starred, drafts, sent, archive, junk, trash) and the rest folded; with
  more than one account, "all inboxes". Chips: unread, starred, has an invitation. Search goes to
  the server (Gmail's own search for Gmail).
- Reading: formatted or plain, pictures from the web held back until allowed per sender, open in
  the browser, attachments open or save to Downloads, unsubscribe. An invitation (.ics) shows as a
  card: "add to calendar" imports it into chroncal. "Make it a task" adds one that remembers the mail.
- Writing: addresses you've written to are suggested; `**bold**`, `_italic_`, `[links](…)`,
  `- lists` and `> quotes` are sent as formatting too; attach; send later (kept in
  `~/.local/share/shade-organizer/outbox.json`, sent while the organizer runs); closed unsent: a draft.
  Reply, reply all, forward (with the attachments), a quick reply under the message.
- Calendar and tasks through chroncal's CLI, so its CalDAV sync takes them to the server (the
  sync button runs `chroncal sync run`). Week view: click an hour for a new event, an event to
  change or delete it (a repeating one: this time or every time). Tasks: "fri", "18 dec",
  "tomorrow", "in 3 days" set the due date, "#thesis" the list.
- `shade-organizer mailto:…` opens a message to write (the .desktop file takes mailto: links).

Keys: Ctrl+N write · R / Shift+R reply / all · F forward · E archive · Del trash · S star ·
U unread · J K next / previous · Ctrl+1 / Ctrl+2 inbox / week · ← → T weeks · Ctrl+T a task ·
Ctrl+Shift+E an event · / search · F5 refresh.

## shade-weather

Places on the left (they slide over from ☰ in a narrow window), the place's weather on the right.
Forecast: now (with the rain in the next hours and how it compares with yesterday), the radar,
an hour-by-hour graph, sixteen days, then cards: wind, humidity, pressure, UV, visibility,
precipitation, clouds, sun (golden and blue hour), moon, five models compared, air quality, pollen.
Map (Ctrl+2): RainViewer radar, Meteosat infrared (EUMETSAT, through the app's own `shade-proxy:`
scheme, which only fetches from view.eumetsat.int: it sends no CORS header) and Open-Meteo's
model fields — temperature, feels like, wind (with moving flow lines), gusts, rain, snow, clouds,
humidity, dew point, pressure with isobars, thunderstorms, visibility — on a timeline.
Data: Open-Meteo (no key), RainViewer, EUMETSAT, OpenFreeMap / OpenStreetMap.
`shade-weather "45.81,15.98"` or a place name opens there.

## shade-maps

MapLibre GL (vendored, BSD: `common/web`) in a WebEngineView over OpenFreeMap's vector tiles; the
shared map is `common/qml/WebMap.qml`, cached on disk in `~/.cache/<app>/web`. Styles: default,
bright, light, satellite (Esri imagery under the roads). Search with suggestions (Photon; Nominatim
on Enter), categories (Overpass), place cards (Wikipedia, opening hours, phone, site, weather
there), directions by car, bike or on foot with stops, alternatives and a climb profile (OSRM),
saved lists, home and work, measuring, a right-click menu, 3D buildings and terrain, and
overlays for transit, hiking, cycling, railways and sea marks. Opens `geo:` links.
