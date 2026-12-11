#!/usr/bin/env bash
set -euo pipefail

# Leonida Custom Radio installer for Larp / larp-amd.
# Supports a native GUI popup wizard (Zenity -> KDialog -> Whiptail -> terminal)
# as well as full non-interactive CLI automation.

PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

TARGET_DIR=""
GAME_ARG=""
STATION_ARG=""
MODE="auto"          # auto | binary | source
VARIANT="auto"       # auto | v1.2.6 | larp-amd
BUILD_SOURCE=0
KEEP_SHADERS="auto"  # auto | 1 | 0
RADIO_DIR_ARG=""
ENV_FILE_ARG=""
NAVIDROME_URL=""
NAVIDROME_USER=""
NAVIDROME_PASS=""
NAVIDROME_INSECURE=0
IMPORT_PATH=""
IMPORT_NORMALIZE=1
IMPORT_SHUFFLE=1
UI_PREF="auto"       # auto | gui | cli
ASSUME_YES=0

SELECTED_GAME_EXE=""
SELECTED_VARIANT=""
SELECTED_ALL_STATIONS="0"
SELECTED_STATION_LABELS=""
SELECTED_STATION_IDS=""
SELECTED_MUSIC_SUMMARY="Existing config / configure later"

usage() {
  cat <<'EOF'
Leonida Custom Radio Installer

Run with no arguments to launch the interactive popup setup wizard:
  ./install.sh

Usage: ./install.sh [options] [target_larp_dir]

Options:
  --target <dir>            Path to your Larp / larp-amd folder
  --game <path>             Path to game_scarlett_master.exe or game folder (saved as LARP_GAME_EXE)
  --station <spec>          Station(s) to replace: station name (e.g. "Radio On-U"),
                            comma-separated hex ADAT IDs (e.g. "0xc8402a6b"), or "*" / "all"
  --mode <auto|binary|source>
                            Install prebuilt runtime (auto/binary) or patch source checkout (default: auto)
  --variant <auto|v1.2.6|larp-amd>
                            Prebuilt runtime variant to install (default: auto-detect target)
  --build                   When --mode source, run ./linux/build.sh after patching
  --keep-shaders            Preserve existing bin/shader-replace/ (auto-enabled on matching Larp v1.2.6)
  --force-shaders           Always replace bin/shader-replace/ with packaged shaders
  --radio-dir <dir>         Custom radio data folder (default: ~/.local/share/larp/custom_radio)
  --env-file <path>         Path to linux.env (default: ~/.config/larp/linux.env)
  --navidrome <url>         Configure Navidrome/OpenSubsonic URL during install
  --navidrome-user <user>   Navidrome username
  --navidrome-password <pw> Navidrome password (hashed to salted MD5, never stored plaintext)
  --insecure                Pass --insecure to Navidrome setup (self-signed TLS certs)
  --import <path>           Import a local music folder or .m3u playlist onto custom_1
  --normalize / --no-normalize  Enable/disable EBU R128 loudness norm on import
  --shuffle / --no-shuffle  Shuffle imported tracks or preserve track order
  --gui, --ui               Force graphical GTA VI setup UI (GTK4 / Zenity fallback)
  --cli, --no-ui            Disable graphical UI (terminal/CLI mode)
  -y, --yes                 Non-interactive defaults (replaces Radio On-U on detected target)
  -h, --help                Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGET_DIR="${2:-}"
      shift 2
      ;;
    --game)
      GAME_ARG="${2:-}"
      shift 2
      ;;
    --station)
      STATION_ARG="${2:-}"
      shift 2
      ;;
    --mode)
      MODE="${2:-auto}"
      shift 2
      ;;
    --variant)
      VARIANT="${2:-auto}"
      shift 2
      ;;
    --build)
      BUILD_SOURCE=1
      shift
      ;;
    --keep-shaders)
      KEEP_SHADERS="1"
      shift
      ;;
    --force-shaders)
      KEEP_SHADERS="0"
      shift
      ;;
    --radio-dir)
      RADIO_DIR_ARG="${2:-}"
      shift 2
      ;;
    --env-file|--run-conf)
      ENV_FILE_ARG="${2:-}"
      shift 2
      ;;
    --navidrome)
      NAVIDROME_URL="${2:-}"
      shift 2
      ;;
    --navidrome-user)
      NAVIDROME_USER="${2:-}"
      shift 2
      ;;
    --navidrome-password)
      NAVIDROME_PASS="${2:-}"
      shift 2
      ;;
    --insecure)
      NAVIDROME_INSECURE=1
      shift
      ;;
    --import)
      IMPORT_PATH="${2:-}"
      shift 2
      ;;
    --normalize)
      IMPORT_NORMALIZE=1
      shift
      ;;
    --no-normalize)
      IMPORT_NORMALIZE=0
      shift
      ;;
    --shuffle)
      IMPORT_SHUFFLE=1
      shift
      ;;
    --no-shuffle)
      IMPORT_SHUFFLE=0
      shift
      ;;
    --gui|--ui)
      UI_PREF="gui"
      shift
      ;;
    --cli|--no-ui)
      UI_PREF="cli"
      shift
      ;;
    -y|--yes)
      ASSUME_YES=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "error: unknown option '$1'" >&2
      exit 1
      ;;
    *)
      TARGET_DIR="$1"
      shift
      ;;
  esac
done

case "$MODE" in
  auto|binary|source) ;;
  *)
    echo "error: invalid --mode '$MODE' (expected auto, binary, or source)" >&2
    exit 1
    ;;
esac

case "$VARIANT" in
  auto|v1.2.6|larp-amd) ;;
  *)
    echo "error: invalid --variant '$VARIANT' (expected auto, v1.2.6, or larp-amd)" >&2
    exit 1
    ;;
esac

if ! command -v python3 >/dev/null 2>&1; then
  echo "error: python3 is required." >&2
  exit 1
fi

abspath() {
  python3 -c 'import os, sys; print(os.path.abspath(os.path.expanduser(sys.argv[1])))' "$1"
}

ENV_FILE="${ENV_FILE_ARG:-${LARP_LINUX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/larp/linux.env}}"
ENV_FILE="$(abspath "$ENV_FILE")"
LARP_HOME_DEFAULT="${LARP_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/larp}"
RADIO_DIR_DEFAULT="$LARP_HOME_DEFAULT/custom_radio"

# Read an env value safely without sourcing untrusted shell lines.
read_env_var() {
  local file="$1"
  local key="$2"
  python3 - "$file" "$key" <<'PYEOF'
import os, re, shlex, sys
path, key = sys.argv[1], sys.argv[2]
if not os.path.isfile(path):
    sys.exit(0)
pat = re.compile(rf"^\s*(?:export\s+)?{re.escape(key)}\s*=\s*(.+?)\s*$")
val = ""
with open(path, "r", encoding="utf-8", errors="replace") as fh:
    for line in fh:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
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
print(val)
PYEOF
}

upsert_env_var() {
  local file="$1"
  local key="$2"
  local value="$3"
  python3 - "$file" "$key" "$value" <<'PYEOF'
import os, re, sys
path, key, value = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
lines = []
if os.path.isfile(path):
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        lines = fh.read().splitlines()
escaped = value.replace("\\", "\\\\").replace('"', '\\"')
new_line = f'{key}="{escaped}"'
pat = re.compile(rf"^\s*(?:export\s+)?{re.escape(key)}=")
out = []
replaced = False
for line in lines:
    if pat.match(line):
        if not replaced:
            out.append(new_line)
            replaced = True
    else:
        out.append(line)
if not replaced:
    if out and out[-1] != "":
        out.append("")
    out.append(new_line)
with open(path, "w", encoding="utf-8") as fh:
    fh.write("\n".join(out) + "\n")
PYEOF
}

resolve_game_exe() {
  local candidate="${1:-}"
  [[ -n "$candidate" ]] || return 1
  candidate="$(abspath "$candidate")"
  if [[ -f "$candidate" ]]; then
    printf '%s\n' "$candidate"
    return 0
  fi
  if [[ -d "$candidate" ]]; then
    if [[ -f "$candidate/game_scarlett_master.exe" ]]; then
      printf '%s\n' "$candidate/game_scarlett_master.exe"
      return 0
    fi
    if [[ -f "$candidate/game/game_scarlett_master.exe" ]]; then
      printf '%s\n' "$candidate/game/game_scarlett_master.exe"
      return 0
    fi
  fi
  return 1
}

detect_existing_game_exe() {
  local cand=""
  if [[ -n "$GAME_ARG" ]]; then
    if cand="$(resolve_game_exe "$GAME_ARG")"; then
      printf '%s\n' "$cand"
      return 0
    fi
  fi
  local env_game=""
  env_game="$(read_env_var "$ENV_FILE" "LARP_GAME_EXE")"
  if [[ -n "$env_game" ]] && cand="$(resolve_game_exe "$env_game")"; then
    printf '%s\n' "$cand"
    return 0
  fi
  local play_log="$LARP_HOME_DEFAULT/play.log"
  local detected=""
  detected="$(python3 - "$play_log" <<'PYEOF'
import os, re, sys
log_path = sys.argv[1]
if os.path.isfile(log_path):
    with open(log_path, "r", encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    for m in re.findall(r'([A-Za-z]:[\\/][^"\r\n]+game_scarlett_master\.exe|/[^"\r\n]+game_scarlett_master\.exe)', text):
        p = m.replace("\\", "/")
        if len(p) >= 3 and p[1] == ":":
            p = p[2:]
        if os.path.isfile(p):
            print(os.path.abspath(p))
            sys.exit(0)
PYEOF
)"
  if [[ -n "$detected" && -f "$detected" ]]; then
    printf '%s\n' "$detected"
    return 0
  fi
  return 1
}

