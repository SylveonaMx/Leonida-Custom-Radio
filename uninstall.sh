#!/usr/bin/env bash
set -euo pipefail

# Leonida Custom Radio uninstaller for larp / larp-amd.
# Restores backups created by install.sh and keeps your music & Navidrome cache
# safe unless --purge-config is explicitly passed.

PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TARGET_DIR=""
RADIO_DIR_ARG=""
ENV_FILE_ARG=""
PURGE_CONFIG=0
ASSUME_YES=0

usage() {
  cat <<'EOF'
Leonida Custom Radio Uninstaller

Usage: ./uninstall.sh [options] [target_larp_dir]

Options:
  --target <dir>       Path to your larp / larp-amd folder
  --radio-dir <dir>    Custom radio directory (default: ~/.local/share/larp/custom_radio)
  --env-file <path>    Path to linux.env (default: ~/.config/larp/linux.env)
  --purge-config       Also delete custom_radio playlists/config/cache (DESTRUCTIVE)
  -y, --yes            Non-interactive mode
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGET_DIR="$2"
      shift 2
      ;;
    --radio-dir)
      RADIO_DIR_ARG="$2"
      shift 2
      ;;
    --env-file|--run-conf)
      ENV_FILE_ARG="$2"
      shift 2
      ;;
    --purge-config)
      PURGE_CONFIG=1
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

abspath() {
  if command -v realpath >/dev/null 2>&1; then
    realpath -m "$1"
  else
    python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$1"
  fi
}

if [[ -z "$TARGET_DIR" ]]; then
  for cand in \
    "$PKG_DIR/../larp-amd" \
    "$PKG_DIR/../Larp" \
    "$PKG_DIR/../larp" \
    "$HOME/Documents/GTA/larp-amd" \
    "$HOME/Documents/GTA/Larp" \
    "$HOME/larp-amd" \
    "$HOME/Larp"
  do
    if [[ -d "$cand/linux" ]]; then
      TARGET_DIR="$(abspath "$cand")"
      break
    fi
  done
fi

if [[ -z "$TARGET_DIR" || ! -d "$TARGET_DIR" ]]; then
  if [[ "$ASSUME_YES" -eq 1 || ! -t 0 ]]; then
    echo "error: pass --target <dir> to uninstall from a specific larp directory." >&2
    exit 1
  fi
  read -r -p "Enter path to larp / larp-amd folder: " TARGET_DIR
fi
TARGET_DIR="$(abspath "${TARGET_DIR/#\~/$HOME}")"

restore_bak() {
  local orig="$1"
  local bak="${orig}.pre-custom-radio.bak"
  if [[ -e "$bak" ]]; then
    rm -rf "$orig"
    mv "$bak" "$orig"
    echo "  Restored -> $orig"
  fi
}

restore_bak "$TARGET_DIR/bin/larp.exe"
restore_bak "$TARGET_DIR/bin/shader-replace"
restore_bak "$TARGET_DIR/target/x86_64-pc-windows-msvc/release/larp.exe"
restore_bak "$TARGET_DIR/target/shader-replace"
restore_bak "$TARGET_DIR/linux/run.sh"

ENV_FILE="${ENV_FILE_ARG:-${LARP_LINUX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/larp/linux.env}}"
ENV_FILE="$(abspath "${ENV_FILE/#\~/$HOME}")"

if [[ -x "$TARGET_DIR/tools/custom-radio.sh" ]]; then
  if [[ -f "$ENV_FILE" ]]; then
    "$TARGET_DIR/tools/custom-radio.sh" --env-file "$ENV_FILE" disable || true
  fi
fi

if [[ -f "$TARGET_DIR/tools/custom-radio.sh.pre-custom-radio.bak" ]]; then
  restore_bak "$TARGET_DIR/tools/custom-radio.sh"
elif [[ -f "$TARGET_DIR/tools/custom-radio.sh" && ! -f "$TARGET_DIR/crates/larp-core/src/radio.rs" ]]; then
  rm -f "$TARGET_DIR/tools/custom-radio.sh"
  echo "  Removed -> $TARGET_DIR/tools/custom-radio.sh"
fi

if [[ "$PURGE_CONFIG" -eq 1 ]]; then
  RADIO_DIR="${RADIO_DIR_ARG:-${LARP_CUSTOM_RADIO_DIR:-${LARP_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/larp}/custom_radio}}"
  RADIO_DIR="$(abspath "${RADIO_DIR/#\~/$HOME}")"
  if [[ -d "$RADIO_DIR" ]]; then
    if [[ "$ASSUME_YES" -eq 0 && -t 0 ]]; then
      read -r -p "Delete $RADIO_DIR including playlists and Navidrome cache? [y/N]: " ans
      [[ "${ans:-n}" =~ ^[Yy] ]] && rm -rf "$RADIO_DIR" && echo "  Removed -> $RADIO_DIR"
    else
      rm -rf "$RADIO_DIR"
      echo "  Removed -> $RADIO_DIR"
    fi
  fi
fi

echo "Done. Custom radio backups restored (and LARP_CUSTOM_RADIO disabled in $ENV_FILE)."
