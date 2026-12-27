# shade apps

Desktop apps in the shade design language: glass windows that the compositor blurs, colours
that follow the wallpaper (the same `wallcolors.py` the bar runs), Maple Mono (SemiBold at its lightest) and Phosphor icons.

| app | what it is |
|---|---|
| `shade-pdf` | PDF / EPUB / XPS / CBZ viewer and PDF editor on MuPDF: tabs, search, annotations, forms, signature, page organizing, text recognition |
| `shade-edit` | the plain text editor: one window per file, saved exactly as it was read; markdown has a preview |
| `shade-files` | file manager: list or thumbnail grid, big previews, git status, tags, tabs and split view, undo, batch rename, drives, servers, phones, search with filters |
| `shade-settings` | settings for the whole desktop: Hyprland, the shell, network, sound, phone, power, apps, storage, updates |
| `shade-video` | video player on libmpv: subtitles (tracks, files, size, box, timing), chapters on the time line, a queue, A–B loop, picture in picture |
| `shade-photos` | a folder of pictures with a strip, a slideshow, the camera's details; edit opens the picture in `shade-develop` |
| `shade-organizer` | mail (Herald's IMAP accounts), the calendar and tasks (chroncal) on one page |
| `shade-weather` | the forecast in detail (now, the next hours, 16 days, sun, moon, air, pollen, five models side by side) and a weather map: radar, satellite and twelve model layers over time |
| `shade-print` | printers: adding them, what they do, how each prints; and the print dialog of every app |
| `shade-write`, `shade-sheets`, `shade-slides` | documents, spreadsheets, presentations (.docx, .xlsx, .pptx and more) in one window layout; built apart: `office/install.sh` |
| `shade-studio` | photos and drawings on the same layers: painting, retouching, adjustments, pen, shapes and text (.pcraft, .psd, .svg and more); built apart: `studio/install.sh` |
| `shade-film` | films: cutting, titles, captions, color, sound, mixing and export (.fcproj, and timelines of other editors); built apart: `film/install.sh` |
| `shade-audio` | sound: recording, waveform and spectral editing, restoration, effects, multitrack mixing, loudness and export (.scraft and audio files); built apart: `audio/install.sh` |
| `shade-encode` | converting videos: a queue with presets, over HandBrake and ffmpeg (`handbrake-cli`); built apart: `encode/install.sh` |

All are C++ with Qt Quick: no interpreter, pages render on worker threads.

The design brief is `~/.config/quickshell/shade/DESIGN.md`. All text in the apps follows its "Names and wording": the standard
professional term ("Default settings"), never a description ("How it prints").

## Build and install

```sh
sudo pacman -S --needed cmake qt6-base qt6-declarative libmupdf
sudo pacman -S --needed ripgrep libarchive git ffmpeg    # shade-files: content search, zip / extract, git, video frames
sudo pacman -S --needed 7zip udisks2 gvfs           # shade-files: encrypted archives, mounting drives, servers (SMB: gvfs-smb)
sudo pacman -S --needed tesseract tesseract-data-eng   # shade-pdf: text recognition (other languages: tesseract-data-…)
sudo pacman -S --needed pacman-contrib brightnessctl power-profiles-daemon bluez-utils   # shade-settings (optional: hyprsunset kdeconnect fprintd wluma)
sudo pacman -S --needed mpv ffmpeg                       # shade-video: libmpv; ffmpeg for the frames on the time line
sudo pacman -S --needed perl-image-exiftool              # shade-photos: the camera's details (optional)
sudo pacman -S --needed python-yaml                      # shade-organizer: reads Herald's accounts (the calendar uses chroncal, as the shell does)
sudo pacman -S --needed qt6-webengine qt6-positioning    # shade-weather: the map (MapLibre GL in Chromium), locating
sudo pacman -S --needed libcups                          # shade-print (the app installs CUPS itself: Set up printing)
./install.sh                    # → ~/.local/bin/shade-* + .desktop files
./install.sh --all              # and Writer, Sheets, Slides, Studio, Video Editor, Audio, Encoder, Develop (Rust; the first build takes long)
./install.sh --prebuilt         # all of them without compiling: the latest release (x86_64, an up-to-date Arch)
```

The release holds what `./install.sh --all` built: `tools/release.sh` packs and publishes it. When a library it was
linked with moves on (MuPDF, mostly), `--prebuilt` names the apps that no longer start; build those, or publish anew.

or by hand: `cmake -S . -B build && cmake --build build -j` and run `build/pdf/shade-pdf file.pdf`,
`build/editor/shade-edit note.md`, `build/files/shade-files-window ~/folder`.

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
pdf/           PdfDocument (MuPDF; pdfpages.cpp whole pages, pdfforms.cpp fields), PageProvider (threaded page images), Main / PageView / Sidebar
editor/        TextFile (reading, saving exactly, drafts, the file on disk, find), Live (markdown drawn as it
               is written, and the format commands), Preview (markdown → QTextDocument,
               read-only), Main / Panel / Notice / Assist
files/         FolderModel (listing, sorting, selection, git status, search), FileOps (copy / move
               queue, trash, archives, places, drives, KDE Connect, tags), ThumbProvider (MuPDF
               first pages, pictures), Main / Places / FileView / Preview / Crumbs / Menu
video/         MpvItem (libmpv drawn into the scene with OpenGL), Frames (ffmpeg stills, ffprobe facts),
               Main / Controls / Seek / SubMenu / AudioMenu / SpeedMenu / Side
print/         Cups (printers, jobs, adding), Pages (MuPDF: preview, writing the sheets), layout (what goes where), service (the print portal, the queue),
               Main / Dialog / Sheets / Choices / PrinterPage / AddPage / AppsPage, setup.py, queue/ (a CUPS backend)
photos/        Pictures (copy, size), Main / Viewer / Details / Tags / Strip / ShareMenu
organizer/     organizer-mail.py (IMAP / SMTP, JSON lines over stdin / stdout), Mail (that helper as a
               QML singleton), Calendar (chroncal's CLI), Main / Sidebar / MailList / Reader / Week /
               Agenda / Composer / EventEdit
settings/      Sys (commands, files, D-Bus, drives, .desktop files), Hypr (hyprctl + its own config
               file), Cfg (the shared settings.json), Updates; one P<Page>.qml per page, built from
               SRow / Toggle / Slide / Drop / Group / Well / Kv / Keys / Chip / Meter / Note
```

Keys: the same action has the same keys in every app. They are all in `common/qml/Keymap.qml`, and an
app binds them by name (`Shortcut { sequences: Keymap.find; … }`), never by writing the keys out.
`tools/check-keys.py` holds the apps to it: both `install.sh` run it first and stop when an app strays.
The rules for a new app or a new key are in the shell's `DESIGN.md`, Shortcuts.

| key | in every app that has it |
|---|---|
| Ctrl+Q · Ctrl+Alt+= / - / 0 | quit · interface larger / smaller / 100 % (all apps) |
| Ctrl+O · Ctrl+S · Ctrl+Shift+S · Ctrl+N · Ctrl+E · Ctrl+P | open · save · save a copy / as · new · export · print |
| Ctrl+Z · Ctrl+Shift+Z / Ctrl+Y | undo · redo |
| Ctrl+X · Ctrl+C · Ctrl+V · Ctrl+A | cut · copy · paste · select all |
| Delete · Shift+Delete · F2 | to the trash, or take out what is chosen · delete for good · rename |
| Ctrl+F · F3 / Shift+F3 | find / search · the next / previous match |
| Ctrl+L | type where to: a path, a place, a link |
| F5 / Ctrl+R | reload |
| Ctrl+I · Ctrl+B | the panel on the right (details, tools) · on the left |
| Ctrl+D | pin a folder / save a place |
| Ctrl+1 … · Ctrl+Tab / Ctrl+PgDn · Ctrl+Shift+Tab / Ctrl+PgUp | a view or page · the next · the previous |
| Ctrl+= / - / 0 · Ctrl+9 | zoom the content in / out / fit · fit the page |
| F / F11 · Esc | full screen · back out (search, panel, full screen, selection) |
| → / PgDn / Space · ← / PgUp / Shift+Space · Home / End | pictures: next · previous · first / last |
| Z · E · Ctrl+[ / Ctrl+] | pictures: actual pixels · edit · turn left / right |
| Space / K · M | sound and video: play or pause · mute |
| Ctrl+B / I / U, Ctrl+Shift+X, Ctrl+E, Ctrl+K, Ctrl+0 … 3 | only where text is written: formatting, before the panels and the zoom |

Colours: `Palette` reads `~/.config/quickshell/wall/config.json`, runs
`~/.config/quickshell/shade/scripts/wallcolors.py` (or `$SHADE_DIR/scripts/…`) and caches the
result in `~/.cache/shade-apps/palette.json`, so a window opens in the right colours at once and
follows every wallpaper change.

## shade-pdf

| key | |
|---|---|
| Ctrl+O · drop files | open, each in a tab |
| Ctrl+T · Ctrl+W · Ctrl+Tab | new tab · close · next |
| Ctrl+F, Enter / F3, Shift+F3 | find (match case, whole words, list of results), next, previous |
| Ctrl+L · Alt+← / Alt+→ | go to a page (its label or number) · back / forward after a link or jump |
| V · G · M | select · hand · copy an area as an image |
| H U S · N T | highlight, underline, strikethrough · note, text box |
| P R O L A · E · I | pen, rectangle, ellipse, line, arrow (Shift: square, 45°) · eraser · signature |
| 1 – 5 | annotation color |
| drag · double / triple click · Shift+click | select over any number of pages · word / paragraph · extend |
| Ctrl+S · Ctrl+Shift+S · Ctrl+E | save (incrementally when the PDF allows it) · save as · export annotations as text |
| Ctrl+Z · Ctrl+Shift+Z / Ctrl+Y | undo · redo any change: annotations, fields, pages, properties |
| Ctrl+Shift+O | organize pages: move, rotate, delete, extract, insert |
| Ctrl+D | bookmark this page (kept by the app, not in the file) |
| Ctrl+wheel, Ctrl± · Ctrl+0 · Ctrl+9 | zoom · fit width · fit page |
| Ctrl+[ / Ctrl+] · F5 · F / F11 | rotate the view · presentation · full screen |
| J / K, Space, PgUp/PgDn, Home/End, middle-button drag | scroll |
| Ctrl+B · Ctrl+I | thumbnails · outline, annotations, bookmarks, results, document |
| Ctrl+Shift+D | dark pages (inverted grey) |
| click an annotation · drag it | read, edit, recolor or delete it (Ctrl+Enter saves) · move a drawing, note or text box |

Form fields are filled in on the page (Tab: the next one). The signature is a drawing or an image, kept in the app's
settings; it is not a certified digital signature. Text recognition (Document panel, Tesseract) adds invisible text to
pages that have none. After pages were moved, deleted or inserted, saving writes the whole file again, without
what was deleted; the file on disk changes only on save. A protected document keeps its password.
The engine's test: `pdf/tests/document_test.cpp`.

Each file reopens at the page and zoom it was left at. Links inside the document jump; web links
open in the browser. Closing with unsaved changes asks first. When another program rewrites
the file (a LaTeX run), the viewer reloads it in place, keeping the zoom and the spot on the page;
with unsaved changes it asks first.

## shade-edit

Text Editor: a notepad. A file holds the characters you typed and nothing else; formatted documents belong
in shade-write. One window is one file: the text, and one panel at the left with everything about it (save
and open, format, find and replace, the line to go to, words and characters, text size, word wrap, line endings,
encoding, rewriting with local AI, unsaved and recent files). Folded, the panel is a rail of icons; in a
narrow window it opens over the text.

Markdown (`.md`, a new text, or any file with Markdown switched on in the panel) is drawn as it is written:
headings large, **bold** bold, and the marks hidden except on the line the cursor is on. The panel's Format
puts marks in and takes them out: body and headings, bold, italic, strikethrough, code, link, lists, checklist,
quote, code block. Enter goes on with a list, Tab moves an item in, a click ticks a box, Ctrl+click follows
a link. Files over 10,000 lines are shown plain; switching Markdown on in a file of thousands of lines takes seconds.

| key | |
|---|---|
| Ctrl+N / O / S / Shift+S | new window, open, save, save as |
| Ctrl+F · Ctrl+H · F3 / Shift+F3 | find · replace · next / previous |
| Ctrl+L | go to line |
| Alt+Z | word wrap |
| Ctrl+= / - / 0, Ctrl+wheel | text size |
| Ctrl+Shift+M | a `.md` file as it reads (headings, tables, pictures, `$math$`), read-only |
| F5 | reload from disk |
| F9 | the panel, or its rail |
| Ctrl+B · Ctrl+I · Ctrl+Shift+X · Ctrl+E · Ctrl+K | bold · italic · strikethrough · code · link (Markdown) |
| Ctrl+1 / 2 / 3 | heading; again: body (Markdown) |

Files keep their encoding (UTF-8 with or without a byte order mark, UTF-16, Latin-1), line endings, last
line, permissions and links. Saving is by hand and goes through a temporary file. A file that mixes line
endings says so before it is saved. Written by another program, an unchanged file follows; with changes
here it asks which to keep. Files with NUL bytes and files over 32 MB aren't opened; several megabytes open slowly.

Unsaved text is kept as you type in `~/.local/state/shade/shade-edit/drafts`: an untitled window comes back the next
time the editor starts (others wait in the panel under Unsaved), a file's unsaved changes when it is opened after a crash.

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
| Ctrl+D | pin the selected folder (else this one) to places; again: unpin |
| Delete · Shift+Delete | to the trash · delete for good (asks) |
| Ctrl+Z · Ctrl+Shift+Z | undo · redo copy, move, rename, trash, permissions … |
| Ctrl+T · Ctrl+W · Ctrl+Tab · middle click | new tab · close · next · a folder in a new tab |
| Ctrl+\\ · F6 | split view · the other side |
| Space · Ctrl+Space | Quick Look · select or unselect the current item |
| Ctrl+Shift+I · Ctrl+Shift+P · drag over empty space | invert the selection · select by pattern · select by rectangle |
| Ctrl+Shift+D · Alt+Enter | duplicate · properties (permissions, checksum, default application) |
| Ctrl+= / − / 0 | thumbnail size |
| Ctrl+1 · Ctrl+2 · Ctrl+H · Ctrl+I | list · grid · dotfiles · details panel |
| Ctrl+Alt+T | a terminal here (`$TERMINAL`, else kitty) |
| F5 / Ctrl+R | reread the folder, drives and phones |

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
button in the corner. A name that is taken asks: replace (the old one goes to the trash), keep both, skip, merge for
folders. A move to another drive deletes the original only after everything was copied (`files/tests/transfer_test.cpp`),
and nothing starts without enough free space. Several items are renamed in one step (F2). Servers (SFTP, SMB, FTP,
WebDAV) are connected from Devices. Tags (the tag button) live in
`~/.config/shade/shade-files.conf`, follow files you rename or move here, and a tag with no files
left goes away. Git status shows for each file and folder inside a repository, with the branch in
the path bar. The folder, view and window size are kept.

**Order.** The sort button beside list / grid (or a click on a column's head): by name, modified,
created, size, kind or git status, either way round, folders first or among the files. It is just for this folder,
which keeps it (also when renamed here); untick "just for this folder" and it is the order of every
folder that has none of its own. Search results and tags can be sorted too, but don't keep it.

**From a terminal.** `shade-files` opens the folder the terminal is in, `shade-files ..` or
`shade-files some/folder` that one, and `shade-files notes.txt` its folder with the file selected.

Files dragged in from other apps land in the folder under the pointer (or the open folder,
outlined while you hover, with "move into" / "copy into" its name).

**As the system's file manager.** `install.sh` also installs `shade-files --service`, started by
D-Bus when an app asks for it, and then there for the session:

- `shade-files [folder]` itself: a small launcher that asks the service for a window. The service
  keeps the next one built but not shown (`shade-files-window --spare`, about 180 MB), so it opens
  at once; each window is still its own process. Without the service the window starts by itself.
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
mouse, network, sound, phone, power, apps, storage, updates, about). Ctrl+1 … 8 opens a page,
Ctrl+Tab / Ctrl+PgDn and Ctrl+Shift+Tab / Ctrl+PgUp walk them, Ctrl+Z undoes.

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
S save the frame (Pictures/Screenshots) · Ctrl+I the side panel · Ctrl+O open · Ctrl+L a link.

## shade-photos

`shade-photos [picture or folder]`: the picture large, its folder in the strip. Scroll to zoom
where the pointer is, double click for actual pixels, ← → (or swipe) for the next one, S for a
slideshow, Del to the trash, Ctrl+I the details panel, + - / Ctrl+= - 0 zoom, Z actual pixels,
F5 rereads the folder. Details shows the camera's data with exiftool: when, camera and lens,
exposure, the place (opens the map).

E (or the edit button) opens the picture in [shade-develop](develop/README.md) (`develop/install.sh`), where
cropping, turning and adjusting happen. Its edits stay there and the file is never changed; "save copy" there puts
`…-developed` next to the photo, and it shows here when you come back. GIF, BMP and SVG can't be edited.

Share: to a phone over KDE Connect, the clipboard,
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
- Conversations, as Gmail groups them (its thread id; elsewhere the subject without Re:/Fwd:): one
  row each, with who's in it and how many messages; open, the newest and unread messages show in
  full, the others a line each, a long middle folded into "n earlier messages". Archive, trash,
  junk and unread act on the whole conversation.
- Reading: formatted or plain (HTML that's only text takes the theme; a laid-out page keeps its
  white page), pictures from the web held back until allowed per sender, open in
  the browser, attachments open or save to Downloads, unsubscribe. An invitation (.ics) shows as a
  card: "add to calendar" imports it into chroncal. "Make it a task" adds one that remembers the mail.
- Writing happens in the reading pane, never a window over it: a new message takes the pane (to,
  cc, bcc, subject); a reply is the field under the conversation (reply · all · forward, the quoted
  text added unseen, ••• to edit it). Addresses you've written to are suggested; `**bold**`, `_italic_`, `[links](…)`,
  `- lists` and `> quotes` are sent as formatting too; attach; send later (kept in
  `~/.local/share/shade-organizer/outbox.json`, sent while the organizer runs); closed unsent: a draft.
  Forwarding brings the attachments.
- Calendar and tasks through chroncal's CLI, so its CalDAV sync takes them to the server (the
  sync button runs `chroncal sync run`). Week view: click an hour for a new event, an event to
  change or delete it (a repeating one: this time or every time). Tasks: "fri", "18 dec",
  "tomorrow", "in 3 days" set the due date, "#thesis" the list.
- `shade-organizer mailto:…` opens a message to write (the .desktop file takes mailto: links).

Keys: Ctrl+N write · R / Shift+R reply / all · F forward · E archive · Del trash · S star ·
U unread · J K next / previous · Ctrl+1 / Ctrl+2 (Ctrl+Tab) inbox / week · ← → T weeks · Ctrl+T a task ·
Ctrl+Shift+E an event · Ctrl+F search · F5 / Ctrl+R refresh.

## shade-weather

Places on the left (they slide over from ☰ in a narrow window), the place's weather on the right.
Forecast: now (with the rain in the next hours and how it compares with yesterday), the radar,
an hour-by-hour graph, sixteen days, then cards: wind, humidity, pressure, UV, visibility,
precipitation, clouds, sun (golden and blue hour), moon, five models compared, air quality, pollen.
Map (Ctrl+2, Ctrl+Tab): RainViewer radar, Meteosat infrared (EUMETSAT, through the app's own `shade-proxy:`
scheme, which only fetches from view.eumetsat.int: it sends no CORS header) and Open-Meteo's
model fields — temperature, feels like, wind (with moving flow lines), gusts, rain, snow, clouds,
humidity, dew point, pressure with isobars, thunderstorms, visibility — on a timeline.
Data: Open-Meteo (no key), RainViewer, EUMETSAT, OpenFreeMap / OpenStreetMap.
`shade-weather "45.81,15.98"` or a place name opens there.

Keys: Ctrl+F / Ctrl+L find a place · Ctrl+D save / forget it · F5 / Ctrl+R reload ·
Ctrl+1 / Ctrl+2 (Ctrl+Tab) forecast / map.

## shade-print

`shade-print` lists the printers: what each is doing and lacks, its ink, what waits, and how it prints
unless told otherwise. `shade-print FILE` is the print dialog for a document (`--title`; `--temporary`
removes the file afterwards); in a shade app that is `Os.print(path, title, temporary)`.

*Set up printing* in the app runs `setup.py`: `system` as root (installs cups, cups-filters, ipp-usb, nss-mdns;
.local names in nsswitch.conf; the "Shade" queue), then `apps` as you. *Apps* turns the second part on and off
(`setup.py undo`); files it changes are kept once as `*.before-shade-print`.

How an app ends up in this dialog:

- **the print portal** (`shade-print.portal`): Chromium and Electron, GTK 4, GTK 3 with `GTK_USE_PORTAL=1`
  (set for the session, so their file dialogs go through the portal too), Flatpaks. The app is told paper,
  orientation and pages; copies, both sides and pages per side are done here, so they aren't done twice.
- **the "Shade" queue**, the default printer: whatever is printed to it opens the dialog in the desktop of
  whoever printed it (`queue/shade`, a CUPS backend). Firefox, Zen and Zotero know no print portal, so their own
  dialog is skipped by a preference in `user.js`. Qt apps show their own dialog first.
  `lp file` opens this one too; `lp -d NAME` goes straight to a printer.

Paper (any size a printer has, any at all for a PDF, or a custom one), orientation, pages per side, booklet, poster, margins,
size in percent and order are laid out by `layout.cpp`: the preview draws its plan and `Pages::arrange` writes it, so both agree.
CUPS gets finished sheets; only a plain PDF goes to it as it is. The preview shows one sheet or all: ← → turn, Ctrl+= / - / 0
or Ctrl+wheel zoom, a click on a sheet opens it, × on a page excludes it.

Keys: Enter print · Esc cancel · Ctrl+N add a printer · F5 look again · Ctrl+Tab the next printer.

## Local AI

Models run on this machine through Ollama (`systemctl --user start ollama`; its models can live on
another drive with `OLLAMA_MODELS` in a drop-in). Settings → Local AI switches the whole thing and
each feature, picks a model per job (text, search by meaning, pictures, speech), and downloads one
when it isn't there yet. Everything a model made is orchid with the sparkle; it suggests, never acts.

- **Everywhere** — Super+Space, then a question: `shade-ai ask` answers from mail, calendar, files and
  notes, with numbered sources that open. The bar's `ai` module shows the model and what it does.
- **Organizer** — summary on top of a long thread, events and tasks found in mail (add in one
  click), reply drafts as chips (the ghost text, Tab takes it), "since this morning" above the inbox.
- **Files** — Ctrl+F, then *meaning*: files by what is in them, closest first (pictures by their tags).
- **PDF** — Ctrl+J asks the open document; [n] in the answer is a page, a click goes there.
- **Photos** — suggested tags; taken ones go into an XMP sidecar (`photo.jpg.xmp`, dc:subject).
- **Player** — subtitles from the audio (whisper), translated into another track, find a moment by what is said.
- **Editor** — the panel's Rewrite: shorter, clearer, explain, on a selection; ghost text (off by default: it asks at every pause).

`shade-ai` keeps the index (`~/.local/share/shade/ai/index.db`): `shade-ai index | search QUERY
[--under DIR] | ask QUESTION | stats | clear`; `shade-ai-index.timer` updates it hourly when switched
on in Settings. Speech is `shade-transcribe` (faster-whisper in its own venv under
`~/.local/share/shade/ai/whisper`, set up from Settings on first use; ffmpeg decodes the sound).