resolve_radio_dir() {
  if [[ -n "$RADIO_DIR_ARG" ]]; then
    abspath "$RADIO_DIR_ARG"
    return 0
  fi
  local env_rd=""
  env_rd="$(read_env_var "$ENV_FILE" "LARP_CUSTOM_RADIO_DIR")"
  if [[ -n "$env_rd" ]]; then
    abspath "$env_rd"
    return 0
  fi
  if [[ -n "${LARP_CUSTOM_RADIO_DIR:-}" ]]; then
    abspath "$LARP_CUSTOM_RADIO_DIR"
    return 0
  fi
  abspath "$RADIO_DIR_DEFAULT"
}

discover_larp_targets() {
  python3 - "$PKG_DIR" "${TARGET_DIR:-}" <<'PYEOF'
import os, sys
pkg_dir, explicit = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
roots = []
if explicit:
    roots.append(explicit)
roots.extend([
    os.path.join(pkg_dir, "..", "Larp"),
    os.path.join(pkg_dir, "..", "larp"),
    os.path.join(pkg_dir, "..", "larp-amd"),
    os.path.join(home, "Documents", "GTA", "Larp"),
    os.path.join(home, "Documents", "GTA", "larp"),
    os.path.join(home, "Documents", "GTA", "larp-amd"),
    os.path.join(home, "Larp"),
    os.path.join(home, "larp"),
    os.path.join(home, "larp-amd"),
])
gta_dir = os.path.join(home, "Documents", "GTA")
if os.path.isdir(gta_dir):
    for entry in sorted(os.listdir(gta_dir)):
        roots.append(os.path.join(gta_dir, entry))

seen = set()
for raw in roots:
    if not raw:
        continue
    p = os.path.abspath(os.path.expanduser(raw))
    if p in seen or not os.path.isdir(p):
        continue
    if not (os.path.isdir(os.path.join(p, "linux")) and (
        os.path.isfile(os.path.join(p, "bin", "larp.exe"))
        or os.path.isfile(os.path.join(p, "Cargo.toml"))
    )):
        continue
    seen.add(p)
    label = "source checkout" if os.path.isfile(os.path.join(p, "Cargo.toml")) else "release build"
    build_txt = os.path.join(p, "BUILD.txt")
    run_sh = os.path.join(p, "linux", "run.sh")
    if os.path.isfile(build_txt):
        with open(build_txt, "r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.strip()
                if line:
                    label = line[:64]
                    break
    elif os.path.isfile(run_sh):
        with open(run_sh, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        if "LARP_AMD_GLASS_PREPASS" in text:
            label = f"Larp v1.2.6+ ({label})"
        elif "LARP_FSR_PATH" in text or "larp-amd" in os.path.basename(p).lower():
            label = f"larp-amd ({label})"
    print(f"{p}\t{label}")
PYEOF
}

detect_target_variant() {
  local dir="$1"
  if [[ "$VARIANT" != "auto" ]]; then
    printf '%s\n' "$VARIANT"
    return 0
  fi
  if [[ -f "$dir/BUILD.txt" ]] && grep -qiE 'v1\.2\.[6-9]|v1\.[3-9]' "$dir/BUILD.txt"; then
    printf 'v1.2.6\n'
    return 0
  fi
  if [[ -f "$dir/linux/run.sh" ]] && grep -q 'LARP_AMD_GLASS_PREPASS' "$dir/linux/run.sh"; then
    printf 'v1.2.6\n'
    return 0
  fi
  if [[ -d "$dir/bin/fsr" ]]; then
    printf 'v1.2.6\n'
    return 0
  fi
  if [[ -f "$dir/linux/run.sh" ]] && grep -q 'LARP_FSR_PATH' "$dir/linux/run.sh"; then
    printf 'larp-amd\n'
    return 0
  fi
  if [[ -f "$PKG_DIR/payload/bin/v1.2.6/larp.exe" ]] && [[ ! -f "$dir/Cargo.toml" ]]; then
    printf 'v1.2.6\n'
    return 0
  fi
  printf 'larp-amd\n'
}

# ==============================================================================
# UI Backend (zenity -> kdialog -> whiptail -> tty -> none)
# ==============================================================================
UI_BACKEND="none"
detect_ui_backend() {
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    UI_BACKEND="none"
    return
  fi
  if [[ "$UI_PREF" == "auto" && -n "$TARGET_DIR" && -n "$STATION_ARG" ]]; then
    UI_BACKEND="none"
    return
  fi
  local has_display=0
  if [[ -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]]; then
    has_display=1
  fi
  if [[ "$UI_PREF" != "cli" && "$has_display" -eq 1 ]]; then
    if [[ -f "$PKG_DIR/payload/tools/installer-ui.py" ]] && python3 -c 'import gi; gi.require_version("Gtk","4.0"); gi.require_version("Adw","1")' >/dev/null 2>&1; then
      UI_BACKEND="gtk4"
      return
    fi
    if command -v zenity >/dev/null 2>&1; then
      UI_BACKEND="zenity"
      return
    fi
    if command -v kdialog >/dev/null 2>&1; then
      UI_BACKEND="kdialog"
      return
    fi
  fi
  if [[ "$UI_PREF" == "gui" && "$has_display" -eq 0 ]]; then
    echo "warn: --gui requested without DISPLAY/WAYLAND_DISPLAY; falling back to terminal UI." >&2
  fi
  if [[ -t 0 && -t 1 ]]; then
    if command -v whiptail >/dev/null 2>&1; then
      UI_BACKEND="whiptail"
    else
      UI_BACKEND="tty"
    fi
    return
  fi
  UI_BACKEND="none"
}

ui_info() {
  local title="$1"
  local text="$2"
  case "$UI_BACKEND" in
    zenity)
      zenity --info --no-markup --width=540 --title="$title" --text="$text" 2>/dev/null || true
      ;;
    kdialog)
      kdialog --title "$title" --msgbox "$text" 2>/dev/null || true
      ;;
    whiptail)
      whiptail --title "$title" --msgbox "$text" 18 74
      ;;
    tty)
      printf '\n=== %s ===\n%s\n' "$title" "$text"
      ;;
    none)
      printf '%s\n%s\n' "$title" "$text"
      ;;
  esac
}

ui_error() {
  local title="$1"
  local text="$2"
  case "$UI_BACKEND" in
    zenity)
      zenity --error --no-markup --width=480 --title="$title" --text="$text" 2>/dev/null || true
      ;;
    kdialog)
      kdialog --title "$title" --error "$text" 2>/dev/null || true
      ;;
    whiptail)
      whiptail --title "$title" --msgbox "ERROR: $text" 12 68
      ;;
    *)
      printf 'error (%s): %s\n' "$title" "$text" >&2
      ;;
  esac
}

ui_yesno() {
  local title="$1"
  local text="$2"
  local default="${3:-yes}"
  case "$UI_BACKEND" in
    zenity)
      local extra=()
      [[ "$default" == "no" ]] && extra+=(--default-cancel)
      zenity --question --no-markup --width=500 --title="$title" --text="$text" "${extra[@]}" 2>/dev/null
      ;;
    kdialog)
      kdialog --title "$title" --yesno "$text" 2>/dev/null
      ;;
    whiptail)
      local extra=()
      [[ "$default" == "no" ]] && extra+=(--defaultno)
      whiptail --title "$title" "${extra[@]}" --yesno "$text" 14 70
      ;;
    tty)
      local hint="[Y/n]"
      [[ "$default" == "no" ]] && hint="[y/N]"
      local ans=""
      read -r -p "$text $hint: " ans
      ans="${ans:-$([[ "$default" == "no" ]] && echo n || echo y)}"
      [[ "$ans" =~ ^[Yy] ]]
      ;;
    none)
      [[ "$default" == "yes" ]]
      ;;
  esac
}

ui_entry() {
  local title="$1"
  local text="$2"
  local initial="${3:-}"
  case "$UI_BACKEND" in
    zenity)
      zenity --entry --width=500 --title="$title" --text="$text" --entry-text="$initial" 2>/dev/null
      ;;
    kdialog)
      kdialog --title "$title" --inputbox "$text" "$initial" 2>/dev/null
      ;;
    whiptail)
      whiptail --title "$title" --inputbox "$text" 11 72 "$initial" 3>&1 1>&2 2>&3
      ;;
    tty)
      local val=""
      read -r -p "$text [$initial]: " val
      printf '%s\n' "${val:-$initial}"
      ;;
    none)
      printf '%s\n' "$initial"
      ;;
  esac
}

