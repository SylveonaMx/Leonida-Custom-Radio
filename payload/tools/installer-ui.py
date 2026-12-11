#!/usr/bin/env python3
"""Leonida Custom Radio — GTA VI / Vice City themed GTK4 desktop installer UI."""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
import math
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import threading
import time

try:
    import tomllib
except ModuleNotFoundError:  # pragma: no cover
    tomllib = None

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk, Pango  # noqa: E402
import cairo  # noqa: E402


VICE_CSS = """
window, .leonida-root {
    background-image: linear-gradient(155deg, #160926 0%, #090813 48%, #07131e 100%);
    color: #f6f0ff;
    font-family: "Adwaita Sans", "Fira Sans", sans-serif;
}

headerbar.leonida-header {
    background-color: rgba(11, 9, 22, 0.72);
    border-bottom: 1px solid rgba(255, 46, 147, 0.25);
    box-shadow: none;
    min-height: 42px;
}

.leonida-win-title {
    font-family: "Fira Sans Compressed", "Adwaita Sans", sans-serif;
    font-weight: 800;
    letter-spacing: 2px;
    font-size: 13px;
    color: #ffd1e8;
}

.step-bar {
    background-color: rgba(13, 10, 26, 0.85);
    border-bottom: 1px solid rgba(255, 255, 255, 0.08);
    padding: 8px 18px;
}

button.step-pill {
    background-image: none;
    background-color: rgba(255, 255, 255, 0.04);
    border: 1px solid rgba(255, 255, 255, 0.10);
    border-radius: 999px;
    padding: 6px 14px;
    color: #9e93bc;
    font-size: 12px;
    font-weight: 700;
    letter-spacing: 0.7px;
    transition: all 160ms ease;
}

button.step-pill:hover {
    background-color: rgba(255, 46, 147, 0.16);
    border-color: rgba(255, 46, 147, 0.55);
    color: #ffffff;
}

button.step-pill.active {
    background-image: linear-gradient(135deg, #ff2e93 0%, #ff7a3d 100%);
    border-color: rgba(255, 209, 102, 0.65);
    color: #ffffff;
    box-shadow: 0 3px 14px rgba(255, 46, 147, 0.42);
}

button.step-pill.done {
    background-color: rgba(0, 229, 255, 0.12);
    border-color: rgba(0, 229, 255, 0.45);
    color: #9af4ff;
}

.vice-card {
    background-color: rgba(18, 15, 34, 0.88);
    border: 1px solid rgba(255, 46, 147, 0.24);
    border-radius: 14px;
    padding: 16px 18px;
    box-shadow: 0 8px 24px rgba(0, 0, 0, 0.35);
}

.vice-section-title {
    font-family: "Fira Sans Compressed", "Adwaita Sans", sans-serif;
    font-weight: 800;
    font-size: 16px;
    letter-spacing: 1px;
    color: #ffffff;
}

.vice-subtitle {
    color: #b5abcf;
    font-size: 12.5px;
}

button.select-card {
    background-image: none;
    background-color: rgba(25, 21, 46, 0.90);
    border: 1px solid rgba(255, 255, 255, 0.11);
    border-radius: 12px;
    padding: 11px 14px;
    color: #efe8ff;
    transition: all 150ms ease;
}

button.select-card:hover {
    background-color: rgba(45, 25, 68, 0.92);
    border-color: rgba(255, 122, 61, 0.65);
}

button.select-card.selected {
    background-image: linear-gradient(145deg, rgba(255, 46, 147, 0.22), rgba(0, 229, 255, 0.14));
    border: 1.5px solid #00e5ff;
    box-shadow: 0 0 16px rgba(0, 229, 255, 0.22);
}

button.station-tile {
    background-image: none;
    background-color: rgba(21, 18, 40, 0.92);
    border: 1px solid rgba(255, 255, 255, 0.10);
    border-radius: 11px;
    padding: 10px 12px;
    color: #f4eeff;
    transition: all 140ms ease;
}

button.station-tile:hover {
    background-color: rgba(44, 24, 62, 0.95);
    border-color: rgba(255, 46, 147, 0.60);
}

button.station-tile.selected {
    background-image: linear-gradient(135deg, rgba(255, 46, 147, 0.28), rgba(255, 122, 61, 0.18));
    border: 1.5px solid #ff2e93;
    box-shadow: 0 0 14px rgba(255, 46, 147, 0.30);
}

.pill-ready {
    background-color: rgba(0, 229, 255, 0.16);
    border: 1px solid rgba(0, 229, 255, 0.50);
    color: #7df2ff;
    border-radius: 999px;
    padding: 2px 9px;
    font-size: 10.5px;
    font-weight: 700;
}

.pill-gold {
    background-color: rgba(255, 209, 102, 0.16);
    border: 1px solid rgba(255, 209, 102, 0.55);
    color: #ffe28a;
    border-radius: 999px;
    padding: 2px 9px;
    font-size: 10.5px;
    font-weight: 700;
}

.pill-pink {
    background-color: rgba(255, 46, 147, 0.18);
    border: 1px solid rgba(255, 46, 147, 0.55);
    color: #ff99cb;
    border-radius: 999px;
    padding: 2px 9px;
    font-size: 10.5px;
    font-weight: 700;
}

.pill-muted {
    background-color: rgba(255, 255, 255, 0.06);
    border: 1px solid rgba(255, 255, 255, 0.13);
    color: #9e93bc;
    border-radius: 999px;
    padding: 2px 9px;
    font-size: 10.5px;
    font-weight: 700;
}

.pill-warn {
    background-color: rgba(255, 92, 69, 0.18);
    border: 1px solid rgba(255, 110, 82, 0.65);
    color: #ffb19f;
    border-radius: 999px;
    padding: 2px 9px;
    font-size: 10.5px;
    font-weight: 700;
}

.mono-hex {
    font-family: "CaskaydiaCove Nerd Font Mono", "DejaVu Sans Mono", monospace;
    font-size: 11.5px;
    color: #8eeeff;
}

.mono-dim {
    font-family: "CaskaydiaCove Nerd Font Mono", "DejaVu Sans Mono", monospace;
    font-size: 11px;
    color: #9d93ba;
}

entry.vice-entry, passwordentry.vice-entry {
    background-color: rgba(10, 9, 20, 0.90);
    border: 1px solid rgba(255, 46, 147, 0.35);
    border-radius: 9px;
    padding: 7px 11px;
    color: #ffffff;
    caret-color: #00e5ff;
    min-height: 36px;
}

entry.vice-entry:focus-within, passwordentry.vice-entry:focus-within {
    border-color: #00e5ff;
    box-shadow: 0 0 10px rgba(0, 229, 255, 0.25);
}

button.vice-btn {
    background-image: none;
    background-color: rgba(255, 255, 255, 0.08);
    border: 1px solid rgba(255, 255, 255, 0.16);
    border-radius: 9px;
    padding: 8px 15px;
    color: #f4eeff;
    font-weight: 600;
}

button.vice-btn:hover {
    background-color: rgba(255, 46, 147, 0.20);
    border-color: rgba(255, 46, 147, 0.55);
}

button.vice-primary {
    background-image: linear-gradient(135deg, #ff2e93 0%, #ff7a3d 100%);
    border: 1px solid rgba(255, 209, 102, 0.55);
    border-radius: 10px;
    padding: 10px 22px;
    color: #ffffff;
    font-weight: 800;
    letter-spacing: 0.6px;
    box-shadow: 0 4px 18px rgba(255, 46, 147, 0.42);
}

button.vice-primary:hover {
    background-image: linear-gradient(135deg, #ff45a0 0%, #ff8f52 100%);
    box-shadow: 0 6px 22px rgba(255, 46, 147, 0.58);
}

button.vice-primary:disabled {
    opacity: 0.45;
    box-shadow: none;
}

button.vice-cyan {
    background-image: linear-gradient(135deg, #00b4d8 0%, #0077b6 100%);
    border: 1px solid rgba(142, 238, 255, 0.55);
    border-radius: 10px;
    padding: 9px 18px;
    color: #ffffff;
    font-weight: 700;
}

button.vice-cyan:hover {
    background-image: linear-gradient(135deg, #00d4ff 0%, #0096c7 100%);
}

switch.vice-switch {
    background-color: rgba(255, 255, 255, 0.14);
    border: 1px solid rgba(255, 255, 255, 0.18);
}

switch.vice-switch:checked {
    background-image: linear-gradient(135deg, #ff2e93 0%, #00e5ff 100%);
    border-color: #00e5ff;
}

.console-box {
    background-color: #06050c;
    border: 1px solid rgba(0, 229, 255, 0.28);
    border-radius: 10px;
    padding: 10px;
    font-family: "CaskaydiaCove Nerd Font Mono", "DejaVu Sans Mono", monospace;
    font-size: 11.5px;
    color: #d7f8ff;
}

textview.console-box text {
    background-color: #06050c;
    color: #d7f8ff;
}

progressbar.vice-progress trough {
    background-color: rgba(255, 255, 255, 0.08);
    border-radius: 999px;
    min-height: 9px;
}

progressbar.vice-progress progress {
    background-image: linear-gradient(90deg, #ff2e93 0%, #ff8a3d 55%, #00e5ff 100%);
    border-radius: 999px;
    min-height: 9px;
}

.footer-bar {
    background-color: rgba(11, 9, 22, 0.90);
    border-top: 1px solid rgba(255, 46, 147, 0.22);
    padding: 12px 20px;
}
"""


@dataclass
class PresetInfo:
    key: str
    name: str
    adat_ids: list[str] = field(default_factory=list)
    note: str = ""
    from_log: bool = False
    blocks: int = 0


