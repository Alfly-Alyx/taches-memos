# Tasks and memos

*[Version française](README.md)*

A task and memo app for **Windows** and **Android**, simple in the spirit of
Microsoft To Do and Vikunja, with **built-in AI** (no data sent to an online
AI service, no external software) and file-based sync to a storage you
control (SFTP first).

The app follows the system language: **French or English**.

> **Pre-release.** There is no 1.0 yet: every published version is a test
> version (`-test` suffix, latest
> [v0.3.10-test](https://github.com/Alfly-Alyx/taches-memos/releases)). The
> app works but is still under development: the sync format may change
> from one version to the next, and the Google Drive and OneDrive
> connectors are in "testing" status. Keep a copy of anything important.

> Status: steps 1 to 6 done (base, encrypted SFTP sync, import, built-in
> AI on PC and Android, FTPS, WebDAV, Nextcloud, Google Drive and OneDrive
> connectors), with energy saving. The built-in AI has been measured on a
> Pixel 8 (quality, speed, battery) and on a PC: see
> [Measurements](#measurements).

| Phone | Detail and AI | Account | PC |
|---|---|---|---|
| ![Phone](docs/captures/mobile.png) | ![Detail](docs/captures/detail.png) | ![Account](docs/captures/compte.png) | ![PC](docs/captures/pc.png) |

## Features

- Tasks and memos in lists, plus an "All" view. Each item is a **card**
  (lightly tinted background, rounded corners).
- **Phone**: two tabs at the top, "Tasks" and "Memos". Switch by tapping a
  tab or swiping.
- **PC**: three areas: navigation pane, list in the middle (tasks or memos,
  never side by side), detail pane on the right (Ctrl+1: tasks, Ctrl+2:
  memos, Esc: close the detail). Inter
  font, warm grays, green accent (or blue, in Settings › Appearance), light
  and dark themes. All settings are in "Settings".
- Task: due date, importance (none, low, normal, high), estimated duration,
  note, checkbox, steps (subtasks, shown and checkable in the list),
  "Completed" section; "High importance" is written in red.
- **"Planned"** view (list menu): tasks with a due date, across all lists,
  grouped into "Overdue", "Today", "Tomorrow", "This week" and "Later",
  with a filter to show a single period.
- Tasks sorted by **priority** (importance, due date, dependencies) or by
  creation order.
- **Multiple selection** like Windows Explorer: Ctrl+click, Shift+click
  (range), Ctrl+A, Esc, Delete; to start without the keyboard, long press
  or, on PC, right-click › "Select", then simple clicks or taps to add.
  The bar is shown on top of the list: due date, importance, steps, linked
  memo, list (applied with "Confirm"), complete (several tasks), delete,
  and the ⋮ menu when a single item is selected.
- **Quick menu**: right click (PC), to change due date, importance,
  duration and list without opening it.
- **Undoable delete**: "Cancel" for 8 seconds.
- **Many-to-many links** between tasks and memos. ⋮ menu: "Turn into a
  task / memo" (the item changes kind) or "Create a linked task / memo"
  (the original stays, linked to the new one); "Link to…" for existing
  items.
- **Dependencies** between tasks ("Waits for another task"): a task waiting for an
  unfinished one comes after the others when sorting by priority. Cycles
  are refused.
- **Filter**: keyword (title and text, accents ignored) and importance
  levels.
- **Encrypted sync** between PC and phone through remote storage: SFTP
  (for example an OVH hosting), Nextcloud, Google Drive or OneDrive.
- **Task services**: CalDAV (Nextcloud), Vikunja, Todoist and Microsoft To
  Do, alone, combined in one list or cloned. See
  [Several services and storages](#several-services-and-storages).
- **Import** (Settings › Import):
  - **"Import from Microsoft To Do"**: in To Do, "Print list" to a PDF
    printer, then open that PDF in the app (several lists at once if you
    like). Signing in directly to the Microsoft account only exists in a
    build made with an app ID (see [Sync](#sync)), which published
    versions do not have;
  - pasted text (notes, email, copy of the To Do window) or files (PDF,
    Word, LibreOffice, text, web page, CSV table, calendar), or the export of
    another app: Todoist, TickTick and Asana (CSV), Google Tasks, Trello and
    Tasks.org (JSON), Vikunja (ZIP). A copy of
    the To Do window is recognized (view names ignored, checkbox copied as
    "K" removed, lists kept). Otherwise the text is analyzed by rules
    (bullets, checkboxes, section titles, French dates, "urgent", "30 min")
    or by the AI.
  - A preview lets you check or uncheck items ("Check all", Shift+click for
    a range), rename them or switch task/memo before adding. Import does
    not guess due dates or importance: only those written in the text are
    kept; the AI suggests the rest afterwards.

## Built-in AI

The AI is part of the app: the [llama.cpp](https://github.com/ggml-org/llama.cpp)
engine is compiled into it (`packages/llama_embarque`, called through FFI).
Nothing to install, no data sent online. Without a model, the app works
with simple rules.

- **Automatic prioritization**: for each open task, the AI fills in the
  empty due date (taken from the text when it gives one, otherwise
  estimated from the kind of task, never in the past, at most 90 days
  ahead), importance and duration; the "Priority" sort follows. What the
  user filled in is never replaced. The AI also sets the dependencies it
  finds.
- **On-demand suggestions** for a task ("Suggest"), with a short reason.
- **⋮ menu**: "Rephrase", "Suggest steps", "Split into several tasks",
  "Merge with…". A window shows the proposal before any change.
- **Import**: "Analyze with AI", reading the text in parts of at most 15
  lines (progress shown, "Stop" button), so that no task is lost in a long
  list.
- Model answers are constrained by a grammar derived from the expected JSON
  schema: they always parse.

**Model**: *Qwen3.5 4B*, GGUF `Q4_K_M` (≈ 2.7 GB, Apache-2.0 license; up to
≈ 4.6 GB of memory on PC, 3.3 GB on Android), the same on every device. It
is not in the installer: **the app downloads it on first launch** from
Hugging Face (no account), resumes after a cut, and checks its SHA-256
before use.

**Reference PC: Dell Latitude E5490, 8 GB of memory** (8th-gen Intel
Core i5/i7 "U", no graphics card). CPU only (AVX2), one thread per
physical core at **low priority** (the computer stays usable during a
computation), one request at a time, 4096-token context. The model is
loaded on demand and unloaded after 2 minutes idle on battery (15 when
plugged in).

**Phone**: 64-bit (arm64), ARMv8.2 processor (dotprod and fp16
instructions); 6 GB of memory minimum, 8 GB recommended. Otherwise the AI
is shown as unavailable with the reason; tasks and memos still work.

### Measurements

Measured with the Qwen3.5 4B model on real devices:

- **Quality** (`test_mesures/banc_qualite.dart`, 54 French tasks:
  suggestions, realistic tasks and control cases added before any tuning):
  99 to 100% of answers judged correct on a Pixel 8 (versions 0.2.10 and
  0.2.11, December 2026).
- **Speed on Pixel 8**: about 25 to 30 seconds per analyzed task, 5 to 6.5
  tokens per second, screen on or off; model loading 6 to 9 seconds.
- **Battery on Pixel 8**: about 0.2% of battery per analyzed task (version
  0.2.12); no drain found outside computations. The app on screen without
  computation draws about 57 mA.
- **PC** (Dell Latitude E5490, CPU only): 4.8 tokens per second, at most
  4.6 GB of memory, a suggestion in about 20 seconds (measured on
  5 December 2026, with an older prompt than the current one). The quality
  benchmark of the time (20 cases) gave 85% there.

## Energy

- Automatic sync runs only in the foreground. When the app goes to the
  background, it sends its last changes, then stops.
- Sync also runs at startup and about 10 seconds after a change.
- The interval adapts: 5 minutes after a change, then 10, 20 and 30 minutes
  while nothing changes (10 to 60 minutes on low battery).
- Background AI work (automatic prioritization) runs while charging, or
  on battery from 20%, even with the screen locked. On-demand AI is always
  available.

## Sync

**Account and sync** menu:

1. Enter your **nickname**. Several people (a family) can share the same
   server: each has their tasks and memos in `personnes/<nickname>/`. Use
   the same nickname on all your devices; capitals and accents don't matter
   ("Alyx" = "alyx").
2. Choose **SFTP** and enter the server, port (22), user and password (or a
   private key). At OVH, the server is `ftp.clusterXXX.hosting.ovh.net`
   (no `https://`, and not the net2ftp address). An address pasted with
   `https://`, a port or a `/` is cleaned automatically.
3. The **folder on the server** cannot be changed: it is always
   `taches-memos`, at the root of the space, outside the public `www`
   folder. It is created if it doesn't exist.
4. **Connect**. The first device creates the space; the next ones, with the
   same nickname and settings, join it and merge their data.

Encryption is automatic. The space key is random, stored in `espace.json`,
locked with a key derived from the SFTP password (or private key). It
protects the data from someone who sees the files without SFTP access, not
from someone who has that access.

| Storage | Settings | Status |
|---|---|---|
| SFTP | server, user, password or key, folder | main |
| FTPS | server, port (21 explicit, 990 implicit), user, password, folder | available |
| Nextcloud | address, user, **app password**, folder | available |
| WebDAV | full WebDAV address, user, password, folder | available |
| Google Drive | "Sign in to Google" button, folder | testing |
| OneDrive | "Sign in to Microsoft" button, folder | testing |

Data is always encrypted on the device before sending.

FTPS encrypts commands and data (passive mode). The app cannot resume the TLS
session on transfers: servers that require it (vsftpd `require_ssl_reuse=YES`,
ProFTPD, FileZilla Server by default) are refused with a message explaining
what to change. Tested with vsftpd and pyftpdlib. WebDAV works with any
server (NAS, host, Apache, nginx…) using its full WebDAV address; prefer
`https`. For a self-signed certificate (FTPS, WebDAV, Nextcloud), the app
shows its SHA-256 fingerprint and asks whether to trust it; a different
certificate is refused afterwards.

Google Drive, OneDrive and the Microsoft To Do import need an **app ID**
(step by step:
[docs/IDENTIFIANTS-APPLICATION.md](docs/IDENTIFIANTS-APPLICATION.md)),
entered in the app or passed at build time (`--dart-define=ONEDRIVE_CLIENT_ID=…`,
`GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`). Published versions do
not include one for now: the app asks for it.

### Several services and storages

"Add a service or storage" (Account and sync) connects a **task service** or
a second storage, in addition to the main storage or instead of it:

| Service | Settings | Tested with |
|---|---|---|
| CalDAV (Nextcloud Tasks, Thunderbird calendar on a server) | address, user, password | real Radicale 3.9 server; Nextcloud not tried yet |
| Vikunja | address, API token | real Vikunja 1.1 server |
| Todoist | API token | simulator only ("test") |
| Microsoft To Do | Microsoft account and application ID | simulator only ("test") |

- **Combined** (default): tasks from everywhere are in a single list. Choose
  where a new task goes at the end of the "New task" field, and move an
  existing task with its pill.
- **Cloned**: every task is everywhere. Anything created, changed or deleted
  is created, changed or deleted everywhere.

A task service **can read** the tasks it receives: they are not encrypted
there. Memos are never sent to it. The main storage, if any, keeps an
encrypted copy of all tasks. Title, note, due day, importance, status, list
and steps are exchanged; duration, links and dependencies stay in the app.
Tasks already completed are not copied when connecting. If more than 10
tasks, and more than half, disappear from a service at once, they are kept
until you confirm.

## Usage log

The app keeps a local log of how it runs, to measure battery use and AI
speed over time (Android's statistics reset after a full charge or a
restart). It holds: start and end of each AI analysis (duration, CPU time,
tokens, battery, temperature, current, thermal status, charging or not, app
on screen or not), what the AI suggested for each task (title, due date,
importance, duration, explanation) and the corrections made afterwards,
actions (create, edit, complete, delete, import, search, filter), screens
opened, errors, startup time, display smoothness, syncs, model download and
update checks. Task titles are included (test versions); the file stays on
the device, nothing is sent.

- Android: `/sdcard/Android/data/fr.alyx.taches_memos/files/journal/utilisation.jsonl`
  (`adb pull`, then `adb shell rm` to start over).
- Windows: `journal\utilisation.jsonl` in the app data folder.

It starts over with each new version; past 50 MB, the oldest half is removed.

## Install and updates

Test versions are in the repository
[Releases](https://github.com/Alfly-Alyx/taches-memos/releases). They are
built by the maintainer. The repository contains a GitHub Actions workflow
(`.github/workflows/build.yml`), not enabled on this repository for now.
With it, a `vX.Y.Z` (or `vX.Y.Z-test`) tag creates a GitHub *Release* with the Windows installer,
the zip, the Android APK and `SHA256SUMS.txt`.

- **Windows**: the installer installs the app **for all users in Program
  Files** (administrator rights requested). An older install in
  `%LOCALAPPDATA%\Programs\TachesMemos` is removed automatically; data
  stays in `%APPDATA%\fr.alyx\taches_memos`. Updates download in the
  background; "Restart and install" closes the app, Windows asks for
  permission, and the app restarts.
- **Android**: "Update" downloads the APK, then Android asks for
  confirmation.

The app checks the repository *Releases*: on Windows at launch, then every
12 hours; on Android while it is on screen, at most once an hour.

## Develop

Requires [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or
newer. On Windows: Visual Studio 2022 (or Build Tools) with "Desktop
development with C++" and the "C++ ATL" component, and Windows Developer
Mode.

```sh
flutter pub get
flutter test
flutter run -d windows
```

macOS and iOS: a Mac with an Apple chip, Xcode and CMake, after
`flutter config --enable-macos-arm64-only`. On iPhone, the AI needs 8 GB
of memory (iPhone 15 Pro, 16 and later) and only works while the app is
open. No reminders or built-in updates on these two systems yet.

Interface texts are written in French in the code as `tr('…')`; the English
translation is in `lib/l10n/en.dart`, and `test/l10n_test.dart` checks that
every text has one. Screenshots: `flutter test test_shots --update-goldens`
(files ending in `-en` are in English).

## License

GNU General Public License v3.0 (GPL-3.0), see [LICENSE](LICENSE).
llama.cpp is under the MIT license. The AI model is not included
(downloaded on first launch) and has its own license.