ui_pick_file() {
  local title="$1"
  local start="${2:-$HOME}"
  local filter_label="$3"
  local filter_pattern="$4"
  case "$UI_BACKEND" in
    zenity)
      zenity --file-selection --title="$title" --filename="$start" \
        --file-filter="$filter_label | $filter_pattern" --file-filter="All files | *" 2>/dev/null
      ;;
    kdialog)
      kdialog --title "$title" --getopenfilename "$start" "$filter_pattern" 2>/dev/null
      ;;
    *)
      ui_entry "$title" "Enter file path:" "$start"
      ;;
  esac
}

ui_pick_dir() {
  local title="$1"
  local start="${2:-$HOME}"
  case "$UI_BACKEND" in
    zenity)
      zenity --file-selection --directory --title="$title" --filename="${start%/}/" 2>/dev/null
      ;;
    kdialog)
      kdialog --title "$title" --getexistingdirectory "$start" 2>/dev/null
      ;;
    *)
      ui_entry "$title" "Enter folder path:" "$start"
      ;;
  esac
}

# Usage: ui_radiolist <title> <text> <width> <height> <default_tag> <tag label desc>...
ui_radiolist() {
  local title="$1" text="$2" width="$3" height="$4" default_tag="$5"
  shift 5
  local -a tags=() labels=() descs=()
  while [[ $# -ge 3 ]]; do
    tags+=("$1"); labels+=("$2"); descs+=("$3")
    shift 3
  done

  case "$UI_BACKEND" in
    zenity)
      local -a args=(--list --radiolist --width="$width" --height="$height" --title="$title" --text="$text"
        --column="Select" --column="Key" --column="Option" --column="Details"
        --hide-column=2 --print-column=2)
      local i sel
      for i in "${!tags[@]}"; do
        sel="FALSE"
        [[ "${tags[$i]}" == "$default_tag" ]] && sel="TRUE"
        args+=("$sel" "${tags[$i]}" "${labels[$i]}" "${descs[$i]}")
      done
      zenity "${args[@]}" 2>/dev/null
      ;;
    kdialog)
      local -a args=(--title "$title" --radiolist "$text")
      local i sel
      for i in "${!tags[@]}"; do
        sel="off"
        [[ "${tags[$i]}" == "$default_tag" ]] && sel="on"
        args+=("${tags[$i]}" "${labels[$i]} — ${descs[$i]}" "$sel")
      done
      kdialog "${args[@]}" 2>/dev/null
      ;;
    whiptail)
      local -a args=(--title "$title" --radiolist "$text" 20 76 10)
      local i sel
      for i in "${!tags[@]}"; do
        sel="OFF"
        [[ "${tags[$i]}" == "$default_tag" ]] && sel="ON"
        args+=("${tags[$i]}" "${labels[$i]} (${descs[$i]})" "$sel")
      done
      whiptail "${args[@]}" 3>&1 1>&2 2>&3
      ;;
    tty)
      printf '\n%s\n' "$text" >&2
      local i default_num=1
      for i in "${!tags[@]}"; do
        if [[ "${tags[$i]}" == "$default_tag" ]]; then
          default_num=$((i + 1))
        fi
        printf '  %d) %s — %s\n' "$((i + 1))" "${labels[$i]}" "${descs[$i]}" >&2
      done
      local choice=""
      read -r -p "Choose [1-${#tags[@]}, default $default_num]: " choice
      choice="${choice:-$default_num}"
      if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#tags[@]} )); then
        printf '%s\n' "${tags[$((choice - 1))]}"
      else
        return 1
      fi
      ;;
  esac
}