def read_env_var(path: Path, key: str) -> str:
    if not path.is_file():
        return ""
    pat = re.compile(rf"^\s*(?:export\s+)?{re.escape(key)}\s*=\s*(.+?)\s*$")
    val = ""
    with path.open("r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            m = pat.match(line)
            if not m:
                continue
            raw = m.group(1)
            try:
                parts = shlex.split(raw, comments=True)
                val = parts[0] if parts else ""
            except ValueError:
                val = raw.strip().strip("'\"")
    return val


def resolve_game_exe(raw: str) -> str:
    if not raw:
        return ""
    p = Path(os.path.expanduser(raw)).resolve()
    if p.is_file():
        return str(p)
    if p.is_dir():
        for sub in (p / "game_scarlett_master.exe", p / "game" / "game_scarlett_master.exe"):
            if sub.is_file():
                return str(sub)
    return ""


def discover_game_candidates(env_file: Path, larp_home: Path, explicit: str) -> list[str]:
    seen: set[str] = set()
    out: list[str] = []

    def add(p: str) -> None:
        resolved = resolve_game_exe(p)
        if resolved and resolved not in seen:
            seen.add(resolved)
            out.append(resolved)

    if explicit:
        add(explicit)
    env_game = read_env_var(env_file, "LARP_GAME_EXE")
    if env_game:
        add(env_game)

    try:
        ps_out = subprocess.check_output(["ps", "-eo", "args"], text=True, stderr=subprocess.DEVNULL)
        for m in re.findall(
            r'([A-Za-z]:[\\/][^\s"\r\n]+game_scarlett_master\.exe|/[^\s"\r\n]+game_scarlett_master\.exe)',
            ps_out,
        ):
            p = m.replace("\\", "/")
            if len(p) >= 3 and p[1] == ":":
                p = p[2:]
            add(p)
    except Exception:
        pass

    play_log = larp_home / "play.log"
    if play_log.is_file():
        text = play_log.read_text(encoding="utf-8", errors="replace")
        for m in reversed(re.findall(
            r'([A-Za-z]:[\\/][^"\r\n]+game_scarlett_master\.exe|/[^"\r\n]+game_scarlett_master\.exe)',
            text,
        )):
            p = m.replace("\\", "/")
            if len(p) >= 3 and p[1] == ":":
                p = p[2:]
            add(p)

    # Bounded quick scan of mounted drives and common game folders for instant 1-click setup.
    user = os.environ.get("USER", "")
    search_roots = [
        Path.home() / "Games",
        Path("/run/media") / user if user else Path("/run/media"),
        Path("/mnt"),
    ]
    for root in search_roots:
        if not root.is_dir():
            continue
        base_depth = len(root.parts)
        try:
            for dirpath, dirnames, filenames in os.walk(root):
                cur = Path(dirpath)
                if len(cur.parts) - base_depth > 4:
                    dirnames[:] = []
                    continue
                if "game_scarlett_master.exe" in filenames:
                    add(str(cur / "game_scarlett_master.exe"))
                    dirnames[:] = []
        except OSError:
            pass
    return out


def discover_targets(pkg_dir: Path, explicit: str) -> list[tuple[str, str, str, bool]]:
    """Return list of (path, variant, label, is_running)."""
    home = Path.home()
    roots: list[Path] = []
    if explicit:
        roots.append(Path(os.path.expanduser(explicit)))
    roots.extend([
        pkg_dir.parent / "Larp",
        pkg_dir.parent / "larp",
        pkg_dir.parent / "larp-amd",
        home / "Documents" / "GTA" / "Larp",
        home / "Documents" / "GTA" / "larp",
        home / "Documents" / "GTA" / "larp-amd",
        home / "Larp",
        home / "larp",
        home / "larp-amd",
    ])
    gta_dir = home / "Documents" / "GTA"
    if gta_dir.is_dir():
        for entry in sorted(gta_dir.iterdir()):
            roots.append(entry)

    active_procs = ""
    try:
        active_procs = subprocess.check_output(["ps", "-eo", "args"], text=True, stderr=subprocess.DEVNULL)
    except Exception:
        pass

    seen: set[str] = set()
    out: list[tuple[str, str, str, bool]] = []
    for raw in roots:
        try:
            p = str(raw.expanduser().resolve())
        except OSError:
            continue
        if p in seen or not os.path.isdir(p):
            continue
        linux_run = Path(p) / "linux" / "run.sh"
        has_bin = (Path(p) / "bin" / "larp.exe").is_file()
        has_cargo = (Path(p) / "Cargo.toml").is_file()
        if not (linux_run.is_file() and (has_bin or has_cargo)):
            continue
        seen.add(p)

        variant = "larp-amd"
        label = "Source checkout" if has_cargo else "Release build"
        build_txt = Path(p) / "BUILD.txt"
        run_text = linux_run.read_text(encoding="utf-8", errors="replace")
        if build_txt.is_file():
            btext = build_txt.read_text(encoding="utf-8", errors="replace")
            if re.search(r"v1\.2\.[6-9]|v1\.[3-9]", btext, re.IGNORECASE):
                variant = "v1.2.6"
            first = next((ln.strip() for ln in btext.splitlines() if ln.strip()), "")
            if first:
                label = first[:64]
        elif "LARP_AMD_GLASS_PREPASS" in run_text or (Path(p) / "bin" / "fsr").is_dir():
            variant = "v1.2.6"
            label = f"Larp v1.2.6+ ({label})"
        elif "LARP_FSR_PATH" in run_text or "larp-amd" in Path(p).name.lower():
            variant = "larp-amd"
            label = f"larp-amd ({label})"

        installed = (Path(p) / "tools" / "custom-radio.sh").is_file()
        if installed:
            label = f"{label} • Mod Installed"
        is_running = (p in active_procs and "larp.exe" in active_procs) or (
            p.replace("/", "\\") in active_procs and "larp.exe" in active_procs
        )
        out.append((p, variant, label, is_running))
    return out


def scan_play_log_adats(play_log: Path) -> dict[str, int]:
    candidates: dict[str, int] = {}
    if not play_log.is_file():
        return candidates
    pat = re.compile(
        r"custom_radio:\s+(?:overriding|unmapped) stereo ADAT stream.*?\badat_id=(0x[0-9a-fA-F]+)(?:\s+blocks=(\d+))?"
    )
    with play_log.open("r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = pat.search(line)
            if m:
                aid = m.group(1).lower()
                blk = int(m.group(2)) if m.group(2) else 0
                candidates[aid] = max(candidates.get(aid, 0), blk)
    return candidates


def format_adat_summary(adats: list[str], *, max_inline: int = 2) -> str:
    """Format an ADAT hex ID list concisely so multi-track stations stay compact in UI."""
    if not adats:
        return "Scan in-game or pair with *"
    if len(adats) <= max_inline:
        return ", ".join(adats)
    return f"{len(adats)} streams  •  {adats[0]}, …"


def load_station_catalog(pkg_dir: Path, radio_dir: Path, larp_home: Path) -> tuple[list[PresetInfo], set[str]]:
    presets: list[PresetInfo] = []
    by_key: dict[str, PresetInfo] = {}

    def read_toml(p: Path) -> dict:
        if not p.is_file() or tomllib is None:
            return {}
        try:
            with p.open("rb") as fh:
                return tomllib.load(fh)
        except Exception:
            return {}

    for src in (pkg_dir / "payload" / "config" / "station-presets.toml", radio_dir / "station-presets.toml"):
        data = read_toml(src)
        for item in data.get("preset") or data.get("station") or []:
            name = str(item.get("name", "")).strip()
            if not name:
                continue
            k = name.lower()
            adats = [str(a).strip().lower() for a in item.get("adat_ids", []) if str(a).strip()]
            note = str(item.get("note", "")).strip()
            if k not in by_key:
                obj = PresetInfo(key=f"preset:{name}", name=name, adat_ids=adats, note=note)
                by_key[k] = obj
                presets.append(obj)
            else:
                for a in adats:
                    if a not in by_key[k].adat_ids:
                        by_key[k].adat_ids.append(a)
                if note:
                    by_key[k].note = note

    current_ids: set[str] = set()
    st_data = read_toml(radio_dir / "stations.toml")
    for st in st_data.get("station", []):
        if st.get("name") == "custom_1":
            for a in st.get("adat_ids", []):
                current_ids.add(str(a).strip().lower())

    known_ids = {a for p in presets for a in p.adat_ids}
    log_ids = scan_play_log_adats(larp_home / "play.log")
    for aid, blk in sorted(log_ids.items(), key=lambda kv: (-kv[1], kv[0])):
        if aid not in known_ids and blk >= 10:
            presets.append(
                PresetInfo(
                    key=f"hex:{aid}",
                    name=f"Log Stream {aid}",
                    adat_ids=[aid],
                    note=f"Detected in play.log (blocks={blk})",
                    from_log=True,
                    blocks=blk,
                )
            )

    mapped = [p for p in presets if p.adat_ids and not p.from_log]
    from_log = [p for p in presets if p.from_log]
    unmapped = [p for p in presets if not p.adat_ids]
    return mapped + from_log + unmapped, current_ids


def load_library_playlists(radio_dir: Path) -> list[tuple[str, str]]:
    lib = radio_dir / "library.toml"
    if not lib.is_file() or tomllib is None:
        return []
    try:
        with lib.open("rb") as fh:
            data = tomllib.load(fh)
    except Exception:
        return []
    out: list[tuple[str, str]] = []
    for pl in data.get("playlist", []):
        kind = str(pl.get("kind", ""))
        if kind == "local":
            continue
        name = str(pl.get("name", "")).strip()
        cnt = len(pl.get("tracks", []))
        if name:
            out.append((name, f"{kind} • {cnt} tracks"))
    return out


class ViceHeroBanner(Gtk.DrawingArea):
    """Animated Vice City / Leonida neon sunset banner with swaying palms and VU bars."""

    def __init__(self) -> None:
        super().__init__()
        self.set_content_height(132)
        self.set_hexpand(True)
        self.t = 0.0
        self.subtitle_right = "v1.2.6 + LARP-AMD READY"
        self.set_draw_func(self._on_draw)
        GLib.timeout_add(45, self._tick)

    def _tick(self) -> bool:
        self.t += 0.055
        if self.get_mapped():
            self.queue_draw()
        return True

    def _draw_palm(self, cr: cairo.Context, base_x: float, base_y: float, scale: float, sway: float, flip: float = 1.0) -> None:
        cr.save()
        cr.translate(base_x, base_y)
        cr.scale(scale * flip, scale)
        cr.set_source_rgba(0.03, 0.02, 0.07, 0.92)
        cr.move_to(-4, 0)
        cr.curve_to(-2, -35, 8 + sway * 4, -68, 22 + sway * 7, -96)
        cr.line_to(27 + sway * 7, -95)
        cr.curve_to(14 + sway * 4, -67, 5, -34, 4, 0)
        cr.close_path()
        cr.fill()

        tx, ty = 24 + sway * 7, -95
        frond_angles = [-2.55, -2.05, -1.45, -0.75, -0.15, 0.45, 0.95]
        for idx, ang in enumerate(frond_angles):
            a = ang + sway * 0.05 * (1 if idx % 2 == 0 else -1)
            length = 38 + (idx % 3) * 6
            ex = tx + math.cos(a) * length
            ey = ty + math.sin(a) * length + 10
            cx = tx + math.cos(a) * (length * 0.52)
            cy = ty + math.sin(a) * (length * 0.42) - 8
            cr.move_to(tx, ty)
            cr.curve_to(cx, cy, cx + 4, cy + 5, ex, ey)
            cr.curve_to(cx - 2, cy + 9, tx + 2, ty + 4, tx, ty)
            cr.close_path()
            cr.fill()
        cr.restore()

    def _on_draw(self, _area: Gtk.DrawingArea, cr: cairo.Context, w: int, h: int) -> None:
        # Sky gradient
        sky = cairo.LinearGradient(0, 0, w, h)
        sky.add_color_stop_rgb(0.0, 0.09, 0.03, 0.17)
        sky.add_color_stop_rgb(0.45, 0.36, 0.06, 0.30)
        sky.add_color_stop_rgb(0.82, 0.78, 0.24, 0.28)
        sky.add_color_stop_rgb(1.0, 0.05, 0.14, 0.24)
        cr.set_source(sky)
        cr.rectangle(0, 0, w, h)
        cr.fill()

        # Subtle neon retro sun + Vice scanlines
        sun_cx = w * 0.77
        sun_cy = h * 0.60
        sun_r = 46.0
        sun_grad = cairo.LinearGradient(0, sun_cy - sun_r, 0, sun_cy + sun_r)
        sun_grad.add_color_stop_rgba(0.0, 1.0, 0.86, 0.38, 0.95)
        sun_grad.add_color_stop_rgba(0.55, 1.0, 0.39, 0.32, 0.92)
        sun_grad.add_color_stop_rgba(1.0, 1.0, 0.15, 0.56, 0.85)
        cr.save()
        cr.arc(sun_cx, sun_cy, sun_r, 0, math.tau)
        cr.clip()
        cr.set_source(sun_grad)
        cr.paint()
        # Horizon scanline cuts across lower half of sun
        cr.set_source_rgba(0.18, 0.04, 0.20, 0.88)
        for band_y in (sun_cy + 5, sun_cy + 14, sun_cy + 23, sun_cy + 31):
            cr.rectangle(sun_cx - sun_r, band_y, sun_r * 2, 3.2)
            cr.fill()
        cr.restore()

        # Horizon glow line
        horiz = cairo.LinearGradient(0, 0, w, 0)
        horiz.add_color_stop_rgba(0.0, 1.0, 0.18, 0.58, 0.75)
        horiz.add_color_stop_rgba(0.5, 1.0, 0.54, 0.24, 0.90)
        horiz.add_color_stop_rgba(1.0, 0.0, 0.90, 1.0, 0.85)
        cr.set_source(horiz)
        cr.rectangle(0, h - 2.5, w, 2.5)
        cr.fill()

        # Subtle Vice City horizon skyline silhouettes
        cr.set_source_rgba(0.05, 0.03, 0.10, 0.72)
        buildings = [
            (0.46, 26, 20), (0.485, 34, 24), (0.515, 22, 18), (0.54, 42, 22),
            (0.568, 28, 20), (0.595, 36, 24), (0.625, 24, 18), (0.65, 30, 22),
        ]
        for bx_frac, bw, bh in buildings:
            cr.rectangle(w * bx_frac, h - 18 - bh, bw, bh)
            cr.fill()
        cr.set_source_rgba(0.04, 0.03, 0.08, 0.86)
        cr.rectangle(0, h - 18, w, 18)
        cr.fill()

        sway = math.sin(self.t * 0.7)
        self._draw_palm(cr, w * 0.94, h + 4, 1.05, sway, flip=-1.0)
        self._draw_palm(cr, w * 0.87, h + 6, 0.78, -sway * 0.8, flip=-1.0)
        self._draw_palm(cr, 18, h + 10, 0.75, sway * 0.5, flip=1.0)

        # Animated 16-band equalizer spectrum cleanly positioned beside the sun
        eq_x0 = max(w * 0.59, 540.0)
        bar_w = 5.0
        gap = 3.5
        for i in range(16):
            amp = 0.22 + 0.72 * abs(math.sin(self.t * 1.45 + i * 0.42) * math.cos(self.t * 0.65 - i * 0.19))
            bh = 8.0 + amp * 34.0
            bx = eq_x0 + i * (bar_w + gap)
            by = h - 10 - bh
            g = cairo.LinearGradient(0, by, 0, h - 10)
            g.add_color_stop_rgba(0.0, 0.0, 0.90, 1.0, 0.92)
            g.add_color_stop_rgba(1.0, 1.0, 0.18, 0.58, 0.88)
            cr.set_source(g)
            cr.rectangle(bx, by, bar_w, bh)
            cr.fill()

        # "VI" Neon Emblem Box on left
        cr.save()
        badge_x, badge_y, badge_w, badge_h = 26, 26, 76, 76
        badge_grad = cairo.LinearGradient(badge_x, badge_y, badge_x + badge_w, badge_y + badge_h)
        badge_grad.add_color_stop_rgba(0.0, 1.0, 0.18, 0.58, 0.95)
        badge_grad.add_color_stop_rgba(0.6, 1.0, 0.50, 0.24, 0.95)
        badge_grad.add_color_stop_rgba(1.0, 0.0, 0.90, 1.0, 0.92)
        cr.set_source(badge_grad)
        cr.set_line_width(2.5)
        cr.new_sub_path()
        r = 14
        cr.arc(badge_x + badge_w - r, badge_y + r, r, -math.pi / 2, 0)
        cr.arc(badge_x + badge_w - r, badge_y + badge_h - r, r, 0, math.pi / 2)
        cr.arc(badge_x + r, badge_y + badge_h - r, r, math.pi / 2, math.pi)
        cr.arc(badge_x + r, badge_y + r, r, math.pi, 3 * math.pi / 2)
        cr.close_path()
        cr.stroke_preserve()
        cr.set_source_rgba(0.06, 0.04, 0.12, 0.82)
        cr.fill()

        cr.select_font_face("Fira Sans Compressed", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
        cr.set_font_size(42)
        ext = cr.text_extents("VI")
        vi_grad = cairo.LinearGradient(badge_x, badge_y + 12, badge_x + badge_w, badge_y + badge_h - 12)
        vi_grad.add_color_stop_rgb(0.0, 1.0, 1.0, 1.0)
        vi_grad.add_color_stop_rgb(0.55, 1.0, 0.72, 0.88)
        vi_grad.add_color_stop_rgb(1.0, 0.56, 0.95, 1.0)
        cr.set_source(vi_grad)
        cr.move_to(badge_x + (badge_w - ext.width) / 2 - ext.x_bearing, badge_y + (badge_h + ext.height) / 2)
        cr.show_text("VI")
        cr.restore()

        # Hero Title Typography
        tx = 118
        cr.select_font_face("Fira Sans Compressed", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
        cr.set_font_size(30)
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.58)
        cr.move_to(tx + 1.5, 58.5)
        cr.show_text("LEONIDA CUSTOM RADIO")

        title_grad = cairo.LinearGradient(tx, 34, tx + 340, 62)
        title_grad.add_color_stop_rgb(0.0, 1.0, 1.0, 1.0)
        title_grad.add_color_stop_rgb(0.65, 1.0, 0.85, 0.94)
        title_grad.add_color_stop_rgb(1.0, 0.62, 0.95, 1.0)
        cr.set_source(title_grad)
        cr.move_to(tx, 57)
        cr.show_text("LEONIDA CUSTOM RADIO")

        cr.select_font_face("Adwaita Sans", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
        cr.set_font_size(12)
        cr.set_source_rgba(0.55, 0.94, 1.0, 0.95)
        cr.move_to(tx, 80)
        cr.show_text(f"NAVIDROME BRIDGE  •  ADAT AUDIO ENGINE  •  {self.subtitle_right}")

        cr.set_font_size(11)
        cr.set_source_rgba(1.0, 0.82, 0.92, 0.90)
        cr.move_to(tx, 99)
        cr.show_text("Pick your game, choose station(s) to replace, & link your music.")


class LeonidaInstallerApp(Adw.Application):
    def __init__(self, args: argparse.Namespace) -> None:
        super().__init__(
            application_id="dev.sylveona.LeonidaCustomRadioSetup",
            flags=Gio.ApplicationFlags.NON_UNIQUE,
        )
        self.args = args
        self.pkg_dir = Path(args.pkg_dir).resolve()
        self.env_file = Path(os.path.expanduser(args.env_file)).resolve()
        self.radio_dir = Path(os.path.expanduser(args.radio_dir)).resolve()
        self.larp_home = Path(os.path.expanduser(args.larp_home)).resolve()

        self.win: Adw.ApplicationWindow | None = None
        self.stack: Gtk.Stack | None = None
        self.step_buttons: list[Gtk.Button] = []
        self.current_step = 0

        # Wizard state
        self.game_candidates = discover_game_candidates(self.env_file, self.larp_home, args.game or "")
        self.selected_game = self.game_candidates[0] if self.game_candidates else ""
        self.targets = discover_targets(self.pkg_dir, args.target or "")
        self.selected_target = self.targets[0][0] if self.targets else ""
        self.selected_variant = self.targets[0][1] if self.targets else "v1.2.6"
        self.keep_shaders = True

        self.catalog, self.current_station_ids = load_station_catalog(self.pkg_dir, self.radio_dir, self.larp_home)
        self.selected_stations: set[str] = set()
        self.override_all = args.station in ("*", "all")
        self.custom_hex_ids: list[str] = []
        self._init_station_selection(args.station or "")

        self.music_mode = "keep"  # keep | navidrome | import
        self.nd_url = args.navidrome or read_env_var(self.radio_dir / "navidrome.toml", "url")
        self.nd_user = args.navidrome_user or read_env_var(self.radio_dir / "navidrome.toml", "user")
        self.nd_pass = args.navidrome_password or ""
        self.nd_insecure = bool(args.insecure)
        self.nd_playlists = load_library_playlists(self.radio_dir)
        self.selected_playlist = "__dynamic__"

        self.import_path = args.import_path or ""
        self.import_normalize = True
        self.import_shuffle = True

        # Dynamic UI widget refs
        self.game_entry: Gtk.Entry | None = None
        self.game_card_buttons: dict[str, Gtk.Button] = {}
        self.target_card_buttons: dict[str, Gtk.Button] = {}
        self.target_list_box: Gtk.Box | None = None
        self.keep_shaders_switch: Gtk.Switch | None = None
        self.station_grid: Gtk.FlowBox | None = None
        self.station_tiles: dict[str, Gtk.Button] = {}
        self.all_switch: Gtk.Switch | None = None
        self.hex_entry: Gtk.Entry | None = None
        self.station_selection_banner: Gtk.Label | None = None
        self.live_scan_label: Gtk.Label | None = None

        self.music_mode_cards: dict[str, Gtk.Button] = {}
        self.music_detail_stack: Gtk.Stack | None = None
        self.nd_url_entry: Gtk.Entry | None = None
        self.nd_user_entry: Gtk.Entry | None = None
        self.nd_pass_entry: Gtk.PasswordEntry | None = None
        self.nd_insecure_switch: Gtk.Switch | None = None
        self.nd_status_label: Gtk.Label | None = None
        self.nd_playlist_dropdown: Gtk.DropDown | None = None
        self.import_entry: Gtk.Entry | None = None
        self.norm_switch: Gtk.Switch | None = None
        self.shuffle_switch: Gtk.Switch | None = None

        self.review_label: Gtk.Label | None = None
        self.progress_bar: Gtk.ProgressBar | None = None
        self.console_buf: Gtk.TextBuffer | None = None
        self.install_btn: Gtk.Button | None = None
        self.launch_btn: Gtk.Button | None = None
        self.controls_box: Gtk.Box | None = None
        self.back_btn: Gtk.Button | None = None
        self.next_btn: Gtk.Button | None = None
        self.installing = False
        self.pulse_timer_id = 0

    def _init_station_selection(self, spec: str) -> None:
        if spec:
            for tok in re.split(r"[,|]+", spec):
                low = tok.strip().lower()
                if not low or low in ("*", "all"):
                    continue
                if re.fullmatch(r"(?:0x)?[0-9a-fA-F]{1,8}", tok.strip()):
                    norm = f"0x{int(tok.strip(), 16):08x}"
                    if norm not in self.custom_hex_ids:
                        self.custom_hex_ids.append(norm)
                    continue
                for p in self.catalog:
                    if p.name.lower() == low or low in p.name.lower():
                        self.selected_stations.add(p.key)
                        break
        else:
            for p in self.catalog:
                if p.adat_ids and (set(p.adat_ids) & self.current_station_ids):
                    self.selected_stations.add(p.key)
            if not self.selected_stations and not self.override_all:
                for p in self.catalog:
                    if p.name.lower() == "radio on-u":
                        self.selected_stations.add(p.key)
                        break

    def do_activate(self) -> None:
        Adw.StyleManager.get_default().set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        provider = Gtk.CssProvider()
        provider.connect("parsing-error", lambda _p, _sec, err: print(f"CSS warning: {err}", file=sys.stderr))
        provider.load_from_string(VICE_CSS)
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_USER,
        )

        self.win = Adw.ApplicationWindow(application=self)
        self.win.set_title("Leonida Custom Radio — Setup")
        self.win.set_default_size(980, 740)
        self.win.set_size_request(820, 620)
        self.win.add_css_class("leonida-root")

        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        header.add_css_class("leonida-header")
        htitle = Gtk.Label(label="LEONIDA CUSTOM RADIO  •  VICE AUDIO ENGINE")
        htitle.add_css_class("leonida-win-title")
        header.set_title_widget(htitle)
        toolbar.add_top_bar(header)

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)

        hero = ViceHeroBanner()
        outer.append(hero)

        # Stepper strip
        step_bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        step_bar.add_css_class("step-bar")
        step_bar.set_halign(Gtk.Align.FILL)
        step_names = [
            "01  GAME & LARP",
            "02  STATION TUNER",
            "03  MUSIC SOURCE",
            "04  INSTALL",
        ]
        for idx, title in enumerate(step_names):
            btn = Gtk.Button(label=title)
            btn.add_css_class("step-pill")
            btn.connect("clicked", lambda _b, i=idx: self.go_step(i))
            step_bar.append(btn)
            self.step_buttons.append(btn)
        outer.append(step_bar)

        # Main Page Stack
        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.SLIDE_LEFT_RIGHT)
        self.stack.set_transition_duration(220)
        self.stack.set_vexpand(True)

        self.stack.add_named(self._build_page_game_and_larp(), "step0")
        self.stack.add_named(self._build_page_stations(), "step1")
        self.stack.add_named(self._build_page_music(), "step2")
        self.stack.add_named(self._build_page_install(), "step3")
        outer.append(self.stack)

        # Footer Navigation Bar
        footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        footer.add_css_class("footer-bar")

        self.back_btn = Gtk.Button(label="←  Back")
        self.back_btn.add_css_class("vice-btn")
        self.back_btn.connect("clicked", lambda _b: self.go_step(self.current_step - 1))
        footer.append(self.back_btn)

        spacer = Gtk.Box()
        spacer.set_hexpand(True)
        footer.append(spacer)

        cancel_btn = Gtk.Button(label="Close")
        cancel_btn.add_css_class("vice-btn")
        cancel_btn.connect("clicked", lambda _b: self.win.close())
        footer.append(cancel_btn)

        self.next_btn = Gtk.Button(label="Next Step  →")
        self.next_btn.add_css_class("vice-primary")
        self.next_btn.connect("clicked", self._on_next_clicked)
        footer.append(self.next_btn)

        outer.append(footer)
        toolbar.set_content(outer)
        self.win.set_content(toolbar)

        self.go_step(0)
        self.win.present()

    # ------------------------------------------------------------------ Page 1
    def _build_page_game_and_larp(self) -> Gtk.Widget:
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        box.set_margin_top(16)
        box.set_margin_bottom(16)
        box.set_margin_start(22)
        box.set_margin_end(22)

        # Game Location Card
        gcard = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        gcard.add_css_class("vice-card")
        ghead = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        glbl = Gtk.Label(label="GAME EXECUTABLE LOCATION (game_scarlett_master.exe)")
        glbl.add_css_class("vice-section-title")
        glbl.set_halign(Gtk.Align.START)
        glbl.set_hexpand(True)
        ghead.append(glbl)
        gpill = Gtk.Label(label="SAVED TO LARP_GAME_EXE")
        gpill.add_css_class("pill-ready")
        ghead.append(gpill)
        gcard.append(ghead)

        gsub = Gtk.Label(label="Choose your game install so ./linux/run.sh knows where to launch automatically:")
        gsub.add_css_class("vice-subtitle")
        gsub.set_halign(Gtk.Align.START)
        gcard.append(gsub)

        for gpath in self.game_candidates[:3]:
            cbtn = Gtk.Button()
            cbtn.add_css_class("select-card")
            if gpath == self.selected_game:
                cbtn.add_css_class("selected")
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            info_col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            info_col.set_hexpand(True)
            t1 = Gtk.Label(label=Path(gpath).parent.name + "/" + Path(gpath).name)
            t1.set_halign(Gtk.Align.START)
            t1.set_ellipsize(Pango.EllipsizeMode.MIDDLE)
            t2 = Gtk.Label(label=gpath)
            t2.add_css_class("mono-dim")
            t2.set_halign(Gtk.Align.START)
            t2.set_ellipsize(Pango.EllipsizeMode.START)
            info_col.append(t1)
            info_col.append(t2)
            row.append(info_col)
            badge = Gtk.Label(label="DETECTED")
            badge.add_css_class("pill-ready")
            row.append(badge)
            cbtn.set_child(row)
            cbtn.connect("clicked", lambda _b, gp=gpath: self._select_game(gp))
            gcard.append(cbtn)
            self.game_card_buttons[gpath] = cbtn

        grow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.game_entry = Gtk.Entry()
        self.game_entry.add_css_class("vice-entry")
        self.game_entry.set_hexpand(True)
        self.game_entry.set_placeholder_text("/path/to/game_scarlett_master.exe (or leave empty to pass manually to run.sh)")
        self.game_entry.set_text(self.selected_game)
        self.game_entry.connect("changed", self._on_game_entry_changed)
        grow.append(self.game_entry)

        b_exe = Gtk.Button(label="Browse .exe")
        b_exe.add_css_class("vice-btn")
        b_exe.connect("clicked", lambda _b: self._pick_game_file())
        grow.append(b_exe)

        b_dir = Gtk.Button(label="Browse Folder")
        b_dir.add_css_class("vice-btn")
        b_dir.connect("clicked", lambda _b: self._pick_game_dir())
        grow.append(b_dir)
        gcard.append(grow)
        box.append(gcard)

        # Larp / larp-amd Target Card
        lcard = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        lcard.add_css_class("vice-card")
        lhead = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        llbl = Gtk.Label(label="LARP RUNNER FOLDER (Larp v1.2.6+ or larp-amd)")
        llbl.add_css_class("vice-section-title")
        llbl.set_halign(Gtk.Align.START)
        llbl.set_hexpand(True)
        lhead.append(llbl)
        lpill = Gtk.Label(label="SUPPORTS BOTH v1.2.6 & LARP-AMD")
        lpill.add_css_class("pill-pink")
        lhead.append(lpill)
        lcard.append(lhead)

        self.target_list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        lcard.append(self.target_list_box)
        self._render_target_cards()

        browse_target_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        bt_btn = Gtk.Button(label="Browse Another Larp Folder...")
        bt_btn.add_css_class("vice-btn")
        bt_btn.connect("clicked", lambda _b: self._pick_target_dir())
        browse_target_row.append(bt_btn)

        sp = Gtk.Box()
        sp.set_hexpand(True)
        browse_target_row.append(sp)

        sh_lbl = Gtk.Label(label="Preserve v1.2.6 compiled shader-replace cache:")
        sh_lbl.add_css_class("vice-subtitle")
        browse_target_row.append(sh_lbl)

        self.keep_shaders_switch = Gtk.Switch()
        self.keep_shaders_switch.add_css_class("vice-switch")
        self.keep_shaders_switch.set_active(True)
        self.keep_shaders_switch.set_valign(Gtk.Align.CENTER)
        self.keep_shaders_switch.connect("notify::active", self._on_keep_shaders_toggled)
        browse_target_row.append(self.keep_shaders_switch)
        lcard.append(browse_target_row)

        box.append(lcard)
        scroll.set_child(box)
        return scroll

    def _render_target_cards(self) -> None:
        if self.target_list_box is None:
            return
        while child := self.target_list_box.get_first_child():
            self.target_list_box.remove(child)
        self.target_card_buttons.clear()

        if not self.targets:
            lbl = Gtk.Label(label="No Larp installations auto-detected — click 'Browse Another Larp Folder...' below.")
            lbl.add_css_class("vice-subtitle")
            lbl.set_halign(Gtk.Align.START)
            self.target_list_box.append(lbl)
            return

        for path, variant, label, is_running in self.targets:
            btn = Gtk.Button()
            btn.add_css_class("select-card")
            if path == self.selected_target:
                btn.add_css_class("selected")
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            col.set_hexpand(True)
            name_lbl = Gtk.Label(label=f"{Path(path).name}  —  {label}")
            name_lbl.set_halign(Gtk.Align.START)
            path_lbl = Gtk.Label(label=path)
            path_lbl.add_css_class("mono-dim")
            path_lbl.set_halign(Gtk.Align.START)
            col.append(name_lbl)
            col.append(path_lbl)
            row.append(col)

            if is_running:
                run_pill = Gtk.Label(label="GAME RUNNING (CLOSE FIRST)")
                run_pill.add_css_class("pill-warn")
                row.append(run_pill)

            v_pill = Gtk.Label(label=variant.upper())
            v_pill.add_css_class("pill-ready" if variant == "v1.2.6" else "pill-gold")
            row.append(v_pill)

            btn.set_child(row)
            btn.connect("clicked", lambda _b, p=path, v=variant: self._select_target(p, v))
            self.target_list_box.append(btn)
            self.target_card_buttons[path] = btn

    # ------------------------------------------------------------------ Page 2
    def _build_page_stations(self) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_margin_top(14)
        box.set_margin_bottom(10)
        box.set_margin_start(22)
        box.set_margin_end(22)

        # Top control deck
        top_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        top_card.add_css_class("vice-card")

        top_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        tcol = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        tcol.set_hexpand(True)
        h1 = Gtk.Label(label="SELECT WHICH RADIO STATION(S) TO REPLACE")
        h1.add_css_class("vice-section-title")
        h1.set_halign(Gtk.Align.START)
        h2 = Gtk.Label(label="Click station cards below, toggle Override ALL (*), or enter custom ADAT hex IDs.")
        h2.add_css_class("vice-subtitle")
        h2.set_halign(Gtk.Align.START)
        tcol.append(h1)
        tcol.append(h2)
        top_row.append(tcol)

        all_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        all_lbl = Gtk.Label(label="Override ALL Stations (*)")
        all_lbl.add_css_class("pill-gold")
        all_box.append(all_lbl)
        self.all_switch = Gtk.Switch()
        self.all_switch.add_css_class("vice-switch")
        self.all_switch.set_active(self.override_all)
        self.all_switch.set_valign(Gtk.Align.CENTER)
        self.all_switch.connect("notify::active", self._on_all_switch_toggled)
        all_box.append(self.all_switch)
        top_row.append(all_box)
        top_card.append(top_row)

        hex_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.hex_entry = Gtk.Entry()
        self.hex_entry.add_css_class("vice-entry")
        self.hex_entry.set_hexpand(True)
        self.hex_entry.set_placeholder_text("Add custom ADAT hex ID (e.g. 0x92cfae9e, 0xa870baa9)...")
        if self.custom_hex_ids:
            self.hex_entry.set_text(", ".join(self.custom_hex_ids))
        hex_row.append(self.hex_entry)

        add_hex_btn = Gtk.Button(label="Apply Hex IDs")
        add_hex_btn.add_css_class("vice-btn")
        add_hex_btn.connect("clicked", lambda _b: self._apply_custom_hex_entry())
        hex_row.append(add_hex_btn)

        scan_btn = Gtk.Button(label="Rescan play.log IDs")
        scan_btn.add_css_class("vice-cyan")
        scan_btn.connect("clicked", lambda _b: self._rescan_play_log())
        hex_row.append(scan_btn)
        top_card.append(hex_row)

        self.station_selection_banner = Gtk.Label()
        self.station_selection_banner.set_halign(Gtk.Align.START)
        self.station_selection_banner.set_wrap(True)
        top_card.append(self.station_selection_banner)
        box.append(top_card)

        # Scrollable 3-column station tile grid
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_vexpand(True)

        self.station_grid = Gtk.FlowBox()
        self.station_grid.set_selection_mode(Gtk.SelectionMode.NONE)
        self.station_grid.set_max_children_per_line(3)
        self.station_grid.set_min_children_per_line(2)
        self.station_grid.set_column_spacing(10)
        self.station_grid.set_row_spacing(10)
        self.station_grid.set_homogeneous(True)
        self._render_station_tiles()

        scroll.set_child(self.station_grid)
        box.append(scroll)

        self.live_scan_label = Gtk.Label()
        self.live_scan_label.add_css_class("mono-dim")
        self.live_scan_label.set_halign(Gtk.Align.START)
        self._update_station_banner()
        box.append(self.live_scan_label)

        return box

    def _render_station_tiles(self) -> None:
        if self.station_grid is None:
            return
        while child := self.station_grid.get_first_child():
            self.station_grid.remove(child)
        self.station_tiles.clear()

        for preset in self.catalog:
            btn = Gtk.Button()
            btn.add_css_class("station-tile")
            if preset.key in self.selected_stations:
                btn.add_css_class("selected")

            inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5)
            top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            name_lbl = Gtk.Label(label=preset.name.upper())
            name_lbl.set_halign(Gtk.Align.START)
            name_lbl.set_hexpand(True)
            name_lbl.set_ellipsize(Pango.EllipsizeMode.END)
            top.append(name_lbl)

            if preset.from_log:
                pill = Gtk.Label(label=f"LOG • {preset.blocks} BLK")
                pill.add_css_class("pill-gold")
            elif preset.adat_ids:
                pill = Gtk.Label(label="VERIFIED READY")
                pill.add_css_class("pill-ready")
            else:
                pill = Gtk.Label(label="NEEDS ID")
                pill.add_css_class("pill-muted")
            top.append(pill)
            inner.append(top)

            id_str = format_adat_summary(preset.adat_ids)
            id_lbl = Gtk.Label(label=id_str)
            id_lbl.add_css_class("mono-hex" if preset.adat_ids else "mono-dim")
            id_lbl.set_halign(Gtk.Align.START)
            id_lbl.set_ellipsize(Pango.EllipsizeMode.END)
            inner.append(id_lbl)

            btn.set_child(inner)
            btn.connect("clicked", lambda _b, k=preset.key: self._toggle_station(k))
            self.station_grid.append(btn)
            self.station_tiles[preset.key] = btn

    # ------------------------------------------------------------------ Page 3
    def _build_page_music(self) -> Gtk.Widget:
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        box.set_margin_top(16)
        box.set_margin_bottom(16)
        box.set_margin_start(22)
        box.set_margin_end(22)

        mode_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        mode_row.set_homogeneous(True)
        modes = [
            ("keep", "KEEP / CONFIG LATER", "Preserve existing tracks, album art, or Navidrome login"),
            ("navidrome", "NAVIDROME / SYMFONIUM", "Live OpenSubsonic streaming, album art & cache bridge"),
            ("import", "LOCAL MUSIC FOLDER", "Import .mp3/.flac/.opus/.m3u + embedded album art"),
        ]
        for mkey, mtitle, msub in modes:
            btn = Gtk.Button()
            btn.add_css_class("select-card")
            if mkey == self.music_mode:
                btn.add_css_class("selected")
            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            t = Gtk.Label(label=mtitle)
            t.set_halign(Gtk.Align.START)
            s = Gtk.Label(label=msub)
            s.add_css_class("vice-subtitle")
            s.set_halign(Gtk.Align.START)
            s.set_wrap(True)
            col.append(t)
            col.append(s)
            btn.set_child(col)
            btn.connect("clicked", lambda _b, k=mkey: self._select_music_mode(k))
            mode_row.append(btn)
            self.music_mode_cards[mkey] = btn
        box.append(mode_row)

        self.music_detail_stack = Gtk.Stack()
        self.music_detail_stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)

        # Keep panel
        kcard = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        kcard.add_css_class("vice-card")
        kt = Gtk.Label(label="EXISTING MUSIC SETUP")
        kt.add_css_class("vice-section-title")
        kt.set_halign(Gtk.Align.START)
        kcard.append(kt)
        status_lines = []
        if (self.radio_dir / "navidrome.toml").is_file():
            url = read_env_var(self.radio_dir / "navidrome.toml", "url")
            status_lines.append(f"• Configured Navidrome server found: {url or 'navidrome.toml'}")
        s1_dir = self.radio_dir / "station_1"
        if s1_dir.is_dir():
            tracks = [f for f in s1_dir.iterdir() if f.is_file() and f.suffix.lower() in (".opus", ".wav")]
            if tracks:
                status_lines.append(f"• Local station tracks found: {len(tracks)} audio file(s) in station_1/")
        if not status_lines:
            status_lines.append("• Nothing configured yet — you can import music or connect Navidrome anytime later.")
        kl = Gtk.Label(label="\n".join(status_lines))
        kl.add_css_class("vice-subtitle")
        kl.set_halign(Gtk.Align.START)
        kl.set_wrap(True)
        kcard.append(kl)
        self.music_detail_stack.add_named(kcard, "keep")

        # Navidrome panel
        ncard = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        ncard.add_css_class("vice-card")
        nt = Gtk.Label(label="NAVIDROME / OPENSUBSONIC SERVER")
        nt.add_css_class("vice-section-title")
        nt.set_halign(Gtk.Align.START)
        ncard.append(nt)

        self.nd_url_entry = Gtk.Entry()
        self.nd_url_entry.add_css_class("vice-entry")
        self.nd_url_entry.set_placeholder_text("Server URL (e.g. https://music.example.com or http://127.0.0.1:4533)")
        self.nd_url_entry.set_text(self.nd_url)
        ncard.append(self.nd_url_entry)

        creds_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.nd_user_entry = Gtk.Entry()
        self.nd_user_entry.add_css_class("vice-entry")
        self.nd_user_entry.set_hexpand(True)
        self.nd_user_entry.set_placeholder_text("Username")
        self.nd_user_entry.set_text(self.nd_user)
        creds_row.append(self.nd_user_entry)

        self.nd_pass_entry = Gtk.PasswordEntry()
        self.nd_pass_entry.add_css_class("vice-entry")
        self.nd_pass_entry.set_hexpand(True)
        self.nd_pass_entry.set_show_peek_icon(True)
        self.nd_pass_entry.set_property("placeholder-text", "Password (stored only as salted MD5)")
        if self.nd_pass:
            self.nd_pass_entry.set_text(self.nd_pass)
        creds_row.append(self.nd_pass_entry)
        ncard.append(creds_row)

        opt_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        tls_lbl = Gtk.Label(label="Allow self-signed TLS certificate (--insecure)")
        tls_lbl.add_css_class("vice-subtitle")
        opt_row.append(tls_lbl)
        self.nd_insecure_switch = Gtk.Switch()
        self.nd_insecure_switch.add_css_class("vice-switch")
        self.nd_insecure_switch.set_active(self.nd_insecure)
        self.nd_insecure_switch.set_valign(Gtk.Align.CENTER)
        opt_row.append(self.nd_insecure_switch)

        sp = Gtk.Box()
        sp.set_hexpand(True)
        opt_row.append(sp)

        test_btn = Gtk.Button(label="Connect & Fetch Playlists")
        test_btn.add_css_class("vice-cyan")
        test_btn.connect("clicked", lambda _b: self._test_navidrome())
        opt_row.append(test_btn)
        ncard.append(opt_row)

        self.nd_status_label = Gtk.Label(label="Tip: Even without binding one below, press F3 / Shift+F7 in-game to browse all Navidrome playlists live.")
        self.nd_status_label.add_css_class("mono-dim")
        self.nd_status_label.set_halign(Gtk.Align.START)
        self.nd_status_label.set_wrap(True)
        ncard.append(self.nd_status_label)

        pl_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        pl_lbl = Gtk.Label(label="Default playlist on custom_1:")
        pl_lbl.add_css_class("vice-subtitle")
        pl_row.append(pl_lbl)
        self.nd_playlist_dropdown = Gtk.DropDown()
        self.nd_playlist_dropdown.set_hexpand(True)
        self._refresh_playlist_dropdown()
        pl_row.append(self.nd_playlist_dropdown)
        ncard.append(pl_row)
        self.music_detail_stack.add_named(ncard, "navidrome")

        # Import Local Folder panel
        icard = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        icard.add_css_class("vice-card")
        it = Gtk.Label(label="IMPORT LOCAL MUSIC FOLDER")
        it.add_css_class("vice-section-title")
        it.set_halign(Gtk.Align.START)
        icard.append(it)

        irow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.import_entry = Gtk.Entry()
        self.import_entry.add_css_class("vice-entry")
        self.import_entry.set_hexpand(True)
        self.import_entry.set_placeholder_text("/home/user/Music/ViceMix (or .m3u/.m3u8 playlist)")
        self.import_entry.set_text(self.import_path)
        irow.append(self.import_entry)
        ibtn = Gtk.Button(label="Browse Music Folder...")
        ibtn.add_css_class("vice-btn")
        ibtn.connect("clicked", lambda _b: self._pick_import_dir())
        irow.append(ibtn)
        icard.append(irow)

        tog_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=16)
        nbox = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        nl = Gtk.Label(label="Normalize loudness (-14 LUFS)")
        nl.add_css_class("vice-subtitle")
        self.norm_switch = Gtk.Switch()
        self.norm_switch.add_css_class("vice-switch")
        self.norm_switch.set_active(True)
        nbox.append(nl)
        nbox.append(self.norm_switch)
        tog_row.append(nbox)

        sbox = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        sl = Gtk.Label(label="Shuffle track order")
        sl.add_css_class("vice-subtitle")
        self.shuffle_switch = Gtk.Switch()
        self.shuffle_switch.add_css_class("vice-switch")
        self.shuffle_switch.set_active(True)
        sbox.append(sl)
        sbox.append(self.shuffle_switch)
        tog_row.append(sbox)
        icard.append(tog_row)
        self.music_detail_stack.add_named(icard, "import")

        self.music_detail_stack.set_visible_child_name(self.music_mode)
        box.append(self.music_detail_stack)
        scroll.set_child(box)
        return scroll

    # ------------------------------------------------------------------ Page 4
    def _build_page_install(self) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.set_margin_top(16)
        box.set_margin_bottom(14)
        box.set_margin_start(22)
        box.set_margin_end(22)

        sum_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        sum_card.add_css_class("vice-card")
        st = Gtk.Label(label="DEPLOYMENT SUMMARY & LIVE INSTALL CONSOLE")
        st.add_css_class("vice-section-title")
        st.set_halign(Gtk.Align.START)
        sum_card.append(st)

        self.review_label = Gtk.Label()
        self.review_label.set_halign(Gtk.Align.START)
        self.review_label.set_wrap(True)
        sum_card.append(self.review_label)

        cta_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.install_btn = Gtk.Button(label="INSTALL LEONIDA CUSTOM RADIO")
        self.install_btn.add_css_class("vice-primary")
        self.install_btn.connect("clicked", lambda _b: self._start_install())
        cta_row.append(self.install_btn)

        self.launch_btn = Gtk.Button(label="Launch Game Now (./linux/run.sh)")
        self.launch_btn.add_css_class("vice-cyan")
        self.launch_btn.set_visible(False)
        self.launch_btn.connect("clicked", lambda _b: self._launch_game())
        cta_row.append(self.launch_btn)
        sum_card.append(cta_row)
        box.append(sum_card)

        self.progress_bar = Gtk.ProgressBar()
        self.progress_bar.add_css_class("vice-progress")
        self.progress_bar.set_fraction(0.0)
        box.append(self.progress_bar)

        scroll = Gtk.ScrolledWindow()
        scroll.set_vexpand(True)
        tv = Gtk.TextView()
        tv.add_css_class("console-box")
        tv.set_editable(False)
        tv.set_cursor_visible(False)
        tv.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.console_buf = tv.get_buffer()
        scroll.set_child(tv)
        box.append(scroll)

        self.controls_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.controls_box.add_css_class("vice-card")
        self.controls_box.set_visible(False)
        ct = Gtk.Label(label="IN-GAME CONTROLS:   F3 / Shift+F7 = Music Player   |   F4 = Now Playing HUD   |   F2 / Shift+F2 = Skip Track   |   Controller: View + D-Pad Down / LB / RB")
        ct.add_css_class("mono-hex")
        ct.set_wrap(True)
        ct.set_halign(Gtk.Align.START)
        self.controls_box.append(ct)
        box.append(self.controls_box)

        return box

    # ------------------------------------------------------------------ Actions & Helpers
    def go_step(self, idx: int) -> None:
        idx = max(0, min(3, idx))
        if idx == 3:
            self._sync_inputs_to_state()
            self._refresh_review()
        self.current_step = idx
        if self.stack:
            self.stack.set_visible_child_name(f"step{idx}")
        for i, btn in enumerate(self.step_buttons):
            btn.remove_css_class("active")
            btn.remove_css_class("done")
            if i == idx:
                btn.add_css_class("active")
            elif i < idx:
                btn.add_css_class("done")
        if self.back_btn:
            self.back_btn.set_sensitive(idx > 0 and not self.installing)
        if self.next_btn:
            self.next_btn.set_visible(idx < 3)
            self.next_btn.set_sensitive(not self.installing)

    def _on_next_clicked(self, _btn: Gtk.Button) -> None:
        self.go_step(self.current_step + 1)

    def _select_game(self, gpath: str) -> None:
        self.selected_game = gpath
        if self.game_entry:
            self.game_entry.set_text(gpath)
        for p, btn in self.game_card_buttons.items():
            if p == gpath:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")

    def _on_game_entry_changed(self, entry: Gtk.Entry) -> None:
        self.selected_game = entry.get_text().strip()
        for p, btn in self.game_card_buttons.items():
            if p == self.selected_game:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")

    def _select_target(self, path: str, variant: str) -> None:
        self.selected_target = path
        self.selected_variant = variant
        for p, btn in self.target_card_buttons.items():
            if p == path:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")

    def _on_keep_shaders_toggled(self, sw: Gtk.Switch, _pspec) -> None:
        self.keep_shaders = bool(sw.get_active())

    def _on_all_switch_toggled(self, sw: Gtk.Switch, _pspec) -> None:
        self.override_all = bool(sw.get_active())
        self._update_station_banner()

    def _toggle_station(self, key: str) -> None:
        if key in self.selected_stations:
            self.selected_stations.remove(key)
        else:
            self.selected_stations.add(key)
        btn = self.station_tiles.get(key)
        if btn:
            if key in self.selected_stations:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")
        self._update_station_banner()

    def _apply_custom_hex_entry(self) -> None:
        if not self.hex_entry:
            return
        raw = self.hex_entry.get_text().strip()
        tokens = [t.strip() for t in re.split(r"[,;\s]+", raw) if t.strip()]
        valid = []
        for t in tokens:
            if re.fullmatch(r"(?:0x)?[0-9a-fA-F]{1,8}", t):
                valid.append(f"0x{int(t, 16):08x}")
        self.custom_hex_ids = list(dict.fromkeys(valid))
        self.hex_entry.set_text(", ".join(self.custom_hex_ids))
        self._update_station_banner()

    def _rescan_play_log(self) -> None:
        self.catalog, self.current_station_ids = load_station_catalog(self.pkg_dir, self.radio_dir, self.larp_home)
        self._render_station_tiles()
        self._update_station_banner()

    def _compute_station_spec(self) -> tuple[str, str, bool]:
        """Return (cli_station_spec, human_summary, needs_scan_warning)."""
        ids: list[str] = []
        names: list[str] = []
        unmapped: list[str] = []

        for p in self.catalog:
            if p.key in self.selected_stations:
                names.append(p.name)
                if p.adat_ids:
                    ids.extend(p.adat_ids)
                else:
                    unmapped.append(p.name)
        for hx in self.custom_hex_ids:
            if hx not in ids:
                ids.append(hx)
            names.append(hx)

        ids = list(dict.fromkeys(ids))
        spec_parts: list[str] = []
        if self.override_all:
            spec_parts.append("*")
        spec_parts.extend(ids)
        if not spec_parts and unmapped:
            spec_parts.append(unmapped[0])

        spec = ",".join(spec_parts) if spec_parts else "Radio On-U"
        summary_items = list(dict.fromkeys(names))
        if self.override_all:
            summary_items.append("ALL Stereo Stations (*)")
        summary = ", ".join(summary_items) if summary_items else "Radio On-U (0xc8402a6b)"
        if ids:
            id_note = ", ".join(ids) if len(ids) <= 3 else f"{len(ids)} streams: {ids[0]}, …"
            summary = f"{summary}  [{id_note}]"
        needs_warn = bool(unmapped) and not ids and not self.override_all
        return spec, summary, needs_warn

    def _update_station_banner(self) -> None:
        if not self.station_selection_banner:
            return
        _spec, summary, needs_warn = self._compute_station_spec()
        if needs_warn:
            self.station_selection_banner.set_markup(
                f"<span foreground='#ffd166'><b>Selected station has no mapped ADAT ID yet:</b> {GLib.markup_escape_text(summary)} — switch ON 'Override ALL (*)' or paste a scanned 0x... hex ID.</span>"
            )
        else:
            self.station_selection_banner.set_markup(
                f"<span foreground='#8eeeff'><b>Replacing:</b> {GLib.markup_escape_text(summary)}</span>"
            )
        if self.live_scan_label:
            log_adats = scan_play_log_adats(self.larp_home / "play.log")
            high = [f"{aid} (blocks={blk})" for aid, blk in sorted(log_adats.items(), key=lambda kv: -kv[1]) if blk >= 10][:6]
            if high:
                self.live_scan_label.set_text(f"play.log streams detected: {', '.join(high)}")
            else:
                self.live_scan_label.set_text("No unmapped stereo ADAT streams in play.log yet — once running, switching stations logs every hex ID cleanly.")

    def _select_music_mode(self, mode: str) -> None:
        self.music_mode = mode
        for k, btn in self.music_mode_cards.items():
            if k == mode:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")
        if self.music_detail_stack:
            self.music_detail_stack.set_visible_child_name(mode)

    def _refresh_playlist_dropdown(self) -> None:
        if not self.nd_playlist_dropdown:
            return
        labels = ["Dynamic Mode — Choose any playlist live via F3 in-game"]
        self._pl_keys = ["__dynamic__"]
        for name, desc in self.nd_playlists:
            labels.append(f"{name}  ({desc})")
            self._pl_keys.append(name)
        model = Gtk.StringList.new(labels)
        self.nd_playlist_dropdown.set_model(model)
        self.nd_playlist_dropdown.set_selected(0)

    def _test_navidrome(self) -> None:
        if not (self.nd_url_entry and self.nd_user_entry and self.nd_pass_entry and self.nd_status_label):
            return
        url = self.nd_url_entry.get_text().strip()
        user = self.nd_user_entry.get_text().strip()
        pw = self.nd_pass_entry.get_text()
        insec = self.nd_insecure_switch.get_active() if self.nd_insecure_switch else False
        if not url or not user or not pw:
            self.nd_status_label.set_markup("<span foreground='#ff7a3d'>Enter Server URL, Username, and Password first.</span>")
            return
        self.nd_status_label.set_markup("<span foreground='#8eeeff'>Connecting & syncing Navidrome playlists...</span>")

        def worker() -> None:
            tool = self.pkg_dir / "payload" / "tools" / "custom-radio.sh"
            cmd = [str(tool), "--root", str(self.radio_dir), "--env-file", str(self.env_file), "navidrome", "setup", url, "--user", user, "--no-enable"]
            if insec:
                cmd.append("--insecure")
            env = dict(os.environ)
            env["CUSTOM_RADIO_NAVIDROME_PASSWORD"] = pw
            proc = subprocess.run(cmd, env=env, capture_output=True, text=True)
            pls = load_library_playlists(self.radio_dir) if proc.returncode == 0 else []

            def finish() -> bool:
                if proc.returncode == 0:
                    self.nd_playlists = pls
                    self._refresh_playlist_dropdown()
                    self.nd_status_label.set_markup(
                        f"<span foreground='#7df2ff'>Connected cleanly! Synced {len(pls)} playlist/album group(s).</span>"
                    )
                else:
                    msg = (proc.stderr or proc.stdout or "connection failed").strip().splitlines()[-1]
                    self.nd_status_label.set_markup(
                        f"<span foreground='#ff7a7a'>Connection failed: {GLib.markup_escape_text(msg)}</span>"
                    )
                return False

            GLib.idle_add(finish)

        threading.Thread(target=worker, daemon=True).start()

    def _pick_game_file(self) -> None:
        from gi.repository import Gio
        dlg = Gtk.FileDialog(title="Select game_scarlett_master.exe")
        if self.selected_game and os.path.exists(self.selected_game):
            dlg.set_initial_file(Gio.File.new_for_path(self.selected_game))
        filt = Gtk.FileFilter()
        filt.set_name("Game executable (*.exe)")
        filt.add_pattern("*.exe")
        filters = Gio.ListStore.new(Gtk.FileFilter)
        filters.append(filt)
        dlg.set_filters(filters)
        dlg.open(self.win, None, self._on_game_file_done)

    def _on_game_file_done(self, dlg: Gtk.FileDialog, res) -> None:
        try:
            f = dlg.open_finish(res)
            if f and f.get_path():
                resolved = resolve_game_exe(f.get_path())
                self._select_game(resolved or f.get_path())
        except GLib.Error:
            pass

    def _pick_game_dir(self) -> None:
        from gi.repository import Gio
        dlg = Gtk.FileDialog(title="Select Folder Containing game_scarlett_master.exe")
        if self.selected_game and os.path.isdir(os.path.dirname(self.selected_game)):
            dlg.set_initial_folder(Gio.File.new_for_path(os.path.dirname(self.selected_game)))
        dlg.select_folder(self.win, None, self._on_game_dir_done)

    def _on_game_dir_done(self, dlg: Gtk.FileDialog, res) -> None:
        try:
            f = dlg.select_folder_finish(res)
            if f and f.get_path():
                resolved = resolve_game_exe(f.get_path())
                if resolved:
                    self._select_game(resolved)
                elif self.game_entry:
                    self.game_entry.set_text(f.get_path())
        except GLib.Error:
            pass

    def _pick_target_dir(self) -> None:
        dlg = Gtk.FileDialog(title="Select Larp / larp-amd Folder")
        dlg.select_folder(self.win, None, self._on_target_dir_done)

    def _on_target_dir_done(self, dlg: Gtk.FileDialog, res) -> None:
        try:
            f = dlg.select_folder_finish(res)
            if f and f.get_path():
                chosen = f.get_path()
                discovered = discover_targets(self.pkg_dir, chosen)
                for p, v, lbl, run in discovered:
                    if p == str(Path(chosen).resolve()):
                        if all(x[0] != p for x in self.targets):
                            self.targets.insert(0, (p, v, lbl, run))
                        self._select_target(p, v)
                        self._render_target_cards()
                        return
                self._append_console(f"warn: '{chosen}' does not contain linux/run.sh\n")
        except GLib.Error:
            pass

    def _pick_import_dir(self) -> None:
        dlg = Gtk.FileDialog(title="Select Music Folder to Import")
        dlg.select_folder(self.win, None, self._on_import_dir_done)

    def _on_import_dir_done(self, dlg: Gtk.FileDialog, res) -> None:
        try:
            f = dlg.select_folder_finish(res)
            if f and f.get_path() and self.import_entry:
                self.import_entry.set_text(f.get_path())
        except GLib.Error:
            pass

    def _sync_inputs_to_state(self) -> None:
        if self.game_entry:
            raw = self.game_entry.get_text().strip()
            self.selected_game = resolve_game_exe(raw) or raw
        if self.keep_shaders_switch:
            self.keep_shaders = self.keep_shaders_switch.get_active()
        self._apply_custom_hex_entry()
        if self.nd_url_entry:
            self.nd_url = self.nd_url_entry.get_text().strip()
        if self.nd_user_entry:
            self.nd_user = self.nd_user_entry.get_text().strip()
        if self.nd_pass_entry:
            self.nd_pass = self.nd_pass_entry.get_text()
        if self.nd_insecure_switch:
            self.nd_insecure = self.nd_insecure_switch.get_active()
        if self.nd_playlist_dropdown and hasattr(self, "_pl_keys"):
            idx = self.nd_playlist_dropdown.get_selected()
            if 0 <= idx < len(self._pl_keys):
                self.selected_playlist = self._pl_keys[idx]
        if self.import_entry:
            self.import_path = self.import_entry.get_text().strip()
        if self.norm_switch:
            self.import_normalize = self.norm_switch.get_active()
        if self.shuffle_switch:
            self.import_shuffle = self.shuffle_switch.get_active()

    def _refresh_review(self) -> None:
        if not self.review_label:
            return
        _spec, station_summary, _ = self._compute_station_spec()
        shader_note = "Preserved (keeps GPU cache warm)" if (self.selected_variant == "v1.2.6" and self.keep_shaders) else "Update / Install packaged shaders"
        if self.music_mode == "navidrome" and self.nd_url:
            music_str = f"Navidrome ({self.nd_url})"
            if self.selected_playlist != "__dynamic__":
                music_str += f"  •  Playlist: {self.selected_playlist}"
        elif self.music_mode == "import" and self.import_path:
            music_str = f"Import local folder: {self.import_path}"
        else:
            music_str = "Keep existing music / configure later"

        lines = [
            f"<b>Target Runner:</b>  {GLib.markup_escape_text(self.selected_target or '(not selected)')}  ({self.selected_variant})",
            f"<b>Shader Cache:</b>  {shader_note}",
            f"<b>Game Path:</b>  {GLib.markup_escape_text(self.selected_game or 'Leave unset (pass on command line)')}",
            f"<b>Station(s):</b>  {GLib.markup_escape_text(station_summary)}",
            f"<b>Music Source:</b>  {GLib.markup_escape_text(music_str)}",
        ]
        self.review_label.set_markup("\n".join(lines))
        if self.install_btn:
            self.install_btn.set_sensitive(bool(self.selected_target) and not self.installing)

    def _append_console(self, text: str) -> None:
        if not self.console_buf:
            return
        end_iter = self.console_buf.get_end_iter()
        self.console_buf.insert(end_iter, text)

    def _start_install(self) -> None:
        self._sync_inputs_to_state()
        if not self.selected_target:
            self._append_console("error: please select a Larp / larp-amd folder on Step 01.\n")
            return
        if self.installing:
            return

        self.installing = True
        self.go_step(3)
        if self.console_buf:
            self.console_buf.set_text("")
        if self.controls_box:
            self.controls_box.set_visible(False)
        if self.launch_btn:
            self.launch_btn.set_visible(False)

        self.pulse_timer_id = GLib.timeout_add(90, self._pulse_bar)
        spec, _sum, _warn = self._compute_station_spec()

        cmd = [
            "bash",
            str(self.pkg_dir / "install.sh"),
            "--cli",
            "-y",
            "--target",
            self.selected_target,
            "--variant",
            self.selected_variant,
            "--station",
            spec,
            "--radio-dir",
            str(self.radio_dir),
            "--env-file",
            str(self.env_file),
        ]
        if self.selected_game:
            cmd.extend(["--game", self.selected_game])
        if self.keep_shaders:
            cmd.append("--keep-shaders")
        else:
            cmd.append("--force-shaders")

        env = dict(os.environ)
        if self.music_mode == "navidrome" and self.nd_url and self.nd_user:
            if self.nd_pass:
                cmd.extend(["--navidrome", self.nd_url, "--navidrome-user", self.nd_user])
                if self.nd_insecure:
                    cmd.append("--insecure")
                env["CUSTOM_RADIO_NAVIDROME_PASSWORD"] = self.nd_pass
        elif self.music_mode == "import" and self.import_path:
            cmd.extend(["--import", self.import_path])
            cmd.append("--normalize" if self.import_normalize else "--no-normalize")
            cmd.append("--shuffle" if self.import_shuffle else "--no-shuffle")

        def runner() -> None:
            proc = subprocess.Popen(
                cmd,
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                bufsize=1,
            )
            assert proc.stdout is not None
            for line in proc.stdout:
                GLib.idle_add(self._append_console, line)
            rc = proc.wait()

            # Optional Navidrome default playlist bind after install
            if rc == 0 and self.music_mode == "navidrome" and self.selected_playlist != "__dynamic__":
                tool = Path(self.selected_target) / "tools" / "custom-radio.sh"
                if tool.is_file():
                    GLib.idle_add(self._append_console, f"Binding Navidrome playlist '{self.selected_playlist}' -> custom_1...\n")
                    bp = subprocess.run(
                        [str(tool), "--root", str(self.radio_dir), "navidrome", "bind", self.selected_playlist, "--station", "custom_1", "--shuffle"],
                        capture_output=True,
                        text=True,
                    )
                    if bp.stdout:
                        GLib.idle_add(self._append_console, bp.stdout)
                    if bp.returncode != 0 and bp.stderr:
                        GLib.idle_add(self._append_console, bp.stderr)

            GLib.idle_add(self._finish_install, rc)

        threading.Thread(target=runner, daemon=True).start()

    def _pulse_bar(self) -> bool:
        if not self.installing:
            return False
        if self.progress_bar:
            self.progress_bar.pulse()
        return True

    def _finish_install(self, rc: int) -> bool:
        self.installing = False
        if self.pulse_timer_id:
            GLib.source_remove(self.pulse_timer_id)
            self.pulse_timer_id = 0
        if self.progress_bar:
            self.progress_bar.set_fraction(1.0 if rc == 0 else 0.0)
        if self.back_btn:
            self.back_btn.set_sensitive(True)
        if self.install_btn:
            self.install_btn.set_sensitive(True)
            if rc == 0:
                self.install_btn.set_label("RE-INSTALL / APPLY CHANGES")
        if rc == 0:
            self._append_console("\n✓ INSTALLATION COMPLETE — READY FOR LEONIDA!\n")
            if self.controls_box:
                self.controls_box.set_visible(True)
            if self.launch_btn:
                running = any(p == self.selected_target and r for p, _v, _l, r in self.targets)
                self.launch_btn.set_visible(True)
                self.launch_btn.set_sensitive(not running)
                if running:
                    self.launch_btn.set_label("Game Already Running — Relaunch to Activate")
        else:
            self._append_console(f"\n✗ Install exited with code {rc}\n")
        return False

    def _launch_game(self) -> None:
        if not self.selected_target:
            return
        run_sh = Path(self.selected_target) / "linux" / "run.sh"
        if not run_sh.is_file():
            return
        subprocess.Popen(["bash", str(run_sh)], cwd=self.selected_target, start_new_session=True)
        if self.win:
            self.win.close()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pkg-dir", required=True)
    parser.add_argument("--target", default="")
    parser.add_argument("--game", default="")
    parser.add_argument("--station", default="")
    parser.add_argument("--radio-dir", required=True)
    parser.add_argument("--env-file", required=True)
    parser.add_argument("--larp-home", required=True)
    parser.add_argument("--navidrome", default="")
    parser.add_argument("--navidrome-user", default="")
    parser.add_argument("--navidrome-password", default="")
    parser.add_argument("--insecure", action="store_true")
    parser.add_argument("--import-path", default="")
    args = parser.parse_args()

    app = LeonidaInstallerApp(args)
    return app.run([])


if __name__ == "__main__":
    raise SystemExit(main())
