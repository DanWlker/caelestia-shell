# Fork notes

Trimmed fork of [caelestia-dots/shell](https://github.com/caelestia-dots/shell) for Fedora Asahi (Apple Silicon)
on Hyprland, themed Catppuccin Mocha. Runs without the `caelestia` CLI. Remote `upstream` points at the
original repo; merge from it to update.

## Changes from upstream

- **Removed** (code and build deps): audio visualiser bars and the
  media tab's visualiser ring (`libcava`), beat tracking for the bongo cat GIF (`aubio`), and the PipeWire
  audio capture they shared (`libpipewire`). Config: `background.visualiser`, `services.visualiserBars`,
  `general.mediaGifSpeedAdjustment`.
- **Launcher calculator** (upstream's, `libqalculate`): `=` is a shortcut for `>calc ` (`AppList.stateForText`,
  `CalcItem.math`), checked after the action prefix so a prefix of `=` still reaches the actions. Enter acts only on a
  calculator row (rows swap after a fade), copies once the answer to what's typed has arrived, forgets a pending copy if
  the expression is edited, and does nothing with only `=` typed (the row is disabled); upstream copied the last result,
  possibly stale. Copying passes `--` so a negative answer isn't read as an option. A warning or note (e.g. `log(-1)`, or
  currency on old rates) shows beside the answer instead of replacing it, and the answer is what's copied. The "Open in
  calculator" button is removed (it ran `qalc` through fish). Opening the calculator row calls
  `Qalculator.refreshExchangeRates()`: rates older than a day are downloaded with Qt (one download at a time), saved
  where libqalculate keeps them, then loaded; a failure is retried the next time the row opens. Upstream only loaded the
  saved rates; libqalculate's own `fetchExchangeRates` would hold the calculator lock, so calculations waited up to 15 s
  on a network that hangs.
- **Window switcher and workspace overview** (`modules/overview/`): Alt+Tab shows live previews of every window
  (special workspaces left out), most recently focused first, in an order the switcher tracks itself because
  Hyprland's `focusHistoryID` lags a focus change. Hyprland binds drive it: global shortcuts `switcherNext`/`switcherPrev`
  step (opening it first; the first step from an empty or special workspace lands on the window used last) and
  `switcherCommit` (bound to the Alt keys, acting when the key is let go) focuses the pick. The overlay appears only
  after Alt is held 150 ms, so a quick tap switches without showing it. The selection is the window itself, so others
  closing don't move it. IPC `switcher commit` does what letting go of Alt does. Super+Tab (`overview`) shows the
  workspaces the bar shows on that screen as cards with live window previews (all windows in one layer over the cards,
  so a dragged window keeps its preview): click a window to focus it, an empty spot to switch workspace, or drag a
  window onto another card to move it. Previews (`WindowPreview`) fill their frame, cropping edges, restart a capture
  that stops when its window is resized, and keep showing a snapshot taken every 250 ms meanwhile. The bar's
  occupied-workspace selection moved to `Hypr.occupiedWorkspaces` so both use one rule; on a named (not numbered)
  workspace it now gives the first occupied workspaces instead of none, and the overview's show-empty mode shows the
  first page. Binds live in the Hyprland config (`caelestia:overview`, `caelestia:switcherNext`, …).