# Usage: ui_checklist <title> <text> <width> <height> <spec_file_tsv>
# spec_file_tsv rows: <TRUE|FALSE>\t<key>\t<col1>\t<col2>\t<col3>
ui_checklist() {
  local title="$1" text="$2" width="$3" height="$4" spec_file="$5"
  case "$UI_BACKEND" in
    zenity)
      local -a args=(--list --checklist --multiple --separator="|"
        --width="$width" --height="$height" --title="$title" --text="$text"
        --column="Replace" --column="Key" --column="Radio Station" --column="ADAT ID(s)" --column="Status"
        --hide-column=2 --print-column=2)
      local sel key c1 c2 c3
      while IFS=$'\t' read -r sel key c1 c2 c3; do
        [[ -n "$key" ]] || continue
        args+=("$sel" "$key" "$c1" "$c2" "$c3")
      done < "$spec_file"
      zenity "${args[@]}" 2>/dev/null
      ;;
    kdialog)
      local -a args=(--title "$title" --separate-output --checklist "$text")
      local sel key c1 c2 c3 state
      while IFS=$'\t' read -r sel key c1 c2 c3; do
        [[ -n "$key" ]] || continue
        state="off"
        [[ "$sel" == "TRUE" ]] && state="on"
        args+=("$key" "$c1 [$c2] — $c3" "$state")
      done < "$spec_file"
      kdialog "${args[@]}" 2>/dev/null | tr '\n' '|' | sed 's/|$//'
      ;;
    whiptail)
      local -a args=(--title "$title" --separate-output --checklist "$text" 22 78 12)
      local sel key c1 c2 c3 state
      while IFS=$'\t' read -r sel key c1 c2 c3; do
        [[ -n "$key" ]] || continue
        state="OFF"
        [[ "$sel" == "TRUE" ]] && state="ON"
        args+=("$key" "$c1 [$c2] — $c3" "$state")
      done < "$spec_file"
      whiptail "${args[@]}" 3>&1 1>&2 2>&3 | tr '\n' '|' | sed 's/|$//'
      ;;
    tty)
      printf '\n%s\n' "$text" >&2
      local -a keys=() defaults=()
      local idx=0 sel key c1 c2 c3
      while IFS=$'\t' read -r sel key c1 c2 c3; do
        [[ -n "$key" ]] || continue
        idx=$((idx + 1))
        keys+=("$key")
        [[ "$sel" == "TRUE" ]] && defaults+=("$idx")
        printf '  %2d) %-28s %-14s (%s)\n' "$idx" "$c1" "$c2" "$c3" >&2
      done < "$spec_file"
      local def_str="${defaults[*]:-1}"
      local ans=""
      read -r -p "Enter number(s) separated by spaces [default: $def_str]: " ans
      ans="${ans:-$def_str}"
      local -a out=()
      local tok
      for tok in ${ans//,/ }; do
        if [[ "$tok" =~ ^[0-9]+$ ]] && (( tok >= 1 && tok <= ${#keys[@]} )); then
          out+=("${keys[$((tok - 1))]}")
        fi
      done
      (IFS="|"; printf '%s\n' "${out[*]}")
      ;;
  esac
}

ui_run_busy() {
  local title="$1" text="$2"
  shift 2
  local log_tmp rc=0
  log_tmp="$(mktemp)"
  if [[ "$UI_BACKEND" == "zenity" ]]; then
    set +e
    (
      echo "# $text"
      "$@" >"$log_tmp" 2>&1
    ) | zenity --progress --pulsate --auto-close --no-cancel --width=480 --title="$title" --text="$text" 2>/dev/null
    rc="${PIPESTATUS[0]}"
    set -e
  else
    printf '==> %s\n' "$text"
    set +e
    "$@" 2>&1 | tee "$log_tmp"
    rc="${PIPESTATUS[0]}"
    set -e
  fi
  UI_LAST_OUTPUT="$(cat "$log_tmp" 2>/dev/null || true)"
  rm -f "$log_tmp"
  return "$rc"
}

# ==============================================================================
# Preset / Station / Manifest Helpers
# ==============================================================================
build_station_rows() {
  local radio_dir="$1"
  local out_tsv="$2"
  local play_log="$LARP_HOME_DEFAULT/play.log"
  python3 - "$PKG_DIR/payload/config/station-presets.toml" "$radio_dir/station-presets.toml" "$radio_dir/stations.toml" "$play_log" "$out_tsv" <<'PYEOF'
import os, re, sys
try:
    import tomllib
except ModuleNotFoundError:
    tomllib = None

shipped_p, user_p, stations_p, log_p, out_tsv = sys.argv[1:6]

def load_toml(path):
    if not os.path.isfile(path) or tomllib is None:
        return {}
    try:
        with open(path, "rb") as fh:
            return tomllib.load(fh)
    except Exception:
        return {}

presets = []
by_key = {}
for src in (shipped_p, user_p):
    data = load_toml(src)
    for item in (data.get("preset") or data.get("station") or []):
        name = str(item.get("name", "")).strip()
        if not name:
            continue
        k = name.lower()
        adats = [str(a).strip().lower() for a in item.get("adat_ids", []) if str(a).strip()]
        note = str(item.get("note", "")).strip()
        if k not in by_key:
            obj = {"name": name, "adat_ids": adats, "note": note}
            by_key[k] = obj
            presets.append(obj)
        else:
            for a in adats:
                if a not in by_key[k]["adat_ids"]:
                    by_key[k]["adat_ids"].append(a)
            if note:
                by_key[k]["note"] = note

current_ids = set()
for st in load_toml(stations_p).get("station", []):
    if st.get("name") == "custom_1":
        for a in st.get("adat_ids", []):
            current_ids.add(str(a).strip().lower())

# Also inspect play.log for stereo ADAT IDs already heard during gameplay.
log_candidates = {}
if os.path.isfile(log_p):
    pat = re.compile(r'custom_radio:\s+(?:overriding|unmapped) stereo ADAT stream.*?\badat_id=(0x[0-9a-fA-F]+)(?:\s+blocks=(\d+))?')
    with open(log_p, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = pat.search(line)
            if m:
                aid = m.group(1).lower()
                blk = int(m.group(2)) if m.group(2) else 0
                log_candidates[aid] = max(log_candidates.get(aid, 0), blk)

known_ids = {a for p in presets for a in p["adat_ids"]}
mapped = [p for p in presets if p["adat_ids"]]
unmapped = [p for p in presets if not p["adat_ids"]]

rows = []
for p in mapped:
    ids_str = ", ".join(p["adat_ids"])
    is_sel = "TRUE" if (not current_ids and p["name"] == "Radio On-U") or bool(set(p["adat_ids"]) & current_ids) else "FALSE"
    status = "Ready (verified)" if "radio on-u" in p["name"].lower() else "Ready"
    if p["note"]:
        status = f"{status}: {p['note'][:64]}"
    rows.append((is_sel, f"preset:{p['name']}", p["name"], ids_str, status))

rows.append(("FALSE", "all:*", "ALL Stereo Stations (*)", "*", "Replace EVERY radio station with your music"))
rows.append(("FALSE", "custom:hex", "Enter Custom Hex ADAT ID...", "0x...", "Type a 32-bit ADAT ID manually (e.g. 0x92cfae9e)"))

for aid, blk in sorted(log_candidates.items(), key=lambda kv: (-kv[1], kv[0])):
    if aid not in known_ids and blk >= 10:
        is_sel = "TRUE" if aid in current_ids else "FALSE"
        rows.append((is_sel, f"hex:{aid}", f"Detected Log Stream {aid}", aid, f"Seen in play.log (blocks={blk})"))

for p in unmapped:
    rows.append(("FALSE", f"unmapped:{p['name']}", p["name"], "(needs scan)", "Not mapped yet — scan ID in-game with calibrate"))

# Guarantee at least one default selection.
if not any(r[0] == "TRUE" for r in rows) and rows:
    first = rows[0]
    rows[0] = ("TRUE", first[1], first[2], first[3], first[4])

with open(out_tsv, "w", encoding="utf-8") as fh:
    for r in rows:
        clean = [c.replace("\t", " ").replace("\n", " ") for c in r]
        fh.write("\t".join(clean) + "\n")
PYEOF
}

resolve_cli_station_spec() {
  local radio_dir="$1"
  local spec="$2"
  python3 - "$PKG_DIR/payload/config/station-presets.toml" "$radio_dir/station-presets.toml" "$spec" <<'PYEOF'
import os, re, shlex, sys
try:
    import tomllib
except ModuleNotFoundError:
    tomllib = None

shipped_p, user_p, spec = sys.argv[1:4]
presets = {}
for p in (shipped_p, user_p):
    if os.path.isfile(p) and tomllib is not None:
        try:
            with open(p, "rb") as fh:
                data = tomllib.load(fh)
                for st in (data.get("preset") or data.get("station") or []):
                    name = str(st.get("name", "")).strip()
                    if not name:
                        continue
                    cur = presets.setdefault(name.lower(), {"name": name, "adat_ids": []})
                    for a in st.get("adat_ids", []):
                        norm = str(a).strip().lower()
                        if norm and norm not in cur["adat_ids"]:
                            cur["adat_ids"].append(norm)
        except Exception:
            pass

tokens = [t.strip() for t in re.split(r"[,|]+", spec) if t.strip()]
all_flag = "0"
ids = []
labels = []
unmapped = []

for tok in tokens:
    low = tok.lower()
    if low in ("*", "all", "all stereo stations (*)"):
        all_flag = "1"
        labels.append("All Stereo Stations (*)")
        continue
    if low in ("calibrate", "blank", "none"):
        labels.append("Calibrate later")
        continue
    if re.fullmatch(r"(?:0x)?[0-9a-fA-F]{1,8}", tok):
        norm = f"0x{int(tok, 16):08x}"
        if norm not in ids:
            ids.append(norm)
        labels.append(norm)
        continue
    match = presets.get(low)
    if match is None:
        # Substring fallback if unique or starts-with
        for k, v in presets.items():
            if low in k:
                match = v
                break
    if match is None:
        print(f"error: unknown station '{tok}' (use a preset name like 'Radio On-U', hex ID like '0xc8402a6b', or '*')", file=sys.stderr)
        sys.exit(2)
    labels.append(match["name"])
    if match["adat_ids"]:
        for a in match["adat_ids"]:
            if a not in ids:
                ids.append(a)
    else:
        unmapped.append(match["name"])

if not ids and all_flag == "1":
    ids.append("*")

print("ALL=" + shlex.quote(all_flag))
print("IDS=" + shlex.quote(",".join(ids)))
print("LABELS=" + shlex.quote(", ".join(dict.fromkeys(labels))))
print("UNMAPPED=" + shlex.quote(", ".join(unmapped)))
PYEOF
}

write_stations_manifest() {
  local radio_dir="$1"
  local adat_csv="$2"
  local labels="$3"
  python3 - "$radio_dir" "$adat_csv" "$labels" <<'PYEOF'
import os, sys
try:
    import tomllib
except ModuleNotFoundError:
    tomllib = None

radio_dir, adat_csv, labels = sys.argv[1:4]
os.makedirs(radio_dir, exist_ok=True)
os.makedirs(os.path.join(radio_dir, "station_1"), exist_ok=True)
path = os.path.join(radio_dir, "stations.toml")

existing = []
if os.path.isfile(path) and tomllib is not None:
    try:
        with open(path, "rb") as fh:
            existing = list(tomllib.load(fh).get("station", []))
    except Exception:
        existing = []

adats = [a.strip().lower() for a in adat_csv.split(",") if a.strip()]
target = next((s for s in existing if s.get("name") == "custom_1"), None)
if target is None:
    target = {
        "name": "custom_1",
        "folder": "station_1",
        "shuffle": True,
        "adat_ids": adats,
    }
    existing.insert(0, target)
else:
    target["adat_ids"] = adats

def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'

lines = [
    "# Custom radio station manifest for larp (LARP_CUSTOM_RADIO=1).",
    f"# Target replacement(s): {labels or 'Custom'}",
    "# Managed by Leonida Custom Radio (install.sh / tools/custom-radio.sh).",
    "",
]
for st in existing:
    lines.append("[[station]]")
    lines.append(f"name = {q(st.get('name', 'custom_1'))}")
    lines.append(f"folder = {q(st.get('folder', 'station_1'))}")
    lines.append(f"shuffle = {'true' if st.get('shuffle', True) else 'false'}")
    if st.get("navidrome_playlist"):
        lines.append(f"navidrome_playlist = {q(st['navidrome_playlist'])}")
    ids = [str(x).strip().lower() for x in st.get("adat_ids", []) if str(x).strip()]
    if not ids:
        lines.append("adat_ids = []")
    elif len(ids) == 1:
        lines.append(f"adat_ids = [{q(ids[0])}]")
    else:
        lines.append("adat_ids = [")
        for x in ids:
            lines.append(f"    {q(x)},")
        lines.append("]")
    lines.append("")

with open(path, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines))
print(path)
PYEOF
}

merge_presets_file() {
  local radio_dir="$1"
  python3 - "$PKG_DIR/payload/config/station-presets.toml" "$radio_dir/station-presets.toml" <<'PYEOF'
import os, shutil, sys
try:
    import tomllib
except ModuleNotFoundError:
    tomllib = None

src, dst = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(dst), exist_ok=True)
if not os.path.isfile(dst):
    shutil.copy2(src, dst)
    sys.exit(0)
if tomllib is None:
    sys.exit(0)
try:
    with open(src, "rb") as fh:
        d_src = tomllib.load(fh)
        shipped = d_src.get("preset") or d_src.get("station") or []
    with open(dst, "rb") as fh:
        d_dst = tomllib.load(fh)
        current = d_dst.get("preset") or d_dst.get("station") or []
except Exception:
    sys.exit(0)

by_key = {str(s.get("name", "")).lower(): s for s in current}
changed = False
for item in shipped:
    name = str(item.get("name", "")).strip()
    if not name:
        continue
    k = name.lower()
    if k not in by_key:
        current.append(item)
        changed = True
    else:
        for a in item.get("adat_ids", []):
            norm = str(a).strip().lower()
            cur_ids = [str(x).strip().lower() for x in by_key[k].get("adat_ids", [])]
            if norm and norm not in cur_ids:
                by_key[k].setdefault("adat_ids", []).append(norm)
                changed = True
if not changed:
    sys.exit(0)

def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'

lines = [
    "# Known radio station ADAT ID presets for GTA / Larp custom radio.",
    "# Run `./tools/custom-radio.sh calibrate` while switching stations in-game to add more.",
    "",
]
for st in current:
    lines.append("[[preset]]")
    lines.append(f"name = {q(st.get('name', ''))}")
    note = str(st.get("note", "")).strip()
    if note:
        lines.append(f"note = {q(note)}")
    ids = [str(x).strip().lower() for x in st.get("adat_ids", []) if str(x).strip()]
    lines.append("adat_ids = [" + ", ".join(q(x) for x in ids) + "]")
    lines.append("")
with open(dst, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines))
PYEOF
}

# ==============================================================================
# Interactive Wizard Steps
# ==============================================================================
wizard_game_location() {
  local detected=""
  detected="$(detect_existing_game_exe || true)"

  if [[ -n "$GAME_ARG" ]]; then
    if SELECTED_GAME_EXE="$(resolve_game_exe "$GAME_ARG")"; then
      return 0
    fi
    ui_error "Invalid Game Location" "Could not find game_scarlett_master.exe at:
$GAME_ARG"
    return 1
  fi

  local choice=""
  while true; do
    if [[ -n "$detected" ]]; then
      choice="$(ui_radiolist \
        "Leonida Custom Radio (Step 1/4) — Game Location" \
        "Select your GTA game executable (saved to ~/.config/larp/linux.env as LARP_GAME_EXE):" \
        680 340 "detected" \
        "detected" "Use detected game" "$detected" \
        "file" "Browse for game_scarlett_master.exe..." "Pick the Windows executable directly" \
        "dir" "Browse for Game Folder..." "Pick the folder containing game_scarlett_master.exe" \
        "skip" "Skip / Keep existing settings" "Don't modify LARP_GAME_EXE")" || exit 0
    else
      choice="$(ui_radiolist \
        "Leonida Custom Radio (Step 1/4) — Game Location" \
        "Where is your game located? (Pick game_scarlett_master.exe or its folder):" \
        680 320 "file" \
        "file" "Browse for game_scarlett_master.exe..." "Pick the Windows executable directly" \
        "dir" "Browse for Game Folder..." "Pick the folder containing game_scarlett_master.exe" \
        "skip" "Skip / Configure later" "Don't set LARP_GAME_EXE right now")" || exit 0
    fi

    case "$choice" in
      detected)
        SELECTED_GAME_EXE="$detected"
        return 0
        ;;
      file)
        local start="${detected:-$HOME}"
        local picked=""
        picked="$(ui_pick_file "Select game_scarlett_master.exe" "$start" "Xbox/Windows executable" "*.exe")" || continue
        if SELECTED_GAME_EXE="$(resolve_game_exe "$picked")"; then
          return 0
        fi
        ui_error "Invalid Selection" "File not found:
