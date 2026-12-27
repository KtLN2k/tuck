# Tuck
### https://ktln2k.github.io/tuck

Sticky notes, to-do lists and tasks that tuck into the edge of your Mac screen.

[עברית](README.he.md)

<p>
  <img src="previews/tuck-note.jpg" width="720" alt="Tuck on a Mac: a black handle on the right edge and the dark panel open on the Today note">
</p>
<p>
  <img src="previews/tuck-opening.gif" width="300" alt="The handle grows into the panel and tucks back in">
  <img src="previews/tuck-handle.jpg" width="240" alt="The handle: a small black capsule with a colored dot for each note">
  <img src="previews/tuck-tasks.jpg" width="472" alt="All tasks, the ones with a time first">
</p>

A small black handle peeks out of the edge of the screen, with a colored dot for each note. Rest the pointer on it and it grows into a dark panel over whatever you're doing; move away and it tucks back in.

## What it does

- **One handle on the edge:** right, left, top or bottom, beside the Dock and under the menu bar. Each note has its own color, and its own dot on the handle.
- **Notes in one panel:** switch between them from the row at the top of the panel.
- **To-do lists:** type `[]` and a space to start a task, or make a note a to-do list so every line is a task. Click a box to tick it.
- **Tasks with a time:** end a task with `@15:00`, `@31/12 9:30` or `@2027-01-04 8:15`. When the time comes, its dot on the handle pulses red until you tick it. No pop-ups.
- **All tasks:** the first chip lists the open tasks from every note, the ones with a time first. Tick them there too.
- **Saves as you type:** one file, `~/Library/Application Support/Tuck/notes.json`, readable only by you. No account, no servers, no internet.
- **Hidden from screen sharing** (on by default), and one shortcut hides the handle.
- **Keep open:** pin a note so it stays out while you work.
- **Archive:** notes you move to the archive can come back from the menu bar.
- Hebrew and other right-to-left text works in titles and notes.

### Shortcuts

| Keys | What they do |
| --- | --- |
| Control-Option-N | New note |
| Control-Option-T | Open the last note, or tuck it away |
| Control-Option-L | All tasks |
| Control-Option-H | Hide or show the handle |
| Esc | Tuck the open note away |

## Install

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/KtLN2k/tuck/main/get.sh | bash
```

It puts Tuck in `~/Applications`, opens it, and opens it at every login (turn that off from the menu bar icon, or install with `bash -s -- --no-login`). Tuck needs macOS 13 or later, on Apple silicon or Intel.

## Uninstall

```bash
bash ~/Library/Application\ Support/Tuck/uninstall.sh
```

Your notes stay in `~/Library/Application Support/Tuck`. Add `--delete-notes` to remove them too.

## Build from source

Building needs the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh                                   # builds bin/Tuck.app (Apple silicon + Intel)
bin/Tuck.app/Contents/MacOS/tuck selftest    # checks tasks, times, saving and layout
bin/Tuck.app/Contents/MacOS/tuck uitest      # runs the app and types into a note
bin/Tuck.app/Contents/MacOS/tuck render --out shots   # draws the screenshots
bash install.sh                              # installs the app you just built
```

| File | What it does |
| --- | --- |
| `Sources/Model.swift` | Notes, settings, saving |
| `Sources/Text.swift` | Tasks and times inside a note's text |
| `Sources/Layout.swift` | Where the handle and the panel go on each edge |
| `Sources/Views.swift` | The handle, the panel, notes and the task list |
| `Sources/Controller.swift` | Hover, grow out of the handle, tuck away |
| `Sources/App.swift` | Menu bar item, shortcuts, open at login |
| `Sources/Render.swift` | Screenshots, app icon, self-test |
| `Sources/UITest.swift` | Runs the app and types into a note, the way a person would |
| `build.sh`, `install.sh`, `uninstall.sh`, `get.sh` | Build, install, remove, one-line install |
| `.github/workflows/build.yml` | Builds on a Mac on every push, runs the self-test, draws screenshots |
| `.github/workflows/release.yml` | A tag like `v0.1.0` (or a run from the Actions tab) attaches `Tuck.zip` to a release, then checks the one-line install on a Mac |
| `.github/workflows/pages.yml`, `site-index.html` | The website at ktln2k.github.io/tuck, with screenshots drawn by the app |

Tuck is plain Swift with AppKit and no dependencies. It runs as a menu bar app with no Dock icon.

## License

[MIT](LICENSE)
