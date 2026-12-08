#!/usr/bin/env bash
set -euo pipefail

# Leonida Custom Radio (Leonida-Custom-Radio) installer for larp / larp-amd (Linux & Proton)
# Replaces the in-game "Radio On-U" station (ADAT ID 0xc8402a6b) with your own
# Navidrome / OpenSubsonic playlists or local music (.mp3, .flac, .opus, .wav, .m3u),
# plus an in-game Music Player (F3 / Shift+F7), Now Playing HUD (F4),
# 16-band spectrum visualizer, and zero-interference controller chords (View + ...).

PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PAYLOAD_DIR="$PKG_DIR/payload"
RADIO_ON_U_ADAT="0xc8402a6b"
RELEASE_BASE_URL="https://github.com/SylveonaMx/Leonida-Custom-Radio/releases/latest/download"

TARGET_DIR=""
INSTALL_MODE="auto"
DO_BUILD=0
USE_PREBUILT=0
KEEP_SHADERS=0
RADIO_DIR_ARG=""
ENV_FILE_ARG=""
RESET_STATIONS=0
NO_ENABLE=0
IMPORT_PATH=""
NAVIDROME_URL=""
NAVIDROME_USER=""
NAVIDROME_PASS=""
NAVIDROME_INSECURE=0
ASSUME_YES=0
DRY_RUN=0
TMP_DL_DIR=""

cleanup_tmp() {
  if [[ -n "$TMP_DL_DIR" && -d "$TMP_DL_DIR" ]]; then
    rm -rf "$TMP_DL_DIR"
  fi
}
trap cleanup_tmp EXIT