$picked"
        ;;
      dir)
        local start_dir="$HOME"
        [[ -n "$detected" ]] && start_dir="$(dirname "$detected")"
        local picked_dir=""
        picked_dir="$(ui_pick_dir "Select Game Folder" "$start_dir")" || continue
        if SELECTED_GAME_EXE="$(resolve_game_exe "$picked_dir")"; then
          return 0
        fi
        ui_error "Game Not Found" "Could not find game_scarlett_master.exe inside:
$picked_dir"
        ;;
      skip)
        SELECTED_GAME_EXE=""
        return 0
        ;;
    esac
  done
}

wizard_larp_target() {
  if [[ -n "$TARGET_DIR" ]]; then
    TARGET_DIR="$(abspath "$TARGET_DIR")"
    if [[ -d "$TARGET_DIR/linux" ]]; then
      return 0
    fi
    ui_error "Invalid Larp Folder" "'$TARGET_DIR' does not look like a Larp / larp-amd folder (missing linux/)."
    TARGET_DIR=""
  fi

  local -a cands=() args=()
  local path desc default_tag=""
  while IFS=$'\t' read -r path desc; do
    [[ -n "$path" ]] || continue
    cands+=("$path")
    [[ -z "$default_tag" ]] && default_tag="$path"
    args+=("$path" "$(basename "$path") — $desc" "$path")
  done < <(discover_larp_targets)

  while true; do
    if [[ "${#cands[@]}" -gt 0 ]]; then
      args+=("__browse__" "Browse for another folder..." "Select any Larp or larp-amd installation")
      local picked=""
      picked="$(ui_radiolist \
        "Leonida Custom Radio (Step 2/4) — Larp Folder" \
        "Choose your Larp / larp-amd folder to install Custom Radio into:" \
        700 360 "$default_tag" "${args[@]}")" || exit 0
      if [[ "$picked" != "__browse__" ]]; then
        TARGET_DIR="$picked"
        break
      fi
    fi

    local browsed=""
    browsed="$(ui_pick_dir "Select your Larp / larp-amd folder" "${cands[0]:-$HOME}")" || {
      [[ "${#cands[@]}" -gt 0 ]] && continue || exit 0
    }
    browsed="$(abspath "$browsed")"
    if [[ -d "$browsed/linux" ]]; then
      TARGET_DIR="$browsed"
      break
    fi
    ui_error "Invalid Folder" "Could not find linux/run.sh inside:\n$browsed"
  done

  if pgrep -f "$TARGET_DIR/.*larp\.exe" >/dev/null 2>&1; then
    ui_yesno "Game Currently Running" \
      "larp.exe is currently running inside:
$TARGET_DIR

For clean updates, close the game first before replacing files.
Continue installing anyway?" \
      "no" || exit 0
  fi
}

wizard_station_choice() {
  local radio_dir="$1"
  if [[ -n "$STATION_ARG" ]]; then
    local parsed=""
    parsed="$(resolve_cli_station_spec "$radio_dir" "$STATION_ARG")" || exit 1
    eval "$parsed"
    SELECTED_ALL_STATIONS="$ALL"
    SELECTED_STATION_IDS="$IDS"
    SELECTED_STATION_LABELS="$LABELS"
    return 0
  fi

  local spec_file=""
  spec_file="$(mktemp)"
  build_station_rows "$radio_dir" "$spec_file"

  while true; do
    local selected=""
    selected="$(ui_checklist \
      "Leonida Custom Radio (Step 3/4) — Which Station to Replace?" \
      "Check which radio station(s) should play your Custom Music.
Tip: Radio On-U (0xc8402a6b) works immediately! You can scan additional stations anytime using './tools/custom-radio.sh calibrate'." \
      760 520 "$spec_file")" || { rm -f "$spec_file"; exit 0; }

    local -a ids=() labels=() unmapped_names=()
    local want_all="0" want_custom_hex=0 tok
    IFS='|' read -ra toks <<< "$selected"
    for tok in "${toks[@]}"; do
      [[ -n "$tok" ]] || continue
      case "$tok" in
        all:*)
          want_all="1"
          labels+=("All Stereo Stations (*)")
          ;;
        custom:hex)
          want_custom_hex=1
          ;;
        hex:*)
          local hx="${tok#hex:}"
          ids+=("$hx")
          labels+=("$hx")
          ;;
        preset:*)
          local pname="${tok#preset:}"
          local parsed=""
          parsed="$(resolve_cli_station_spec "$radio_dir" "$pname")" || continue
          local ALL="" IDS="" LABELS="" UNMAPPED=""
          eval "$parsed"
          local a
          for a in ${IDS//,/ }; do
            ids+=("$a")
          done
          labels+=("$pname")
          ;;
        unmapped:*)
          local uname="${tok#unmapped:}"
          labels+=("$uname")
          unmapped_names+=("$uname")
          ;;
      esac
    done

    if [[ "$want_custom_hex" -eq 1 ]]; then
      local hex_in=""
      hex_in="$(ui_entry "Custom Station ADAT ID" \
        "Enter one or more 32-bit hex ADAT IDs (comma-separated, e.g. 0x92cfae9e):" \
        "0xc8402a6b")" || continue
      local parsed=""
      if parsed="$(resolve_cli_station_spec "$radio_dir" "$hex_in")"; then
        local ALL="" IDS="" LABELS="" UNMAPPED=""
        eval "$parsed"
        for a in ${IDS//,/ }; do
          ids+=("$a")
        done
        labels+=("$LABELS")
      else
        ui_error "Invalid Hex ID" "Expected 32-bit hex ADAT ID(s) like 0xc8402a6b or 0x92cfae9e."
        continue
      fi
    fi

    if [[ "${#unmapped_names[@]}" -gt 0 && "${#ids[@]}" -eq 0 && "$want_all" -eq 0 ]]; then
      local ulist="${unmapped_names[*]}"
      local fallback=""
      fallback="$(ui_radiolist \
        "Unmapped Station Selected ($ulist)" \
        "No verified ADAT ID is saved for '${unmapped_names[0]}' yet.
How should Custom Radio handle it?" \
        680 340 "all_now" \
        "all_now" "Enable ALL Stereo Stations (*) for now" "Plays your music right away while keeping other presets ready" \
        "manual" "Enter a hex ADAT ID manually" "Type an ID captured from play.log (e.g. 0x92cfae9e)" \
        "wait_scan" "Save empty slot & scan ID in-game later" "Switch stations in-game then run './tools/custom-radio.sh calibrate'" \
        "back" "Go back and pick Radio On-U / another option" "Return to the station list")" || continue

      case "$fallback" in
        all_now)
          want_all="1"
          labels+=("All Stereo Stations (*)")
          ;;
        manual)
          local hex_in=""
          hex_in="$(ui_entry "Enter ADAT ID for ${unmapped_names[0]}" \
            "Enter hex ADAT ID (e.g. 0x92cfae9e):" "")" || continue
          local parsed=""
          if parsed="$(resolve_cli_station_spec "$radio_dir" "$hex_in")"; then
            local ALL="" IDS="" LABELS="" UNMAPPED=""
            eval "$parsed"
            for a in ${IDS//,/ }; do
              ids+=("$a")
            done
          else
            ui_error "Invalid Hex ID" "Expected hex ID like 0x92cfae9e."
            continue
          fi
          ;;
        wait_scan)
          ;;
        back)
          continue
          ;;
      esac
    fi

    if [[ "${#ids[@]}" -eq 0 && "$want_all" -eq 0 && "${#unmapped_names[@]}" -eq 0 ]]; then
      ui_error "No Station Selected" "Please select at least one radio station (such as Radio On-U or ALL Stereo Stations)."
      continue
    fi

    if [[ "$want_all" == "1" && "${#ids[@]}" -eq 0 ]]; then
      ids=("*")
    fi

    SELECTED_ALL_STATIONS="$want_all"
    SELECTED_STATION_IDS="$(python3 -c 'import sys; print(",".join(dict.fromkeys(sys.argv[1:])))' "${ids[@]}")"
    SELECTED_STATION_LABELS="$(python3 -c 'import sys; print(", ".join(dict.fromkeys(sys.argv[1:])))' "${labels[@]}")"
    break
  done
  rm -f "$spec_file"
}

