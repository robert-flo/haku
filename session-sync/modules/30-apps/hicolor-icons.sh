#!/usr/bin/env bash
# ==============================================================================
# hicolor-icons.sh (30-apps)
# Rasteriza a 256x256 y 48x48 cualquier Icon= de un .desktop que el tema activo
# no pueda resolver (ej. paquetes que solo traen 1024x1024 fuera del índice
# hicolor), limpiando copias obsoletas y respetando iconos propios del usuario.
# ==============================================================================
set -Eeuo pipefail

ss_module_run() {
  local mode="${1:-sync}"
  local target_home="${SS_HOME:-$HOME}"

  if ! command -v magick > /dev/null 2>&1 || ! python3 -c 'import gi' > /dev/null 2>&1; then
    if [[ $mode == "sync" ]]; then
      printf '==> [hicolor-icons] faltan magick o python-gobject; no rasterizo iconos.\n' >&2
      if [[ ${RF_APPLY_FULL:-0} == "1" ]]; then
        return 1
      fi
    fi
    return 0
  fi

  local data_home="${XDG_DATA_HOME:-$target_home/.local/share}"
  local state_home="${XDG_STATE_HOME:-$target_home/.local/state}"
  local user_hicolor="${RF_HICOLOR_USER_DIR:-$data_home/icons/hicolor}"
  local state_file="${RF_HICOLOR_STATE:-$state_home/haku/hicolor-icons.list}"

  local theme="${RF_HICOLOR_THEME:-}"
  if [[ -z $theme ]] && command -v gsettings > /dev/null 2>&1; then
    theme="$(gsettings get org.gnome.desktop.interface icon-theme 2> /dev/null | tr -d "'" || true)"
  fi
  if [[ -z $theme ]]; then
    if [[ -d /usr/share/icons/MacTahoe-dark ]]; then
      theme="MacTahoe-dark"
    else
      theme="hicolor"
    fi
  fi

  local desktop_dirs="${RF_HICOLOR_DESKTOP_DIRS:-/usr/share/applications:/usr/local/share/applications:$data_home/applications:$data_home/flatpak/exports/share/applications:/var/lib/flatpak/exports/share/applications}"
  local search_roots="${RF_HICOLOR_SEARCH_ROOTS:-/usr/share/icons:/usr/local/share/icons:$target_home/.local/share/icons:/usr/share/pixmaps:$target_home/.local/share/pixmaps:$data_home/flatpak/exports/share/icons:/var/lib/flatpak/exports/share/icons}"

  if [[ $mode == "check" || $mode == "dry-run" ]]; then
    local check_rc=0
    HOME="$target_home" \
      XDG_DATA_HOME="$data_home" \
      RF_HICOLOR_USER_DIR="$user_hicolor" \
      RF_HICOLOR_STATE="$state_file" \
      RF_HICOLOR_THEME="$theme" \
      RF_HICOLOR_DESKTOP_DIRS="$desktop_dirs" \
      RF_HICOLOR_SEARCH_ROOTS="$search_roots" \
      python3 - "$mode" << 'PY' || check_rc=$?
import hashlib
import os
import subprocess
import sys

mode = sys.argv[1]
user_hicolor = os.environ["RF_HICOLOR_USER_DIR"]
state_file = os.environ["RF_HICOLOR_STATE"]
theme_name = os.environ["RF_HICOLOR_THEME"]
desktop_dirs = [p for p in os.environ["RF_HICOLOR_DESKTOP_DIRS"].split(":") if p]
search_roots = [p for p in os.environ["RF_HICOLOR_SEARCH_ROOTS"].split(":") if p]
SIZES = (256, 48)


def managed_path(icon, size):
    return os.path.join(user_hicolor, f"{size}x{size}", "apps", f"{icon}.png")


def read_state():
    state = {}
    if not os.path.isfile(state_file):
        return state
    with open(state_file, encoding="utf-8") as fh:
        for raw in fh:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            icon, _, digest = line.partition("\t")
            if icon:
                state[icon] = digest
    return state


def desktop_icons():
    names = set()
    for directory in desktop_dirs:
        if not os.path.isdir(directory):
            continue
        for fname in os.listdir(directory):
            if not fname.endswith(".desktop"):
                continue
            path = os.path.join(directory, fname)
            icon = None
            in_entry = False
            try:
                with open(path, encoding="utf-8", errors="ignore") as fh:
                    for raw in fh:
                        line = raw.strip()
                        if not line or line.startswith("#"):
                            continue
                        if line.startswith("["):
                            in_entry = line == "[Desktop Entry]"
                            continue
                        if in_entry and line.startswith("Icon="):
                            icon = line.split("=", 1)[1].strip()
                            break
            except OSError:
                continue
            if not icon or icon.startswith("/") or "/" in icon:
                continue
            names.add(icon)
    return names


def index_sources():
    exact = {}
    folded = {}
    for root in search_roots:
        if not os.path.isdir(root):
            continue
        for dirpath, _, files in os.walk(root):
            for fname in files:
                stem, ext = os.path.splitext(fname)
                if ext.lower() not in {".png", ".svg", ".xpm"}:
                    continue
                path = os.path.join(dirpath, fname)
                if path.endswith(".rf-hicolor-hidden"):
                    continue
                exact.setdefault(stem, []).append(path)
                folded.setdefault(stem.lower(), []).append(path)
    return exact, folded


def source_score(path):
    try:
        out = subprocess.check_output(
            ["magick", "identify", "-format", "%w %h", path],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        w, h = out.split()[:2]
        pixels = int(w) * int(h)
    except (subprocess.CalledProcessError, ValueError, OSError):
        pixels = 0
    ext = os.path.splitext(path)[1].lower()
    kind = 1 if ext == ".png" else 0
    return (pixels, kind)


def choose_source(icon, exact, folded):
    paths = exact.get(icon) or folded.get(icon.lower()) or []
    usable = [p for p in paths if os.path.isfile(p)]
    if not usable:
        return None
    return max(usable, key=source_score)


def file_digest(path):
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


if not os.path.isfile(state_file):
    if mode == "dry-run":
        print(f"==> [hicolor-icons] [DRY-RUN] Inicializaría estado en {state_file}.")
        raise SystemExit(0)
    raise SystemExit(1)

state = read_state()
icons = desktop_icons()
exact, folded = index_sources()

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk

theme_obj = Gtk.IconTheme.new()
theme_obj.set_custom_theme(theme_name)

drift = False
for icon, prev_digest in state.items():
    if icon not in icons:
        drift = True
        break
    src = choose_source(icon, exact, folded)
    if src is None or file_digest(src) != prev_digest:
        drift = True
        break
    if not all(os.path.isfile(managed_path(icon, sz)) for sz in SIZES):
        drift = True
        break

if not drift:
    for icon in sorted(icons - set(state)):
        if any(os.path.isfile(managed_path(icon, sz)) for sz in SIZES):
            continue
        if theme_obj.lookup_icon(icon, 48, 0) is None:
            if choose_source(icon, exact, folded) is not None:
                drift = True
                break

if mode == "dry-run":
    print(f"==> [hicolor-icons] [DRY-RUN] drift={drift} ({state_file}).")
    raise SystemExit(0)

raise SystemExit(1 if drift else 0)
PY
    return "$check_rc"
  fi

  local changed=0
  mkdir -p "$user_hicolor/256x256/apps" "$user_hicolor/48x48/apps" "$(dirname "$state_file")"

  local report=""
  report="$(
    HOME="$target_home" \
      XDG_DATA_HOME="$data_home" \
      RF_HICOLOR_USER_DIR="$user_hicolor" \
      RF_HICOLOR_STATE="$state_file" \
      RF_HICOLOR_THEME="$theme" \
      RF_HICOLOR_DESKTOP_DIRS="$desktop_dirs" \
      RF_HICOLOR_SEARCH_ROOTS="$search_roots" \
      python3 - << 'PY'
import hashlib
import os
import subprocess

user_hicolor = os.environ["RF_HICOLOR_USER_DIR"]
state_file = os.environ["RF_HICOLOR_STATE"]
theme_name = os.environ["RF_HICOLOR_THEME"]
desktop_dirs = [p for p in os.environ["RF_HICOLOR_DESKTOP_DIRS"].split(":") if p]
search_roots = [p for p in os.environ["RF_HICOLOR_SEARCH_ROOTS"].split(":") if p]

SIZES = (256, 48)


def managed_path(icon, size):
    return os.path.join(user_hicolor, f"{size}x{size}", "apps", f"{icon}.png")


def read_state():
    state = {}
    if not os.path.isfile(state_file):
        return state
    with open(state_file, encoding="utf-8") as fh:
        for raw in fh:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            icon, _, digest = line.partition("\t")
            if icon:
                state[icon] = digest
    return state


def write_state(state):
    os.makedirs(os.path.dirname(state_file), exist_ok=True)
    tmp = state_file + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write("# haku hicolor icons\n")
        for icon in sorted(state):
            fh.write(f"{icon}\t{state[icon]}\n")
    os.replace(tmp, state_file)


def desktop_icons():
    names = set()
    for directory in desktop_dirs:
        if not os.path.isdir(directory):
            continue
        for fname in os.listdir(directory):
            if not fname.endswith(".desktop"):
                continue
            path = os.path.join(directory, fname)
            icon = None
            in_entry = False
            try:
                with open(path, encoding="utf-8", errors="ignore") as fh:
                    for raw in fh:
                        line = raw.strip()
                        if not line or line.startswith("#"):
                            continue
                        if line.startswith("["):
                            in_entry = line == "[Desktop Entry]"
                            continue
                        if in_entry and line.startswith("Icon="):
                            icon = line.split("=", 1)[1].strip()
                            break
            except OSError:
                continue
            if not icon or icon.startswith("/") or "/" in icon:
                continue
            names.add(icon)
    return names


def lookup_missing(icons):
    import gi

    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk

    theme = Gtk.IconTheme.new()
    theme.set_custom_theme(theme_name)
    missing = []
    for icon in sorted(icons):
        if theme.lookup_icon(icon, 48, 0) is None:
            missing.append(icon)
    return missing


def hide_managed(icons):
    hidden = []
    for icon in icons:
        for size in SIZES:
            path = managed_path(icon, size)
            if os.path.isfile(path):
                hidden_path = path + ".rf-hicolor-hidden"
                os.replace(path, hidden_path)
                hidden.append((path, hidden_path))
    return hidden


def restore_hidden(hidden):
    for path, hidden_path in hidden:
        if os.path.isfile(hidden_path):
            os.replace(hidden_path, path)


def index_sources():
    exact = {}
    folded = {}
    for root in search_roots:
        if not os.path.isdir(root):
            continue
        for dirpath, _, files in os.walk(root):
            for fname in files:
                stem, ext = os.path.splitext(fname)
                if ext.lower() not in {".png", ".svg", ".xpm"}:
                    continue
                path = os.path.join(dirpath, fname)
                if path.endswith(".rf-hicolor-hidden"):
                    continue
                exact.setdefault(stem, []).append(path)
                folded.setdefault(stem.lower(), []).append(path)
    return exact, folded


def source_score(path):
    try:
        out = subprocess.check_output(
            ["magick", "identify", "-format", "%w %h", path],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        w, h = out.split()[:2]
        pixels = int(w) * int(h)
    except (subprocess.CalledProcessError, ValueError, OSError):
        pixels = 0
    ext = os.path.splitext(path)[1].lower()
    kind = 1 if ext == ".png" else 0
    return (pixels, kind)


def choose_source(icon, exact, folded):
    paths = exact.get(icon) or folded.get(icon.lower()) or []
    usable = [p for p in paths if os.path.isfile(p)]
    if not usable:
        return None
    return max(usable, key=source_score)


def file_digest(path):
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def rasterize(src, dest, size):
    extra = []
    if os.path.splitext(src)[1].lower() == ".svg":
        extra = ["-density", "288", "-background", "none"]
    tmp = dest + ".tmp.png"
    subprocess.run(
        [
            "magick",
            *extra,
            src,
            "-thumbnail",
            f"{size}x{size}",
            "-background",
            "transparent",
            "-gravity",
            "center",
            "-extent",
            f"{size}x{size}",
            f"PNG32:{tmp}",
        ],
        check=True,
    )
    os.replace(tmp, dest)


def outputs_current(icon, digest, state):
    if state.get(icon) != digest:
        return False
    for size in SIZES:
        path = managed_path(icon, size)
        if not os.path.isfile(path):
            return False
    return True


def remove_managed(icon):
    removed = False
    for size in SIZES:
        path = managed_path(icon, size)
        if os.path.isfile(path):
            os.remove(path)
            removed = True
    return removed


state = read_state()
icons = desktop_icons()
changed = False

hidden = hide_managed(state)
try:
    missing = set(lookup_missing(icons | set(state)))
finally:
    restore_hidden(hidden)

exact, folded = index_sources()
next_state = {}

for icon in sorted(set(state) | icons):
    ours = icon in state
    dest_exists = any(os.path.isfile(managed_path(icon, size)) for size in SIZES)
    user_owned = dest_exists and not ours

    if icon not in icons or icon not in missing:
        if ours and remove_managed(icon):
            changed = True
            print(f"removed {icon}")
        continue

    if user_owned:
        continue

    source = choose_source(icon, exact, folded)
    if source is None:
        if ours and remove_managed(icon):
            changed = True
            print(f"removed {icon}")
        continue

    digest = file_digest(source)
    if ours and outputs_current(icon, digest, state):
        next_state[icon] = digest
        continue

    for size in SIZES:
        dest = managed_path(icon, size)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        rasterize(source, dest, size)
    next_state[icon] = digest
    changed = True
    print(f"wrote {icon}")

if next_state != state or not os.path.isfile(state_file):
    write_state(next_state)
    if next_state != state:
        changed = True

print("CHANGED" if changed else "UNCHANGED")
PY
  )"

  local line=""
  while IFS= read -r line; do
    case "$line" in
      wrote\ *)
        changed=1
        printf '==> [hicolor-icons] %s/{256x256,48x48}/apps/%s.png\n' "$user_hicolor" "${line#wrote }"
        ;;
      removed\ *)
        changed=1
        printf '==> [hicolor-icons] quité %s\n' "${line#removed }"
        ;;
      CHANGED) changed=1 ;;
    esac
  done <<< "$report"

  if ((changed == 1)); then
    if [[ -f "$user_hicolor/index.theme" ]] && command -v gtk-update-icon-cache > /dev/null 2>&1; then
      gtk-update-icon-cache -q -t -f "$user_hicolor" || true
    elif [[ -f "$user_hicolor/icon-theme.cache" ]]; then
      rm -f "$user_hicolor/icon-theme.cache"
    fi
  fi

  if ((changed == 1)) && [[ ${RF_HICOLOR_SKIP_RELOAD:-0} != "1" ]]; then
    if command -v systemctl > /dev/null 2>&1 && systemctl --user is-active --quiet clavis-shell.service 2> /dev/null; then
      systemctl --user restart clavis-shell.service
      printf '==> [hicolor-icons] clavis-shell.service reiniciado.\n'
    fi
  fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