usage() {
  cat <<'EOF'
Leonida Custom Radio Installer (replaces in-game station: Radio On-U)

Usage: ./install.sh [options] [target_larp_dir]

Options:
  --target <dir>              Path to your larp / larp-amd folder (repo or release)
  --mode <auto|binary|source> Install prebuilt binaries, patch source repo, or auto-detect
  --build                     In source mode, run linux/build.sh after patching
  --prebuilt                  Also install prebuilt bin/larp.exe & shaders into a source tree
  --keep-shaders              Do not overwrite existing shader-replace/ directory
  --radio-dir <dir>           Custom radio directory (default: ~/.local/share/larp/custom_radio)
  --env-file <path>           Path to linux.env (default: ~/.config/larp/linux.env)
  --reset-stations            Overwrite existing stations.toml with default Radio On-U mapping
  --no-enable                 Do not set LARP_CUSTOM_RADIO="1" in linux.env
  --import <path>             Import local audio files/folder/.m3u into Radio On-U (custom_1)
  --navidrome <url>           Link a Navidrome / OpenSubsonic server URL
  --navidrome-user <user>     Navidrome username (used with --navidrome)
  --navidrome-password <pw>   Navidrome password (optional; prompts securely if omitted)
  --navidrome-insecure        Allow self-signed TLS certs for Navidrome
  -y, --yes                   Non-interactive install using detected defaults
  --dry-run                   Show planned changes without modifying files
  -h, --help                  Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      [[ $# -ge 2 ]] || { echo "error: --target requires a directory" >&2; exit 1; }
      TARGET_DIR="$2"
      shift 2
      ;;
    --mode)
      [[ $# -ge 2 ]] || { echo "error: --mode requires auto, binary, or source" >&2; exit 1; }
      INSTALL_MODE="$2"
      shift 2
      ;;
    --build)
      DO_BUILD=1
      shift
      ;;
    --prebuilt)
      USE_PREBUILT=1
      shift
      ;;
    --keep-shaders)
      KEEP_SHADERS=1
      shift
      ;;
    --radio-dir)
      [[ $# -ge 2 ]] || { echo "error: --radio-dir requires a directory" >&2; exit 1; }
      RADIO_DIR_ARG="$2"
      shift 2
      ;;
    --env-file|--run-conf)
      [[ $# -ge 2 ]] || { echo "error: --env-file requires a path" >&2; exit 1; }
      ENV_FILE_ARG="$2"
      shift 2
      ;;
    --reset-stations)
      RESET_STATIONS=1
      shift
      ;;
    --no-enable)
      NO_ENABLE=1
      shift
      ;;
    --import)
      [[ $# -ge 2 ]] || { echo "error: --import requires a file or directory path" >&2; exit 1; }
      IMPORT_PATH="$2"
      shift 2
      ;;
    --navidrome)
      [[ $# -ge 2 ]] || { echo "error: --navidrome requires a server URL" >&2; exit 1; }
      NAVIDROME_URL="$2"
      shift 2
      ;;
    --navidrome-user)
      [[ $# -ge 2 ]] || { echo "error: --navidrome-user requires a username" >&2; exit 1; }
      NAVIDROME_USER="$2"
      shift 2
      ;;
    --navidrome-password)
      [[ $# -ge 2 ]] || { echo "error: --navidrome-password requires a value" >&2; exit 1; }
      NAVIDROME_PASS="$2"
      shift 2
      ;;
    --navidrome-insecure)
      NAVIDROME_INSECURE=1
      shift
      ;;
    -y|--yes)
      ASSUME_YES=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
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
      if [[ -z "$TARGET_DIR" ]]; then
        TARGET_DIR="$1"
      else
        echo "error: unexpected positional argument '$1'" >&2
        exit 1
      fi
      shift
      ;;
  esac
done

case "$INSTALL_MODE" in
  auto|binary|source) ;;
  *)
    echo "error: invalid --mode '$INSTALL_MODE' (expected auto, binary, or source)" >&2
    exit 1
    ;;
esac

if ! command -v python3 >/dev/null 2>&1; then
  echo "error: python3 is required to run Leonida Custom Radio installer and tools." >&2
  exit 1
fi

abspath() {
  if command -v realpath >/dev/null 2>&1; then
    realpath -m "$1"
  else
    python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$1"
  fi
}

is_larp_dir() {
  local d="$1"
  [[ -d "$d" ]] && [[ -f "$d/linux/run.sh" ]] && ([[ -f "$d/Cargo.toml" ]] || [[ -f "$d/bin/larp.exe" ]])
}

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '  [dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

ensure_prebuilt_bin_dir() {
  if [[ -f "$PAYLOAD_DIR/bin/larp.exe" ]]; then
    printf '%s\n' "$PAYLOAD_DIR/bin"
    return 0
  fi
  echo "  Prebuilt binary not included in git checkout; fetching release payload..." >&2
  if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
    echo "error: curl and tar are required to download prebuilt release binaries." >&2
    echo "       Download Leonida-Custom-Radio.tar.gz from GitHub Releases, or use --mode source --build." >&2
    exit 1
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '%s\n' "$PAYLOAD_DIR/bin"
    return 0
  fi
  TMP_DL_DIR="$(mktemp -d)"
  curl -fsSL "$RELEASE_BASE_URL/Leonida-Custom-Radio.tar.gz" -o "$TMP_DL_DIR/Leonida-Custom-Radio.tar.gz"
  if curl -fsSL "$RELEASE_BASE_URL/Leonida-Custom-Radio.sha256" -o "$TMP_DL_DIR/Leonida-Custom-Radio.sha256" 2>/dev/null; then
    (cd "$TMP_DL_DIR" && grep 'Leonida-Custom-Radio.tar.gz' Leonida-Custom-Radio.sha256 | sha256sum -c --quiet -) || {
      echo "error: downloaded release archive checksum verification failed." >&2
      exit 1
    }
  fi
  tar -xzf "$TMP_DL_DIR/Leonida-Custom-Radio.tar.gz" -C "$TMP_DL_DIR"
  printf '%s\n' "$TMP_DL_DIR/Leonida-Custom-Radio/payload/bin"
}

echo "========================================================================"
echo "  Leonida Custom Radio — Navidrome & In-Game Player Installer"
echo "  Replaces in-game station: Radio On-U (ADAT ID $RADIO_ON_U_ADAT)"
echo "========================================================================"
echo

# Check core payload integrity
for req in \
  "$PAYLOAD_DIR/tools/custom-radio.sh" \
  "$PAYLOAD_DIR/patches/0001-custom-radio-integration.patch" \
  "$PAYLOAD_DIR/config/stations.toml.example" \
  "$PAYLOAD_DIR/config/station-presets.toml" \
  "$PAYLOAD_DIR/config/navidrome.toml.example"
do
  if [[ ! -e "$req" ]]; then
    echo "error: broken package payload (missing $req)" >&2
    exit 1
  fi
done

if [[ -f "$PKG_DIR/SHA256SUMS" && -f "$PAYLOAD_DIR/bin/larp.exe" ]] && command -v sha256sum >/dev/null 2>&1; then
  (cd "$PKG_DIR" && sha256sum -c --quiet SHA256SUMS) || {
    echo "error: SHA256SUMS verification failed inside $PKG_DIR" >&2
    exit 1
  }
fi

# Resolve target larp / larp-amd installation directory
if [[ -z "$TARGET_DIR" ]]; then
  candidates=()
  for cand in \
    "$PWD" \
    "$PKG_DIR/.." \
    "$PKG_DIR/../larp-amd" \
    "$PKG_DIR/../Larp" \
    "$PKG_DIR/../larp" \
    "$HOME/Documents/GTA/larp-amd" \
    "$HOME/Documents/GTA/Larp" \
    "$HOME/Documents/GTA/larp" \
    "$HOME/larp-amd" \
    "$HOME/Larp" \
    "$HOME/larp"
  do
    resolved="$(abspath "$cand")"
    [[ "$resolved" == "$PKG_DIR" ]] && continue
    if is_larp_dir "$resolved"; then
      dup=0
      for ex in "${candidates[@]:-}"; do
        [[ "$ex" == "$resolved" ]] && dup=1 && break
      done
      [[ "$dup" -eq 0 ]] && candidates+=("$resolved")
    fi
  done

  if [[ "${#candidates[@]}" -eq 1 ]]; then
    TARGET_DIR="${candidates[0]}"
  elif [[ "${#candidates[@]}" -gt 1 ]]; then
    if [[ "$ASSUME_YES" -eq 1 || ! -t 0 ]]; then
      TARGET_DIR="${candidates[0]}"
    else
      echo "Detected multiple larp folders:"
      for i in "${!candidates[@]}"; do
        tag="release"
        [[ -f "${candidates[$i]}/Cargo.toml" ]] && tag="source checkout"
        printf '  %d) %s (%s)\n' "$((i + 1))" "${candidates[$i]}" "$tag"
      done
      read -r -p "Select target [1-${#candidates[@]}] or enter another path [1]: " choice
      choice="${choice:-1}"
      if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#candidates[@]} )); then
        TARGET_DIR="${candidates[$((choice - 1))]}"
      else
        TARGET_DIR="$choice"
      fi
    fi
  else
    if [[ "$ASSUME_YES" -eq 1 || ! -t 0 ]]; then
      echo "error: could not auto-detect larp/larp-amd directory. Pass --target <dir>." >&2
      exit 1
    fi
    read -r -p "Enter path to your larp or larp-amd folder: " TARGET_DIR
  fi
fi

TARGET_DIR="$(abspath "${TARGET_DIR/#\~/$HOME}")"
if ! is_larp_dir "$TARGET_DIR"; then
  echo "error: '$TARGET_DIR' does not look like a valid larp/larp-amd folder (expected linux/run.sh and Cargo.toml or bin/larp.exe)." >&2
  exit 1
fi

IS_SOURCE=0
[[ -f "$TARGET_DIR/Cargo.toml" && -d "$TARGET_DIR/.git" ]] && IS_SOURCE=1
if [[ "$INSTALL_MODE" == "auto" ]]; then
  if [[ "$IS_SOURCE" -eq 1 ]]; then
    INSTALL_MODE="source"
  else
    INSTALL_MODE="binary"
  fi
fi

echo "Target folder : $TARGET_DIR"
echo "Install mode  : $INSTALL_MODE"

# Resolve linux.env and custom_radio directories identically to linux/common.sh
ENV_FILE="${ENV_FILE_ARG:-${LARP_LINUX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/larp/linux.env}}"
ENV_FILE="$(abspath "${ENV_FILE/#\~/$HOME}")"

RESOLVED_DIRS="$(
  python3 - "$ENV_FILE" "$RADIO_DIR_ARG" <<'PYEOF'
import os, re, subprocess, sys
env_file, radio_arg = sys.argv[1], sys.argv[2]
data_dir = os.environ.get("LARP_LINUX_DATA", "")
if not data_dir and os.path.isfile(env_file) and env_file != "/dev/null":
    out = subprocess.check_output(
        [
            "bash",
            "-c",
            'source "$1" >/dev/null 2>&1 || true; printf "%s\\n%s\\n%s\\n" "${LARP_HOME:-}" "${LARP_LINUX_DATA:-}" "${LARP_CUSTOM_RADIO_DIR:-}"',
            "_",
            env_file,
        ],
        text=True,
    ).splitlines()
    larp_home, l_data, l_radio = (out + ["", "", ""])[:3]
else:
    larp_home = os.environ.get("LARP_HOME", "")
    l_data = os.environ.get("LARP_LINUX_DATA", "")
    l_radio = os.environ.get("LARP_CUSTOM_RADIO_DIR", "")

if not l_data:
    if larp_home:
        l_data = larp_home
    else:
        xdg = os.environ.get("XDG_DATA_HOME", "").strip() or os.path.expanduser("~/.local/share")
        l_data = os.path.join(xdg, "larp")

if radio_arg:
    r_dir = os.path.expanduser(radio_arg)
elif l_radio and not re.match(r"^[A-Za-z]:[\\/]", l_radio):
    r_dir = os.path.expanduser(l_radio)
else:
    r_dir = os.path.join(l_data, "custom_radio")

print(os.path.abspath(l_data))
print(os.path.abspath(r_dir))
PYEOF
)"
RADIO_DIR="$(printf '%s\n' "$RESOLVED_DIRS" | sed -n '2p')"

echo "Env config    : $ENV_FILE"
echo "Radio data    : $RADIO_DIR"
echo

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "note: 'ffmpeg' was not found in PATH."
  echo "      Local MP3/FLAC/M4A/playlist importing needs ffmpeg (sudo pacman -S ffmpeg / sudo apt install ffmpeg)."
  echo "      Navidrome streaming from Opus-capable servers works without ffmpeg."
  echo
fi

if [[ "$INSTALL_MODE" == "binary" && "$ASSUME_YES" -eq 0 && -t 0 && "$DRY_RUN" -eq 0 ]]; then
  if [[ -f "$TARGET_DIR/BUILD.txt" ]] && ! grep -qi "larp-amd" "$TARGET_DIR/BUILD.txt"; then
    echo "Notice: '$TARGET_DIR' appears to be a release build other than larp-amd ($TARGET_DIR/BUILD.txt):"
    head -n 2 "$TARGET_DIR/BUILD.txt" | sed 's/^/  /'
    echo "  Installing will back up bin/larp.exe + bin/shader-replace and install the Leonida Custom Radio (larp-amd) build."
    read -r -p "Proceed? [Y/n]: " ok
    case "${ok:-y}" in
      [Yy]|[Yy][Ee][Ss]|"") ;;
      *) echo "Aborted."; exit 0 ;;
    esac
  fi