wizard_music_source() {
  local radio_dir="$1"
  if [[ -n "$NAVIDROME_URL" || -n "$IMPORT_PATH" ]]; then
    return 0
  fi

  local has_existing=0 existing_desc="Skip for now — configure music after install"
  if [[ -f "$radio_dir/navidrome.toml" ]]; then
    has_existing=1
    existing_desc="Keep your existing Navidrome setup ($(basename "$radio_dir")/navidrome.toml)"
  elif compgen -G "$radio_dir/station_1/*" >/dev/null 2>&1; then
    has_existing=1
    existing_desc="Keep existing tracks already in $radio_dir/station_1/"
  fi

  local default_tag="navidrome"
  [[ "$has_existing" -eq 1 ]] && default_tag="keep"

  local choice=""
  choice="$(ui_radiolist \
    "Leonida Custom Radio (Step 4/4) — Music Source" \
    "Choose where your custom radio tracks should come from:" \
    680 340 "$default_tag" \
    "keep" "$([[ "$has_existing" -eq 1 ]] && echo "Keep existing music / Navidrome" || echo "Configure later (keep empty)")" "$existing_desc" \
    "navidrome" "Connect Navidrome / OpenSubsonic Server" "Stream playlists & Symfonium favorites with background caching" \
    "import" "Import Local Music Folder (.mp3, .flac, .opus, .m3u)" "Convert tracks cleanly to normalized 48 kHz Opus")" || exit 0

  case "$choice" in
    navidrome)
      if [[ "$UI_BACKEND" == "zenity" ]]; then
        local form_out=""
        while true; do
          form_out="$(zenity --forms --width=540 \
            --title="Navidrome / OpenSubsonic Login" \
            --text="Enter your Navidrome server details.
Your password is immediately converted into a salted MD5 token (never saved plaintext)." \
            --separator="|" \
            --add-entry="Server URL (https://music.example.com)" \
            --add-entry="Username" \
            --add-password="Password")" || break
          IFS='|' read -r NAVIDROME_URL NAVIDROME_USER NAVIDROME_PASS <<< "$form_out"
          if [[ -z "$NAVIDROME_URL" || -z "$NAVIDROME_USER" || -z "$NAVIDROME_PASS" ]]; then
            ui_error "Missing Fields" "Please enter Server URL, Username, and Password."
            continue
          fi
          break
        done
      else
        NAVIDROME_URL="$(ui_entry "Navidrome URL" "Enter Navidrome / OpenSubsonic URL:" "")" || NAVIDROME_URL=""
        if [[ -n "$NAVIDROME_URL" ]]; then
          NAVIDROME_USER="$(ui_entry "Navidrome Username" "Enter username:" "")" || NAVIDROME_USER=""
          NAVIDROME_PASS="$(ui_entry "Navidrome Password" "Enter password (never stored plaintext):" "")" || NAVIDROME_PASS=""
        fi
      fi
      if [[ -n "$NAVIDROME_URL" ]]; then
        if ui_yesno "TLS Certificate Check" \
          "Does your Navidrome server use a self-signed TLS certificate (--insecure)?
Choose No for normal HTTPS / Let's Encrypt." "no"; then
          NAVIDROME_INSECURE=1
        fi
      fi
      ;;
    import)
      IMPORT_PATH="$(ui_pick_dir "Select Music Folder to Import onto custom_1" "$HOME")" || IMPORT_PATH=""
      ;;
    keep)
      ;;
  esac
}

# ==============================================================================
# Installation Actions
# ==============================================================================
backup_once() {
  local path="$1"
  local bak="${path}.pre-custom-radio.bak"
  if [[ -e "$path" && ! -e "$bak" ]]; then
    cp -a "$path" "$bak"
    echo "  Backed up -> $bak"
  fi
}

install_binary_runtime() {
  local src_exe="$PKG_DIR/payload/bin/larp.exe"
  local src_shaders="$PKG_DIR/payload/bin/shader-replace"
  if [[ "$SELECTED_VARIANT" == "v1.2.6" && -f "$PKG_DIR/payload/bin/v1.2.6/larp.exe" ]]; then
    src_exe="$PKG_DIR/payload/bin/v1.2.6/larp.exe"
    if [[ -d "$PKG_DIR/payload/bin/v1.2.6/shader-replace" ]]; then
      src_shaders="$PKG_DIR/payload/bin/v1.2.6/shader-replace"
    fi
  fi

  if [[ ! -f "$src_exe" ]]; then
    echo "error: prebuilt binary not found at $src_exe" >&2
    return 1
  fi

  local dst_exe="$TARGET_DIR/bin/larp.exe"
  local dst_shaders="$TARGET_DIR/bin/shader-replace"
  if [[ -d "$TARGET_DIR/target/x86_64-pc-windows-msvc/release" && ! -d "$TARGET_DIR/bin" ]]; then
    dst_exe="$TARGET_DIR/target/x86_64-pc-windows-msvc/release/larp.exe"
    dst_shaders="$TARGET_DIR/target/shader-replace"
  fi

  mkdir -p "$(dirname "$dst_exe")"
  backup_once "$dst_exe"
  install -m 755 "$src_exe" "${dst_exe}.tmp"
  mv -f "${dst_exe}.tmp" "$dst_exe"
  echo "  Installed [$SELECTED_VARIANT] -> $dst_exe"

  local preserve=0
  if [[ "$KEEP_SHADERS" == "1" ]]; then
    preserve=1
  elif [[ "$KEEP_SHADERS" == "auto" && "$SELECTED_VARIANT" == "v1.2.6" && -d "$dst_shaders" ]]; then
    preserve=1
  fi

  if [[ "$preserve" -eq 1 && -d "$dst_shaders" ]]; then
    echo "  Preserved existing shaders (keeps GPU shader cache warm) -> $dst_shaders"
  elif [[ -d "$src_shaders" ]]; then
    backup_once "$dst_shaders"
    rm -rf "$dst_shaders"
    cp -a "$src_shaders" "$dst_shaders"
    echo "  Installed [$SELECTED_VARIANT shaders] -> $dst_shaders"
  fi
}

install_source_patch() {
  if ! command -v git >/dev/null 2>&1; then
    echo "error: git is required for --mode source" >&2
    return 1
  fi

  local -a patches=()
  if [[ "$SELECTED_VARIANT" == "v1.2.6" ]]; then
    patches=("$PKG_DIR/payload/patches/0002-custom-radio-v1.2.6.patch" "$PKG_DIR/payload/patches/0001-custom-radio-integration.patch")
  else
    patches=("$PKG_DIR/payload/patches/0001-custom-radio-integration.patch" "$PKG_DIR/payload/patches/0002-custom-radio-v1.2.6.patch")
  fi

  if [[ -f "$TARGET_DIR/crates/larp-core/src/radio.rs" && -f "$TARGET_DIR/crates/larp-hle/src/modules/custom_radio.rs" ]]; then
    echo "  Source checkout already has custom_radio integrated."
  else
    local applied=0 p
    for p in "${patches[@]}"; do
      [[ -f "$p" ]] || continue
      if git -C "$TARGET_DIR" apply --check --exclude=Cargo.lock "$p" >/dev/null 2>&1; then
        echo "  Applying patch $(basename "$p")..."
        git -C "$TARGET_DIR" apply --exclude=Cargo.lock "$p"
        applied=1
        break
      fi
    done
    if [[ "$applied" -eq 0 ]]; then
      echo "error: neither Custom Radio patch applied cleanly to $TARGET_DIR (try --mode binary or clean checkout)" >&2
      return 1
    fi
  fi

  if [[ "$BUILD_SOURCE" -eq 1 ]]; then
    echo "  Building larp.exe via $TARGET_DIR/linux/build.sh..."
    "$TARGET_DIR/linux/build.sh"
  else
    echo "  Source patched! Run $TARGET_DIR/linux/build.sh whenever ready."
  fi
}

