# Leonida Custom Radio

> [!WARNING]
> **W.I.P — Early Development:** Only **one** radio station can be swapped reliably out of the box right now (**Radio On-U**, `ADAT ID 0xc8402a6b`).  
> This mod is still in early development and is currently **missing the `ADAT ID`s for the other stations** (multi-track stations store individual songs and DJ breaks across many separate ADAT IDs). If anyone wants to help find, verify, or submit ADAT IDs for more stations, **contributions are welcome!** See [Contributing Station ADAT IDs](#contributing-station-adat-ids) below.

Custom music station mod, live **Navidrome / OpenSubsonic** bridge, album art HUD, interactive **Music Player**, and **16-band spectrum visualizer** for **`larp` / `larp-amd`** (Linux & Proton).

> **Default Station Replaced:** Replaces **Radio On-U** (`ADAT ID 0xc8402a6b`) out of the box without modifying `audio.rpf` or touching copyrighted game assets. Every other station stays vanilla unless you bind `ADAT ID`s manually (or toggle `Override ALL (*)`).

---

## Features

- **Non-destructive Radio On-U replacement (`0xc8402a6b`):** Intercepts DirectStorage `ADAT` reads from `audio.rpf` and substitutes stereo 48 kHz `f32` PCM cleanly on the fly.
- **Album Art Everywhere (Navidrome & Local Music):**
  - Fetches album/playlist cover art from Navidrome (`getCoverArt`) and extracts embedded or folder artwork from local `.mp3`/`.flac`/`.ogg`/`.opus`/`.m4a` tracks via `ffmpeg` (plus pure-Rust `METADATA_BLOCK_PICTURE` parsing for `.opus`).
  - Decodes PNG covers in pure Rust (LRU cover cache) and renders rounded-square thumbnails inside both the **`F4` Now Playing HUD** and **`F3` Music Player** drawer.
- **Navidrome / OpenSubsonic streaming (Symfonium-compatible):** Browse your playlists, starred favorites, and albums directly from inside the game. Tracks and artwork pre-cache via a background Proton bridge launched alongside `linux/run.sh`.
- **ITU-R BS.1770-4 K-Weighted Loudness Normalization:** Pairs K-weighted stereo loudness leveling (`-15 dBFS` broadcast headroom) with `R128_TRACK_GAIN` / `REPLAYGAIN_TRACK_GAIN` calibration so bass-heavy masters and quiet tracks stay balanced from frame 1.
- **Local Music Importer:** Batch-convert `.mp3`, `.flac`, `.ogg`, `.opus`, `.m4a`, `.aac`, `.wav`, or `.m3u`/`.m3u8` playlists into normalized 48 kHz `.opus` tracks (`--cover` supported).
- **In-Game Music Player (`F3` / `Shift+F7`) & Now Playing HUD (`F4`):** Includes album art thumbnails, a real-time 16-band Goertzel spectrum analyzer, track/artist metadata tags, shuffle/pause/skip, and a live **Radio Volume (`0%`–`200%`)** slider.
- **Zero-Interference Controller Support:** Works on Xbox and DualSense / DualShock 4 pads (`View + ...` chords and full gameplay masking while the player drawer is open).

---

## Download & Install

Grab the files from [GitHub Releases](https://github.com/SylveonaMx/Leonida-Custom-Radio/releases):

### Option 1: Single-file Installer with GTA VI Desktop UI (Easiest)

Download `Leonida-Custom-Radio-install.sh`, make it executable, and run it:

```bash
curl -fsSLO https://github.com/SylveonaMx/Leonida-Custom-Radio/releases/download/v1.3.0/Leonida-Custom-Radio-install.sh
chmod +x Leonida-Custom-Radio-install.sh
./Leonida-Custom-Radio-install.sh
```

Running it launches the **Leonida Custom Radio GTA VI / Vice City GTK4 setup window** (with `zenity` / `kdialog` / `whiptail` / terminal fallback) where you can configure everything in one place:
1. **Game & Runner (`LARP_GAME_EXE`):** Auto-detects `game_scarlett_master.exe` and both **`Larp v1.2.6+`** and **`larp-amd`** installations, keeping `v1.2.6` shaders intact so your GPU shader cache stays warm.
2. **Station Tuner:** Pick **`Radio On-U (0xc8402a6b)`** (currently the only pre-mapped station), toggle **`Override ALL Stereo Stations (*)`** as a global override, enter custom hex IDs manually, or rescan `play.log` live for detected streams.
3. **Music Source:** Connect **Navidrome / OpenSubsonic** (plus test connection & bind a default playlist) or import a local music folder.
4. **Install & Launch Console:** Live progress, keybind card, and 1-click game launch.

Or run non-interactively / script it via CLI flags:

```bash
./Leonida-Custom-Radio-install.sh \
  --target /path/to/your/larp-folder \
  --game /path/to/game_scarlett_master.exe \
  --station "Radio On-U" \
  -y
```

### Option 2: Extract `.tar.gz` or `.zip`

```bash
curl -fsSLO https://github.com/SylveonaMx/Leonida-Custom-Radio/releases/download/v1.3.0/Leonida-Custom-Radio.tar.gz
tar -xzf Leonida-Custom-Radio.tar.gz
cd Leonida-Custom-Radio
./install.sh
```

*(Pass `--cli` for terminal prompts or `-y --target <dir> --station <name_or_id>` for scripted installs. Verify downloads with `Leonida-Custom-Radio.sha256`: `sha256sum -c Leonida-Custom-Radio.sha256`.)*

### Option 3: Source Checkout (`git clone` + build)

```bash
git clone https://github.com/SylveonaMx/Leonida-Custom-Radio.git
cd Leonida-Custom-Radio
./install.sh --target /path/to/Larp-or-larp-amd --mode source --build -y
```

What `install.sh` does:
1. Backs up existing `bin/larp.exe`, `bin/shader-replace/` (unless preserved), and `linux/run.sh` (`*.pre-custom-radio.bak`).
2. Installs the matching Custom Radio runtime (`Larp v1.2.6` or `larp-amd`) — keeping existing `Larp v1.2.6` shaders intact by default (`--keep-shaders` / `--force-shaders`) — or applies `0002-custom-radio-v1.2.6.patch` / `0001-custom-radio-integration.patch` in source mode.
3. Installs `tools/custom-radio.sh` and patches `linux/run.sh` so Proton mounts your radio folder (`PV_RW`) and runs the background Navidrome cache bridge while playing.
4. Saves your selected `LARP_GAME_EXE`, enables `LARP_CUSTOM_RADIO="1"` in `~/.config/larp/linux.env`, and writes your selected station replacement (`Radio On-U`, `*`, or custom IDs) to `~/.local/share/larp/custom_radio/stations.toml`.

*(Note: For users updating from `VIctory-xmem-custom-radio` to `larp` / `larp-amd`, copy/link your playlists into `~/.local/share/larp/custom_radio/` or run `install.sh` directly.)*

---

## Navidrome / OpenSubsonic Setup

Works with any **Navidrome** or **OpenSubsonic** server (great if you already organize playlists with **Symfonium**). Credentials are stored in `~/.local/share/larp/custom_radio/navidrome.toml` with `chmod 600` using a **salted MD5 token** (never your plaintext password).

1. **Link your server** (add `--insecure` only if your server uses a self-signed TLS certificate):
   ```bash
   cd /path/to/your/larp-folder
   ./tools/custom-radio.sh navidrome setup https://music.example.com/
   ```
   *(Or do this directly during installation: `./install.sh --navidrome https://music.example.com/ --navidrome-user myname`.)*

2. **Verify your synced playlists and albums:**
   ```bash
   ./tools/custom-radio.sh navidrome list
   ```

3. **Bind a default Navidrome playlist onto Radio On-U (optional):**
   ```bash
   ./tools/custom-radio.sh navidrome bind "Drive Synthwave" --station custom_1 --shuffle
   ```
   Even without binding a fixed playlist, all `[Navidrome]` playlists, `[Starred]` favorites, and recent `[Album]`s can be browsed and started live inside the **`F3` / `Shift+F7` Music Player**.

4. **Launch normally via `./linux/run.sh`:**  
   When `LARP_CUSTOM_RADIO="1"` and `navidrome.toml` exist, `linux/run.sh` automatically spawns `tools/custom-radio.sh bridge` in the background to refresh `library.toml` and pre-cache upcoming tracks into `.opus` for smooth playback inside Proton's sandbox.

---

## Local Music Setup (`.mp3`, `.flac`, `.m3u`, etc.)

**Requirements:** `python3` and `ffmpeg` (with `libopus` support, e.g. `sudo pacman -S ffmpeg` or `sudo apt install ffmpeg`).

Import folders, individual tracks, or `.m3u`/`.m3u8` playlists onto **Radio On-U** (`custom_1`):

```bash
cd /path/to/your/larp-folder

# Convert to 48 kHz stereo .opus with loudness normalization and shuffle:
./tools/custom-radio.sh import ~/Music/DriveMix --normalize --shuffle
```

Common options:
- `--station <name>` — Target station name in `stations.toml` (default: `custom_1`, pre-bound to **Radio On-U**)
- `--normalize` — EBU R128 loudness normalization (`-14 LUFS`)
- `--shuffle` / `--no-shuffle` — Shuffle order or preserve numbered track order
- `--clear` — Replace existing tracks in `station_1/` before importing
- `--cover <image>` / `--no-covers` — Supply custom square artwork or skip extracting embedded/folder cover art
- `--format opus|wav` and `--bitrate 192k` — Output format/bitrate (`opus` default)

To backfill album art PNGs (`covers/`) for already-imported tracks or synced Navidrome playlists:
```bash
./tools/custom-radio.sh covers sync
```

All imported `.opus`/`.wav` tracks also show up under **`[Local]`** in the in-game Music Player.

---

## In-Game Controls

Tune your vehicle radio to **Radio On-U** to hear your station and display the custom overlay.

### Keyboard
| Shortcut | Action |
|---|---|
| `F3` or `Shift+F7` | Open / close interactive **Music Player** |
| `F4` | Toggle **Now Playing** corner card & 16-band spectrum visualizer |
| `F2` / `Shift+F2` | Next / Previous track *(also `Shift+F8` / `Ctrl+F8`)* |

*(Plain `F7` first-person view and plain `F8` vehicle camera auto-center remain completely untouched.)*

Inside the open **Music Player**: `Up`/`Down` move, `Enter`/`Right` play or adjust volume/toggles, `Left`/`Backspace` go back or lower volume, `Space` play/pause, `R` reload/sync Navidrome library, `V` shuffle, `S` spectrum visualizer, `+/=` or `-` volume, `Esc` close.

### Controller (Xbox & DualSense / DualShock 4)
| Input | Action |
|---|---|
| `View + D-Pad Down` | Open / close **Music Player** |
| `View + RB` or `View + D-Pad Right` | Next track |
| `View + LB` or `View + D-Pad Left` | Previous track |
| `View + D-Pad Up` | Toggle **Now Playing** HUD |

*(Quick `View` taps still change camera and long holds still open the Interaction Menu; while Music Player is open, all gameplay inputs are masked so you don't accidentally exit your car.)*

---

## Station Support & Contributing Station ADAT IDs

Right now this project is **early-development W.I.P.** — **Radio On-U (`0xc8402a6b`)** is the **only individual station** pre-mapped and guaranteed to swap completely out of the box, because `Radio On-U` plays from a single continuous `ADAT` stream.

All other multi-track stations are **missing their `ADAT ID`s** in `payload/config/station-presets.toml` (and split each song and DJ segment across separate ADAT IDs). You can still use **`Override ALL Stereo Stations (*)`** (`LARP_CUSTOM_RADIO_ALL="1"`) to override every radio stream at once, or manually scan/bind IDs yourself.

### How to Contribute `ADAT ID`s

If you'd like to help map the rest of the radio dial:

```bash
# Inspect stereo ADAT IDs logged to ~/.local/share/larp/play.log while switching stations:
./tools/custom-radio.sh scan

# Or interactively label stations while cycling through stations in-game:
./tools/custom-radio.sh calibrate

# View your current bindings and presets:
./tools/custom-radio.sh list
./tools/custom-radio.sh presets list
```

You can submit a **Pull Request** updating [`payload/config/station-presets.toml`](payload/config/station-presets.toml) or open an **Issue** sharing verified station names + hex `ADAT ID`s (`0x...`) from your `play.log` / `calibrate` captures.

### Environment Variables (`~/.config/larp/linux.env`)

| Variable | Values | Purpose |
|---|---|---|
| `LARP_CUSTOM_RADIO` | `1` / `0` | Enable or disable custom radio |
| `LARP_CUSTOM_RADIO_HUD` | `1`, `toast`, `0` | `1` = visible while playing, `toast` = 6 s popup on track/station change, `0` = off |
| `LARP_CUSTOM_RADIO_VOLUME` | `0`–`200` (default `100`) | Radio volume % (also adjustable live in-game) |
| `LARP_CUSTOM_RADIO_VIS` | `1` / `0` | Toggle 16-band live spectrum visualizer |
| `LARP_CUSTOM_RADIO_PAD` | `1` / `0` | Enable/disable `View + ...` controller chords |
| `LARP_CUSTOM_RADIO_ALL` | `1` / `0` | Override **every** radio station with `custom_1` instead of only **Radio On-U** |
| `LARP_CUSTOM_RADIO_DIR` | `<path>` | Custom radio data folder (default: `~/.local/share/larp/custom_radio`) |
| `LARP_RADIO_PROBE` | `1` | Extra DirectStorage `audio.rpf` / `ADAT` debug logging |

---

## Uninstall

```bash
./uninstall.sh --target /path/to/your/larp-folder
```

This restores backed-up `*.pre-custom-radio.bak` files and sets `LARP_CUSTOM_RADIO="0"` while keeping your playlists and Navidrome cache safe (add `--purge-config` to delete `~/.local/share/larp/custom_radio/` too).

---

## Credits & Inspirations

- **`larp` / `larp-amd`:** D3D12.X / Xbox HLE runtime (`larpcity/larp`, `iceboerg00/larp-amd`).
- **`GTA-VI-Spotify-Radio` by [`c4k3ss`](https://github.com/c4k3ss/GTA-VI-Spotify-Radio) (MIT):** Inspired the LRU album-art caching architecture (`32`-cover bounded cache) and **ITU-R BS.1770-4 K-weighted loudness calibration** curve adopted in `custom_radio`.