- **Status icons for privacy and failed services** (`bar.statusIcons` ids `privacy`, `failedUnits`, on by default;
  each takes no room while it has nothing to show, and its popout closes once empty):
  - `privacy`: microphone, camera and screen sharing in use, and by which apps (`services/Privacy.qml`, from
    Quickshell's PipeWire service). Mic: an app's input audio stream, not one recording a sink nor a level meter
    (`stream.monitor`, e.g. a volume mixer's); shown crossed out ("muted" in the popout) when every input those streams
    read from is muted, e.g. by the mic quick toggle. Camera and screen: the reader of a video source, the screen when
    the source is Hyprland's portal (`xdph-streaming-*`). An app that opens the camera directly rather than through
    PipeWire isn't seen (Chromium browsers need their "PipeWire Camera support" flag).
  - `failedUnits`: failed systemd units, system and user, with when each failed (C++ `FailedUnits`, re-read when
    systemd reports a unit changing). The popout opens a unit's journal in the terminal, restarts it or dismisses it
    (`reset-failed`); a system unit asks for the password through the shell's polkit agent. After a restart a toast
    says "restarted" or "failed again", checked 1 s after systemd reports it started (a service counts as started as
    soon as its program launches, even if it exits straight after); waiting to restart itself (`auto-restart`) counts as
    failed. Restart and dismiss are disabled while one is running, and restart for units systemd won't start by request
    (e.g. scopes).
- **Launcher places** (`:places`, a "Places" action): home, the XDG folders and the bookmarks of GTK file managers
  and Dolphin (`modules/launcher/services/Places.qml`, re-read when those files change); picking one opens it in the
  default file manager.
- **Colour schemes from files, no generation**: no wallpaper-based (dynamic) schemes or variants. Schemes are JSON
  files shaped like the state `scheme.json` (`{"name", "flavour", "mode", "colours": {role: hex}}`):
  - bundled: `assets/schemes/<name>/<flavour>.json`, generated by `scripts/generate-schemes.py` from each theme's
    official palette (not the CLI's Material-harmonized ones), adjusted only where needed to meet WCAG contrast: catppuccin, dracula, everforest, gruvbox, nord,
    oldworld, onedark, rosepine, solarized and tokyonight. caelestia (dark, light), everblush and shadotheme are
    copied unchanged from the CLI (`scripts/upstream-schemes`, GPL-3.0); darkgreen is left out. Where a theme has
    dark and light versions, the mode is part of the flavour (`gruvbox dark-hard`, `everforest light`);
  - user: `*.json` anywhere under `paths.schemeDir` (default `~/.config/caelestia/schemes`, env
    `CAELESTIA_SCHEMES_DIR`). A missing `name`/`flavour` defaults to the folder/file name
    (`nord/dark.json`), a missing colour to bundled Mocha, and a user scheme replaces a bundled one with the same
    name and flavour. A missing folder is fine (no schemes, no error) and is picked up when created.

  `services/Schemes.qml` lists them for the launcher's `>scheme` picker (upstream's `SchemeItem` and "Scheme" action
  are kept; the highlighted scheme is previewed live, starting on the applied one) and IPC
  `scheme list/get/set <name> <flavour>`. Picking one copies it to
  `~/.local/state/caelestia/scheme.json`, which `services/Colours.qml` watches as upstream does (Mocha until one
  is picked). Only the shell is themed; the CLI also themed other apps. Removed: the variant picker, light/dark
  toggle and actions, and `services.smartScheme`.
- **Wallpapers**: `services/Wallpapers.qml` stores the current wallpaper in
  `~/.local/state/caelestia/wallpaper/path.txt` itself, with no scheme generation. Added IPC
  `wallpaper random`; the launcher's Random and Settings actions use `qs -c caelestia ipc call`.
- **Recording**: `assets/record.sh` uses `wf-recorder` instead of gpu-screen-recorder. wf-recorder can't
  pause, so the pause button is removed.
- **Removed widgets** for dependencies that aren't installed (widgets only, their sections stay):
  - caelestia CLI: CLI version row (About), "Smart colour scheme" toggle (Services), "Dark theme" toggle
    and "Colours" button (Wallpaper & style), "Variants" fuzzy-search toggle (Launcher)
- **Brightness**: monitors without DDC (all external monitors on Asahi) are not controllable
  (`Brightness.Monitor.controllable`): no OSD brightness slider, no bar-scroll/IPC changes. Upstream falls
  back to brightnessctl for them, which changes the laptop panel instead.
- **Wi-Fi connecting** (`utils/NetworkConnection.qml`, `services/Nmcli.qml`, bar `Network.qml`, settings
  `NetworkList.qml`/`AddNetworkPage.qml`): every attempt reports its result, so a failure shows a toast with nmcli's
  error and stops the spinner instead of hanging. A saved profile without its password asks for one. The settings
  app asks for passwords on the Add network page (pre-filled) instead of waiting forever. Clicking a network first asks NetworkManager for its saved
  profile (`Nmcli.findSavedProfile`; the cached lists can be empty or stale) and activates it; a password network
  without one asks for its password straight away (upstream disconnected first, then probed without a password,
  ~6 s, leaving a half-made profile). Enhanced Open (OWE) networks don't count as needing a password
  (`AccessPoint.needsPassword`). Retry delays actually wait (`Nmcli.runAfter`), and failures log
  nmcli's message. A slow connection is no longer reported as failed: the safety timeout is 45 s (was 4 s), and only
  a real failure emits `connectionFailed` (upstream also emitted it for profile lookups and retried attempts, so the
  password page showed an error and deleted the profile). The password page finishes on nmcli's success instead of
  waiting for the network list, which can lag and tripped its 10 s "failed" watchdog. Saved networks reconnect via
  `nmcli connection up` (`Nmcli.connectSavedNetwork`), and new profiles aren't pinned to one access point (BSSID),
  so dual-band networks don't get a password-less duplicate. Both password fields have an eye toggle.
- **Wi-Fi lists** (settings `NetworkList.qml`, bar `Network.qml`): both show `Nmcli.sortedNetworks`, sorted once per
  refresh (connected, connecting, saved, signal) instead of in live bindings over every access point. With 100+ networks nearby, the binding
  re-sorted ~1000 times per scan and froze the shell for ~4 s each time. The All networks page has a search field
  (by name; `NetworkList.filterText`). `StyledTextField` gained a clickable trailing icon
  (`trailingIconInteractive`, `trailingIconClicked`) for the password eye and the search clear button.
- **Toggle buttons** (`components/controls/ButtonBase.qml`): start from their real `checked` state instead of off.
- **Polkit agent** (`modules/polkit/Polkit.qml`): the shell registers as the polkit agent and shows its own
  password prompt (dims all screens, prompt on the focused one), replacing hyprpolkitagent.
- **Bluetooth**: the Pair new device page has a search field (name or address).
- **Temperatures**: a reading of 0 (the services' value when there's no sensor) shows "N/A" on the performance
  cards and lock screen. Asahi exposes no CPU/GPU die temperature, and the CPU service only knows Intel/AMD labels.
- **Lyrics**: the dashboard media tab's lyrics panel and the "Lyrics backend" setting are removed (no more
  LRCLIB/NetEase lookups); the tab is narrower, with the player switcher moved under the playback controls
  (`modules/dashboard/media/PlayerSelector.qml`). The C++ `Lyrics` service and its config (`services.lyricsBackend`,
  `paths.lyricsDir`) are removed too; the services plugin no longer links Qt Network.
- **GIFs removed**: the bongo cat under the dashboard's media controls and the spinning GIF in the session menu,
  with their assets and config (`paths.mediaGif`, `paths.sessionGif`, `general.sessionGifSpeed`).

## Build

Only the C++ parts are built; the repo itself is the Quickshell config (`qs -c caelestia`).

```sh
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DENABLE_MODULES="extras;plugin" \
    -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DCMAKE_INSTALL_LIBDIR=lib -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config
cmake --build build
cmake --install build
```

`just install` runs these; `just restart` restarts the running shell (needed after installing a new plugin).

Needs [m3shapes](https://github.com/soramanew/m3shapes) in the same prefix, and at runtime
`QML_IMPORT_PATH=~/.local/lib/qt6/qml` and `CAELESTIA_LIB_DIR=~/.local/lib/caelestia`.