patch_run_sh() {
  local run_sh="$TARGET_DIR/linux/run.sh"
  [[ -f "$run_sh" ]] || { echo "error: $run_sh not found" >&2; return 1; }
  backup_once "$run_sh"

  python3 - "$run_sh" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as fh:
    text = fh.read()

radio_dir_block = """
RADIO_LINUX_DIR="${LARP_LINUX_DATA}/custom_radio"
if [[ -n "${LARP_CUSTOM_RADIO_DIR:-}" ]]; then
  if [[ "$LARP_CUSTOM_RADIO_DIR" == [A-Za-z]:\\\\* || "$LARP_CUSTOM_RADIO_DIR" == [A-Za-z]:/* ]]; then
    :
  else
    RADIO_LINUX_DIR="$LARP_CUSTOM_RADIO_DIR"
    export LARP_CUSTOM_RADIO_DIR="$(larp_to_wine_path "$RADIO_LINUX_DIR")"
  fi
else
  export LARP_CUSTOM_RADIO_DIR="$(larp_to_wine_path "$RADIO_LINUX_DIR")"
fi
"""

bridge_block = """if [[ "${LARP_CUSTOM_RADIO:-0}" == "1" && -f "$RADIO_LINUX_DIR/navidrome.toml" && -x "$REPO_ROOT/tools/custom-radio.sh" ]]; then
  "$REPO_ROOT/tools/custom-radio.sh" --root "$RADIO_LINUX_DIR" bridge --parent-pid "$$" \\
    >> "$LARP_LINUX_DATA/radio-bridge.log" 2>&1 &
  RADIO_BRIDGE_PID=$!
fi

"""

changed = False
if "RADIO_LINUX_DIR=" not in text:
    anchor = 'export LARP_DATA_DIR="${LARP_DATA_DIR:-$(larp_to_wine_path "$LARP_LINUX_DATA/data")}"'
    if anchor not in text:
        raise SystemExit(f"error: could not find LARP_DATA_DIR anchor in {path}")
    text = text.replace(anchor, anchor + "\n" + radio_dir_block.rstrip(), 1)
    changed = True

if '"$RADIO_LINUX_DIR" \\' not in text:
    pv_anchor = '  "$LARP_LINUX_DATA" \\\n'
    if pv_anchor not in text:
        raise SystemExit(f"error: could not find PV_RW anchor in {path}")
    text = text.replace(pv_anchor, pv_anchor + '  "$RADIO_LINUX_DIR" \\\n', 1)
    changed = True

if "LARP_CUSTOM_RADIO:" not in text:
    env_anchor = 'LARP_SHADER_REPLACE:          ${LARP_SHADER_REPLACE:-}\n'
    if env_anchor in text:
        text = text.replace(
            env_anchor,
            env_anchor
            + 'LARP_CUSTOM_RADIO:            ${LARP_CUSTOM_RADIO:-0}\n'
            + 'LARP_CUSTOM_RADIO_DIR:        ${LARP_CUSTOM_RADIO_DIR:-}\n',
            1,
        )
        changed = True

if "RADIO_BRIDGE_PID=" not in text:
    cleanup_anchor = 'TAIL_PID=""\ncleanup() {\n'
    tail_stop_anchor = '  if [[ -n "$TAIL_PID" ]]; then\n'
    if cleanup_anchor not in text or tail_stop_anchor not in text:
        raise SystemExit(f"error: could not find cleanup() anchors in {path}")
    text = text.replace(
        cleanup_anchor,
        'TAIL_PID=""\nRADIO_BRIDGE_PID=""\ncleanup() {\n',
        1,
    )
    text = text.replace(
        tail_stop_anchor,
        '  if [[ -n "$RADIO_BRIDGE_PID" ]]; then\n'
        '    kill "$RADIO_BRIDGE_PID" 2>/dev/null || true\n'
        '    wait "$RADIO_BRIDGE_PID" 2>/dev/null || true\n'
        '  fi\n'
        + tail_stop_anchor,
        1,
    )
    changed = True

if "custom-radio.sh\" --root" not in text:
    tail_anchor = 'if [[ "$NO_TAIL" -eq 0 ]]; then\n'
    if tail_anchor not in text:
        raise SystemExit(f"error: could not find NO_TAIL anchor in {path}")
    text = text.replace(tail_anchor, bridge_block + tail_anchor, 1)
    changed = True

if changed:
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
    print(f"  Patched -> {path}")
else:
    print(f"  Already patched -> {path}")
PYEOF
  chmod +x "$run_sh"
}

perform_core_install() {
  local radio_dir="$1"
  mkdir -p "$TARGET_DIR/tools" "$radio_dir/station_1" "$radio_dir/cache" "$radio_dir/covers" "$radio_dir/bridge"

  if [[ "$MODE" == "source" ]]; then
    install_source_patch
  else
    install_binary_runtime
  fi

  local tool_dst="$TARGET_DIR/tools/custom-radio.sh"
  backup_once "$tool_dst"
  install -m 755 "$PKG_DIR/payload/tools/custom-radio.sh" "$tool_dst"
  echo "  Installed -> $tool_dst"

  patch_run_sh

  merge_presets_file "$radio_dir"
  local manifest=""
  manifest="$(write_stations_manifest "$radio_dir" "$SELECTED_STATION_IDS" "$SELECTED_STATION_LABELS")"
  echo "  Updated station manifest -> $manifest"

  if [[ -n "$SELECTED_GAME_EXE" ]]; then
    upsert_env_var "$ENV_FILE" "LARP_GAME_EXE" "$SELECTED_GAME_EXE"
  fi
  upsert_env_var "$ENV_FILE" "LARP_CUSTOM_RADIO" "1"
  upsert_env_var "$ENV_FILE" "LARP_CUSTOM_RADIO_ALL" "$SELECTED_ALL_STATIONS"
  if [[ -n "$RADIO_DIR_ARG" || "$radio_dir" != "$(abspath "$RADIO_DIR_DEFAULT")" ]]; then
    upsert_env_var "$ENV_FILE" "LARP_CUSTOM_RADIO_DIR" "$radio_dir"
  fi
  echo "  Updated config -> $ENV_FILE"
}