fi

backup_once() {
  local src="$1"
  local bak="$2"
  if [[ -e "$src" && ! -e "$bak" ]]; then
    run_cmd cp -a "$src" "$bak"
    echo "  Backed up -> $bak"
  fi
}

patch_run_sh() {
  local run_sh="$1"
  if grep -q 'LARP_CUSTOM_RADIO_DIR' "$run_sh"; then
    echo "  linux/run.sh already contains Custom Radio & Proton bridge hooks."
    return 0
  fi
  backup_once "$run_sh" "${run_sh}.pre-custom-radio.bak"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "  [dry-run] Would patch $run_sh with Custom Radio & Proton bridge hooks"
    return 0
  fi
  python3 - "$run_sh" <<'PYEOF'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

anchor_data = 'export LARP_DATA_DIR="${LARP_DATA_DIR:-$(larp_to_wine_path "$LARP_LINUX_DATA/data")}"\n'
insert_data = anchor_data + """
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
if anchor_data not in text:
    raise SystemExit(f"error: could not locate LARP_DATA_DIR export anchor in {path}")
text = text.replace(anchor_data, insert_data, 1)

anchor_pv = '  "$LARP_LINUX_DATA" \\\n'
insert_pv = anchor_pv + '  "$RADIO_LINUX_DIR" \\\n'
if anchor_pv not in text:
    raise SystemExit(f"error: could not locate PV_RW LARP_LINUX_DATA anchor in {path}")
text = text.replace(anchor_pv, insert_pv, 1)

anchor_env = 'LARP_SHADER_REPLACE:          ${LARP_SHADER_REPLACE:-}\n'
insert_env = anchor_env + (
    'LARP_CUSTOM_RADIO:            ${LARP_CUSTOM_RADIO:-0}\n'
    'LARP_CUSTOM_RADIO_DIR:        ${LARP_CUSTOM_RADIO_DIR:-}\n'
)
if anchor_env not in text:
    raise SystemExit(f"error: could not locate LARP_SHADER_REPLACE print anchor in {path}")
text = text.replace(anchor_env, insert_env, 1)

anchor_tail = 'TAIL_PID=""\n'
if anchor_tail not in text:
    raise SystemExit(f"error: could not locate TAIL_PID anchor in {path}")
text = text.replace(anchor_tail, 'TAIL_PID=""\nRADIO_BRIDGE_PID=""\n', 1)

anchor_cleanup = 'cleanup() {\n'
insert_cleanup = (
    'cleanup() {\n'
    '  if [[ -n "$RADIO_BRIDGE_PID" ]]; then\n'
    '    kill "$RADIO_BRIDGE_PID" 2>/dev/null || true\n'
    '    wait "$RADIO_BRIDGE_PID" 2>/dev/null || true\n'
    '  fi\n'
)
if anchor_cleanup not in text:
    raise SystemExit(f"error: could not locate cleanup() anchor in {path}")
text = text.replace(anchor_cleanup, insert_cleanup, 1)

anchor_start = 'if [[ "$NO_TAIL" -eq 0 ]]; then\n'
insert_start = (
    'if [[ "${LARP_CUSTOM_RADIO:-0}" == "1" && -f "$RADIO_LINUX_DIR/navidrome.toml" && -x "$REPO_ROOT/tools/custom-radio.sh" ]]; then\n'
    '  "$REPO_ROOT/tools/custom-radio.sh" --root "$RADIO_LINUX_DIR" bridge --parent-pid "$$" \\\n'
    '    >> "$LARP_LINUX_DATA/radio-bridge.log" 2>&1 &\n'
    '  RADIO_BRIDGE_PID=$!\n'
    'fi\n\n'
    + anchor_start
)
if anchor_start not in text:
    raise SystemExit(f"error: could not locate NO_TAIL launch anchor in {path}")
text = text.replace(anchor_start, insert_start, 1)

path.write_text(text, encoding="utf-8", newline="\n")
PYEOF
  if ! bash -n "$run_sh"; then
    cp -a "${run_sh}.pre-custom-radio.bak" "$run_sh"
    echo "error: patched linux/run.sh failed syntax check; restored backup." >&2
    exit 1
  fi
  chmod +x "$run_sh"
  echo "  Patched linux/run.sh for Proton custom radio & Navidrome bridge."
}

# Step 1: Install tools/custom-radio.sh
echo "[1/4] Installing custom radio CLI & bridge..."
run_cmd mkdir -p "$TARGET_DIR/tools"
if [[ -f "$TARGET_DIR/tools/custom-radio.sh" ]] && ! cmp -s "$PAYLOAD_DIR/tools/custom-radio.sh" "$TARGET_DIR/tools/custom-radio.sh"; then
  backup_once "$TARGET_DIR/tools/custom-radio.sh" "$TARGET_DIR/tools/custom-radio.sh.pre-custom-radio.bak"
fi
run_cmd cp -f "$PAYLOAD_DIR/tools/custom-radio.sh" "$TARGET_DIR/tools/custom-radio.sh"
run_cmd chmod +x "$TARGET_DIR/tools/custom-radio.sh"
echo "  Installed -> $TARGET_DIR/tools/custom-radio.sh"

# Step 2: Patch source OR install prebuilt binaries + hook linux/run.sh
echo "[2/4] Installing emulator support ($INSTALL_MODE mode)..."
if [[ "$INSTALL_MODE" == "source" ]]; then
  if [[ -f "$TARGET_DIR/crates/larp-core/src/radio.rs" && -f "$TARGET_DIR/crates/larp-hle/src/modules/custom_radio.rs" ]]; then
    echo "  Source checkout already has custom radio mod source integrated."
  else
    if git -C "$TARGET_DIR" apply --check "$PAYLOAD_DIR/patches/0001-custom-radio-integration.patch" 2>/dev/null; then
      run_cmd git -C "$TARGET_DIR" apply "$PAYLOAD_DIR/patches/0001-custom-radio-integration.patch"
      echo "  Applied source patch -> 0001-custom-radio-integration.patch"
    elif git -C "$TARGET_DIR" apply --3way --check "$PAYLOAD_DIR/patches/0001-custom-radio-integration.patch" 2>/dev/null; then
      run_cmd git -C "$TARGET_DIR" apply --3way "$PAYLOAD_DIR/patches/0001-custom-radio-integration.patch"
      echo "  Applied source patch (3-way) -> 0001-custom-radio-integration.patch"
    else
      echo "warn: source patch did not apply cleanly against current git HEAD of $TARGET_DIR." >&2
      echo "      You can install the prebuilt binary cleanly with: $0 --mode binary --target \"$TARGET_DIR\"" >&2
      if [[ "$USE_PREBUILT" -eq 0 ]]; then
        exit 1
      fi
    fi
  fi
  patch_run_sh "$TARGET_DIR/linux/run.sh"

  if [[ "$DO_BUILD" -eq 1 ]]; then
    echo "  Building larp.exe via linux/build.sh..."
    run_cmd "$TARGET_DIR/linux/build.sh"
  elif [[ "$USE_PREBUILT" -eq 1 ]]; then
    BIN_SRC="$(ensure_prebuilt_bin_dir)"
    run_cmd mkdir -p "$TARGET_DIR/target/x86_64-pc-windows-msvc/release"
    backup_once \
      "$TARGET_DIR/target/x86_64-pc-windows-msvc/release/larp.exe" \
      "$TARGET_DIR/target/x86_64-pc-windows-msvc/release/larp.exe.pre-custom-radio.bak"
    run_cmd cp -f "$BIN_SRC/larp.exe" "$TARGET_DIR/target/x86_64-pc-windows-msvc/release/larp.exe"
    if [[ "$KEEP_SHADERS" -eq 0 && -d "$BIN_SRC/shader-replace" ]]; then
      backup_once "$TARGET_DIR/target/shader-replace" "$TARGET_DIR/target/shader-replace.pre-custom-radio.bak"
      run_cmd rm -rf "$TARGET_DIR/target/shader-replace"
      run_cmd cp -a "$BIN_SRC/shader-replace" "$TARGET_DIR/target/shader-replace"
    fi
    echo "  Installed prebuilt larp.exe into target/x86_64-pc-windows-msvc/release/"
  elif [[ ! -f "$TARGET_DIR/target/x86_64-pc-windows-msvc/release/larp.exe" && "$ASSUME_YES" -eq 0 && -t 0 ]]; then
    read -r -p "No compiled release/larp.exe found. Build now (b) or install prebuilt binary (p)? [p/b/skip]: " bchoice
    case "${bchoice:-p}" in
      [Bb]*)
        run_cmd "$TARGET_DIR/linux/build.sh"
        ;;
      [Pp]*|"")
        BIN_SRC="$(ensure_prebuilt_bin_dir)"
        run_cmd mkdir -p "$TARGET_DIR/target/x86_64-pc-windows-msvc/release"
        run_cmd cp -f "$BIN_SRC/larp.exe" "$TARGET_DIR/target/x86_64-pc-windows-msvc/release/larp.exe"
        if [[ "$KEEP_SHADERS" -eq 0 && -d "$BIN_SRC/shader-replace" ]]; then
          backup_once "$TARGET_DIR/target/shader-replace" "$TARGET_DIR/target/shader-replace.pre-custom-radio.bak"
          run_cmd rm -rf "$TARGET_DIR/target/shader-replace"
          run_cmd cp -a "$BIN_SRC/shader-replace" "$TARGET_DIR/target/shader-replace"
        fi
        ;;
      *) echo "  Skipped build; remember to run ./linux/build.sh before launching." ;;
    esac
  fi
else
  BIN_SRC="$(ensure_prebuilt_bin_dir)"
  run_cmd mkdir -p "$TARGET_DIR/bin"
  backup_once "$TARGET_DIR/bin/larp.exe" "$TARGET_DIR/bin/larp.exe.pre-custom-radio.bak"
  run_cmd cp -f "$BIN_SRC/larp.exe" "$TARGET_DIR/bin/larp.exe"
  echo "  Installed -> $TARGET_DIR/bin/larp.exe"

  if [[ "$KEEP_SHADERS" -eq 0 && -d "$BIN_SRC/shader-replace" ]]; then
    backup_once "$TARGET_DIR/bin/shader-replace" "$TARGET_DIR/bin/shader-replace.pre-custom-radio.bak"
    run_cmd rm -rf "$TARGET_DIR/bin/shader-replace"
    run_cmd cp -a "$BIN_SRC/shader-replace" "$TARGET_DIR/bin/shader-replace"
    echo "  Installed -> $TARGET_DIR/bin/shader-replace/"
  fi

  patch_run_sh "$TARGET_DIR/linux/run.sh"
fi

# Step 3: Initialize Radio On-U default station config & linux.env
echo "[3/4] Configuring Radio On-U replacement ($RADIO_ON_U_ADAT)..."
run_cmd mkdir -p "$RADIO_DIR/station_1" "$RADIO_DIR/cache" "$RADIO_DIR/bridge"

if [[ ! -f "$RADIO_DIR/station-presets.toml" ]]; then
  run_cmd cp -f "$PAYLOAD_DIR/config/station-presets.toml" "$RADIO_DIR/station-presets.toml"
  echo "  Created -> $RADIO_DIR/station-presets.toml (with Radio On-U = $RADIO_ON_U_ADAT)"
else
  if [[ "$DRY_RUN" -eq 0 ]]; then
    python3 - "$RADIO_DIR/station-presets.toml" "$RADIO_ON_U_ADAT" <<'PYEOF'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
adat = sys.argv[2]
txt = p.read_text(encoding="utf-8")
pat = re.compile(r'(\[\[preset\]\]\s*\nname\s*=\s*"Radio On-U"[^\[]*?adat_ids\s*=\s*)\[\s*\]', re.MULTILINE)
new_txt, n = pat.subn(rf'\1["{adat}"]', txt, count=1)
if n:
    p.write_text(new_txt, encoding="utf-8")
    print(f"  Updated blank 'Radio On-U' slot -> {adat} in {p}")
else:
    print(f"  Preserved existing {p}")
PYEOF
  fi
fi

if [[ ! -f "$RADIO_DIR/stations.toml" || "$RESET_STATIONS" -eq 1 ]]; then
  run_cmd cp -f "$PAYLOAD_DIR/config/stations.toml.example" "$RADIO_DIR/stations.toml"
  echo "  Configured -> $RADIO_DIR/stations.toml (custom_1 replaces Radio On-U [$RADIO_ON_U_ADAT])"
else
  echo "  Preserved existing -> $RADIO_DIR/stations.toml"
fi

run_cmd cp -f "$PAYLOAD_DIR/config/navidrome.toml.example" "$RADIO_DIR/navidrome.toml.example"

if [[ "$NO_ENABLE" -eq 0 ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "  [dry-run] Would set LARP_CUSTOM_RADIO=\"1\" in $ENV_FILE"
  else
    "$TARGET_DIR/tools/custom-radio.sh" --root "$RADIO_DIR" --env-file "$ENV_FILE" enable
  fi
fi

# Step 4: Optional immediate music import or Navidrome linking
echo "[4/4] Music source setup..."
RADIO_CLI="$TARGET_DIR/tools/custom-radio.sh"
if [[ -n "$NAVIDROME_URL" ]]; then
  cmd=("$RADIO_CLI" --root "$RADIO_DIR" --env-file "$ENV_FILE" navidrome setup "$NAVIDROME_URL")
  [[ -n "$NAVIDROME_USER" ]] && cmd+=(--user "$NAVIDROME_USER")
  [[ -n "$NAVIDROME_PASS" ]] && cmd+=(--password "$NAVIDROME_PASS")
  [[ "$NAVIDROME_INSECURE" -eq 1 ]] && cmd+=(--insecure)
  [[ "$NO_ENABLE" -eq 1 ]] && cmd+=(--no-enable)
  run_cmd "${cmd[@]}"
elif [[ -n "$IMPORT_PATH" ]]; then
  cmd=("$RADIO_CLI" --root "$RADIO_DIR" --env-file "$ENV_FILE" import "$IMPORT_PATH" --station custom_1 --adat "$RADIO_ON_U_ADAT" --normalize --shuffle)
  [[ "$NO_ENABLE" -eq 1 ]] && cmd+=(--no-enable)
  run_cmd "${cmd[@]}"
elif [[ "$ASSUME_YES" -eq 0 && -t 0 && "$DRY_RUN" -eq 0 && ! -f "$RADIO_DIR/navidrome.toml" ]]; then
  has_local_tracks=0
  if find "$RADIO_DIR/station_1" -maxdepth 1 -type f \( -iname '*.opus' -o -iname '*.wav' \) | grep -q .; then
    has_local_tracks=1
  fi
  if [[ "$has_local_tracks" -eq 0 ]]; then
    echo "No tracks configured in station_1/ or Navidrome yet. Choose how to load music onto Radio On-U:"
    echo "  1) Connect a Navidrome / OpenSubsonic server now"
    echo "  2) Import a local music folder / playlist (.mp3, .flac, .m3u, ...)"
    echo "  3) Skip for now (configure later using tools/custom-radio.sh)"
    read -r -p "Choice [3]: " mchoice
    case "${mchoice:-3}" in
      1)
        read -r -p "Navidrome URL (e.g. https://music.example.com): " nurl
        read -r -p "Username: " nuser
        read -r -p "Allow self-signed HTTPS certs? [y/N]: " nins
        cmd=("$RADIO_CLI" --root "$RADIO_DIR" --env-file "$ENV_FILE" navidrome setup "$nurl" --user "$nuser")
        [[ "${nins:-n}" =~ ^[Yy] ]] && cmd+=(--insecure)
        "${cmd[@]}"
        echo
        read -r -p "Optional Navidrome playlist name to auto-bind onto Radio On-U (Enter to skip): " npl
        if [[ -n "$npl" ]]; then
          "$RADIO_CLI" --root "$RADIO_DIR" --env-file "$ENV_FILE" navidrome bind "$npl" --station custom_1 --adat "$RADIO_ON_U_ADAT" --shuffle
        fi
        ;;
      2)
        read -r -p "Path to music folder, file, or .m3u playlist: " mpath
        mpath="${mpath/#\~/$HOME}"
        "$RADIO_CLI" --root "$RADIO_DIR" --env-file "$ENV_FILE" import "$mpath" --station custom_1 --adat "$RADIO_ON_U_ADAT" --normalize --shuffle
        ;;
      *)
        echo "  Skipped music setup."
        ;;
    esac
  else
    echo "  Existing local tracks found in $RADIO_DIR/station_1/."
  fi
else
  echo "  Setup complete (reusing existing radio configuration)."
fi

echo
echo "========================================================================"
echo "  Leonida Custom Radio Installed!"
echo "========================================================================"
echo "  Replaced Station : Radio On-U (ADAT ID: $RADIO_ON_U_ADAT)"
echo "  Radio Directory  : $RADIO_DIR"
echo "  Env Config       : $ENV_FILE"
echo
echo "  In-Game Controls (tune to Radio On-U in any vehicle):"
echo "    F3 or Shift+F7      : Open / close Music Player (Navidrome, Starred, Albums, Local)"
echo "    F4                  : Toggle Now Playing HUD + 16-band spectrum visualizer"
echo "    F2 / Shift+F2       : Next / Previous track (also Shift+F8 / Ctrl+F8)"
echo "    Controller          : View+D-Pad Down (Player), View+LB/RB (Prev/Next), View+D-Pad Up (HUD)"
echo
echo "  Quick Commands (from $TARGET_DIR):"
echo "    ./tools/custom-radio.sh import ~/Music/MyMix --normalize --shuffle"
echo "    ./tools/custom-radio.sh navidrome setup https://your-navidrome-server/"
echo "    ./tools/custom-radio.sh navidrome bind \"My Playlist\" --station custom_1 --shuffle"
echo "    ./tools/custom-radio.sh list"
echo "========================================================================"