configure_music_after_install() {
  local radio_dir="$1"
  local tool="$TARGET_DIR/tools/custom-radio.sh"

  if [[ -n "$NAVIDROME_URL" ]]; then
    local -a cmd=("$tool" --root "$radio_dir" --env-file "$ENV_FILE" navidrome setup "$NAVIDROME_URL")
    [[ -n "$NAVIDROME_USER" ]] && cmd+=(--user "$NAVIDROME_USER")
    [[ "$NAVIDROME_INSECURE" -eq 1 ]] && cmd+=(--insecure)

    if ! CUSTOM_RADIO_NAVIDROME_PASSWORD="$NAVIDROME_PASS" ui_run_busy \
      "Navidrome Setup" "Connecting to Navidrome and syncing playlists..." "${cmd[@]}"; then
      ui_error "Navidrome Connection Failed" "Could not connect to Navidrome:

${UI_LAST_OUTPUT:-unknown error}"
      NAVIDROME_URL=""
    else
      SELECTED_MUSIC_SUMMARY="Navidrome ($NAVIDROME_URL)"
      # Let user optionally bind one of their synced playlists onto custom_1 right away.
      if [[ "$UI_BACKEND" != "none" && -f "$radio_dir/bridge/library.toml" ]]; then
        local -a pl_args=("__dynamic__" "Keep dynamic mode (pick playlists live with F3)" "Browse all synced playlists inside the in-game Music Player")
        local pl_key pl_label pl_desc
        while IFS=$'\t' read -r pl_key pl_label pl_desc; do
          [[ -n "$pl_key" ]] || continue
          pl_args+=("$pl_key" "$pl_label" "$pl_desc")
        done < <(python3 - "$radio_dir/bridge/library.toml" <<'PYEOF'
import os, sys
try:
    import tomllib
except ModuleNotFoundError:
    sys.exit(0)
p = sys.argv[1]
if not os.path.isfile(p):
    sys.exit(0)
with open(p, "rb") as fh:
    data = tomllib.load(fh)
for pl in data.get("playlists", []):
    kind = str(pl.get("kind", ""))
    if kind == "local":
        continue
    name = str(pl.get("name", ""))
    cnt = len(pl.get("tracks", []))
    if name:
        print(f"{name}\t{name}\t{kind} ({cnt} tracks)")
PYEOF
)
        if [[ "${#pl_args[@]}" -gt 3 ]]; then
          local picked_pl=""
          picked_pl="$(ui_radiolist \
            "Bind Default Navidrome Playlist" \
            "Optional: choose a playlist to start playing automatically as soon as your station tunes in:" \
            680 420 "__dynamic__" "${pl_args[@]}")" || picked_pl="__dynamic__"
          if [[ -n "$picked_pl" && "$picked_pl" != "__dynamic__" ]]; then
            if "$tool" --root "$radio_dir" navidrome bind "$picked_pl" --station custom_1 --shuffle >/dev/null 2>&1; then
              SELECTED_MUSIC_SUMMARY="Navidrome ($NAVIDROME_URL) — Playlist: $picked_pl"
            else
              ui_error "Playlist Bind Warning" "Connected to Navidrome, but failed to bind '$picked_pl' automatically."
            fi
          fi
        fi
      fi
    fi
    NAVIDROME_PASS=""
  fi

  if [[ -n "$IMPORT_PATH" ]]; then
    local import_abs=""
    import_abs="$(abspath "$IMPORT_PATH")"
    if [[ ! -e "$import_abs" ]]; then
      ui_error "Import Path Not Found" "Path does not exist:
$import_abs"
      return
    fi
    local -a imp_cmd=("$tool" --root "$radio_dir" import "$import_abs" --station custom_1)
    if [[ "$UI_BACKEND" != "none" ]]; then
      if ui_yesno "Normalize & Shuffle" "Apply EBU R128 loudness normalization (-14 LUFS) and shuffle track order?" "yes"; then
        imp_cmd+=(--normalize --shuffle)
      else
        imp_cmd+=(--no-shuffle)
      fi
    else
      [[ "$IMPORT_NORMALIZE" -eq 1 ]] && imp_cmd+=(--normalize)
      [[ "$IMPORT_SHUFFLE" -eq 1 ]] && imp_cmd+=(--shuffle) || imp_cmd+=(--no-shuffle)
    fi
    if ui_run_busy "Importing Local Music" "Converting tracks into 48 kHz Opus..." "${imp_cmd[@]}"; then
      SELECTED_MUSIC_SUMMARY="Local music imported from $(basename "$import_abs")"
    else
      ui_error "Import Failed" "Local music import failed:

${UI_LAST_OUTPUT:-check ffmpeg installation}"
    fi
  elif [[ -z "$NAVIDROME_URL" ]]; then
    if [[ -f "$radio_dir/navidrome.toml" ]]; then
      local cur_url=""
      cur_url="$(read_env_var "$radio_dir/navidrome.toml" "url")"
      SELECTED_MUSIC_SUMMARY="Existing Navidrome (${cur_url:-configured})"
    elif compgen -G "$radio_dir/station_1/*" >/dev/null 2>&1; then
      SELECTED_MUSIC_SUMMARY="Existing tracks in $radio_dir/station_1/"
    fi
  fi
}

# ==============================================================================
# Main Entrypoint
# ==============================================================================
RADIO_DIR="$(resolve_radio_dir)"
detect_ui_backend

if [[ "$UI_BACKEND" == "gtk4" ]]; then
  ui_cmd=(
    python3 "$PKG_DIR/payload/tools/installer-ui.py"
    --pkg-dir "$PKG_DIR"
    --radio-dir "$RADIO_DIR"
    --env-file "$ENV_FILE"
    --larp-home "$LARP_HOME_DEFAULT"
  )
  [[ -n "$TARGET_DIR" ]] && ui_cmd+=(--target "$TARGET_DIR")
  [[ -n "$GAME_ARG" ]] && ui_cmd+=(--game "$GAME_ARG")
  [[ -n "$STATION_ARG" ]] && ui_cmd+=(--station "$STATION_ARG")
  [[ -n "$NAVIDROME_URL" ]] && ui_cmd+=(--navidrome "$NAVIDROME_URL")
  [[ -n "$NAVIDROME_USER" ]] && ui_cmd+=(--navidrome-user "$NAVIDROME_USER")
  [[ -n "$NAVIDROME_PASS" ]] && ui_cmd+=(--navidrome-password "$NAVIDROME_PASS")
  [[ "$NAVIDROME_INSECURE" -eq 1 ]] && ui_cmd+=(--insecure)
  [[ -n "$IMPORT_PATH" ]] && ui_cmd+=(--import-path "$IMPORT_PATH")
  exec "${ui_cmd[@]}"
fi

if [[ "$UI_BACKEND" == "none" ]]; then
  if [[ -z "$TARGET_DIR" ]]; then
    TARGET_DIR="$(discover_larp_targets | head -n1 | cut -f1)"
  fi
  if [[ -z "$TARGET_DIR" || ! -d "$TARGET_DIR/linux" ]]; then
    echo "error: could not locate Larp / larp-amd directory; pass --target <dir>." >&2
    exit 1
  fi
  TARGET_DIR="$(abspath "$TARGET_DIR")"

  if [[ -n "$GAME_ARG" ]]; then
    SELECTED_GAME_EXE="$(resolve_game_exe "$GAME_ARG")" || {
      echo "error: game_scarlett_master.exe not found at '$GAME_ARG'" >&2
      exit 1
    }
  fi

  STATION_SPEC="${STATION_ARG:-Radio On-U}"
  parsed_cli="$(resolve_cli_station_spec "$RADIO_DIR" "$STATION_SPEC")" || exit 1
  eval "$parsed_cli"
  SELECTED_ALL_STATIONS="$ALL"
  SELECTED_STATION_IDS="$IDS"
  SELECTED_STATION_LABELS="$LABELS"
  if [[ -n "${UNMAPPED:-}" && -z "$SELECTED_STATION_IDS" && "$SELECTED_ALL_STATIONS" == "0" ]]; then
    echo "warn: station(s) '$UNMAPPED' have no known ADAT ID yet; run './tools/custom-radio.sh calibrate' in-game to map them." >&2
  fi
else
  wizard_game_location
  wizard_larp_target
  wizard_station_choice "$RADIO_DIR"
  wizard_music_source "$RADIO_DIR"
fi

SELECTED_VARIANT="$(detect_target_variant "$TARGET_DIR")"
if [[ "$MODE" == "auto" ]]; then
  if [[ "$SELECTED_VARIANT" == "v1.2.6" && -f "$PKG_DIR/payload/bin/v1.2.6/larp.exe" ]]; then
    MODE="binary"
  elif [[ -f "$PKG_DIR/payload/bin/larp.exe" ]]; then
    MODE="binary"
  else
    MODE="source"
  fi
fi

STATION_ID_SUMMARY="none"
if [[ -n "$SELECTED_STATION_IDS" ]]; then
  STATION_ID_SUMMARY="$(python3 -c 'import sys; a=[x for x in sys.argv[1].split(",") if x]; print(", ".join(a) if len(a)<=4 else f"{len(a)} streams ({a[0]}, ...)")' "$SELECTED_STATION_IDS")"
fi

echo "=== Leonida Custom Radio Installer ==="
echo "  Larp folder:      $TARGET_DIR ($SELECTED_VARIANT)"
echo "  Install mode:     $MODE"
echo "  Game executable:  ${SELECTED_GAME_EXE:-(unchanged)}"
echo "  Replace station:  ${SELECTED_STATION_LABELS:-Custom} (all=$SELECTED_ALL_STATIONS, ids=$STATION_ID_SUMMARY)"
echo "  Radio data dir:   $RADIO_DIR"
echo "  Config file:      $ENV_FILE"

if ! ui_run_busy "Installing Leonida Custom Radio" \
  "Installing runtime ($SELECTED_VARIANT), tools, and radio manifest..." \
  perform_core_install "$RADIO_DIR"; then
  ui_error "Installation Failed" "${UI_LAST_OUTPUT:-Installation failed.}"
  exit 1
fi

configure_music_after_install "$RADIO_DIR"

ALL_NOTE=""
[[ "$SELECTED_ALL_STATIONS" == "1" ]] && ALL_NOTE=" [ALL Stereo Stations (*) active]"

SUMMARY="Leonida Custom Radio installed cleanly!

Larp folder: $TARGET_DIR ($SELECTED_VARIANT)
Game location: ${SELECTED_GAME_EXE:-Uses path passed to ./linux/run.sh}
Replaced station(s): ${SELECTED_STATION_LABELS:-Radio On-U}${ALL_NOTE}
ADAT ID(s): ${STATION_ID_SUMMARY:-unmapped}
Music source: $SELECTED_MUSIC_SUMMARY

In-Game Controls:
  • F3 or Shift+F7        Open Music Player / Navidrome browser
  • F4                    Toggle Now Playing HUD & 16-band spectrum
  • F2 / Shift+F2         Next / Previous track
  • Controller            View + D-Pad Down (Player) | View + LB/RB (Skip)

Want to add/identify more radio stations?
Switch radio dials in-game and run:
  cd \"$TARGET_DIR\" && ./tools/custom-radio.sh calibrate

Launch command:
  cd \"$TARGET_DIR\" && ./linux/run.sh"

ui_info "Leonida Custom Radio — Ready!" "$SUMMARY"
