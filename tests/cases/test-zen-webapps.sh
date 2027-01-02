#!/usr/bin/env bash
# Las webapps en Zen por contenedores son solo del perfil clavis.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK="$REPO_ROOT/dotfiles/packs/30-apps"
SCRIPT60="$REPO_ROOT/session-sync/modules/30-apps/zen-containers.sh"
SCRIPT61="$REPO_ROOT/session-sync/modules/30-apps/zen-webapp-shortcuts.sh"

PASS_COUNT=0
FAIL_COUNT=0
pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '  [PASS] %s\n' "$1"
}
fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '  [FAIL] %s\n' "$1" >&2
}
check() {
  local d="$1"; shift
  if "$@" > /dev/null 2>&1; then pass "$d"; else fail "$d"; fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# Aislar del XDG_CONFIG_HOME del host (si no, el módulo toca el Zen real).
unset XDG_CONFIG_HOME || true

cp "$SCRIPT60" "$WORK/zen-containers.sh"
cp "$SCRIPT61" "$WORK/zen-webapp-shortcuts.sh"
check "zen-containers pasa bash -n" bash -n "$WORK/zen-containers.sh"
check "zen-webapp-shortcuts pasa bash -n" bash -n "$WORK/zen-webapp-shortcuts.sh"

for r in "$SCRIPT60" "$SCRIPT61"; do
  if grep -qE 'pacman|yay|sudo|/etc/|/opt/|/usr/' <<< "$(grep -v '^[[:space:]]*#!' "$r")"; then
    fail "autocontencion: $r toca el sistema"
    exit 1
  fi
done
pass "scripts autocontenidos (sin pacman, yay, sudo ni rutas de sistema)"
check "sin rutas /home/" [ -z "$(grep -F '/home/' "$SCRIPT60" "$SCRIPT61" || true)" ]

export HOME="$WORK/home-omarchy"
mkdir -p "$HOME"
SS_HOME="$HOME" SS_SHELL_TYPE="omarchy" SS_PACK_DIR="$PACK" bash "$SCRIPT60" > /dev/null 2>&1
SS_HOME="$HOME" SS_SHELL_TYPE="omarchy" SS_PACK_DIR="$PACK" bash "$SCRIPT61" > /dev/null 2>&1
check "omarchy no crea .desktop" [ -z "$(ls "$HOME/.local/share/applications" 2> /dev/null || true)" ]
check "omarchy no crea .zen" [ ! -d "$HOME/.zen" ]

export HOME="$WORK/home-clavis"
mkdir -p "$HOME/.zen/profile.default"
cat > "$HOME/.zen/profiles.ini" << 'INI'
[Profile0]
Name=Default
IsRelative=1
Path=profile.default
Default=1
INI
printf '%s\n' '{"version":4,"lastUserContextId":1,"identities":[{"userContextId":1,"publicLabel":"Personal","icon":"fingerprint","color":"blue","accessKey":null}]}' > "$HOME/.zen/profile.default/containers.json"

SS_HOME="$HOME" SS_SHELL_TYPE="clavis" SS_PACK_DIR="$PACK" bash "$SCRIPT60" > /dev/null
SS_HOME="$HOME" SS_SHELL_TYPE="clavis" SS_PACK_DIR="$PACK" bash "$SCRIPT61" > /dev/null

check "el contenedor preexistente sobrevive" grep -q '"publicLabel": "Personal"' "$HOME/.zen/profile.default/containers.json"
check "8 identidades tras la fusion" [ "$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["identities"]))' "$HOME/.zen/profile.default/containers.json")" = "8" ]
cuenta=0
for f in "$HOME/.local/share/applications"/*.desktop; do [[ -f "$f" ]] && cuenta=$((cuenta + 1)); done
check "7 .desktop generados" [ "$cuenta" = "7" ]
check "Exec apunta a ext+container" grep -q 'ext+container:name=WhatsApp ThePrimeagen&url=https://web.whatsapp.com/' "$HOME/.local/share/applications/whatsapp-theprimeagen.desktop"
check "el icono apunta a la copia de chezmoi" grep -q 'icons/whatsapp.png' "$HOME/.local/share/applications/whatsapp-theprimeagen.desktop"
check "fuente del icono presente en el repo" [ -f "$PACK/dot_local/share/applications/icons/whatsapp.png" ]

SS_HOME="$HOME" SS_SHELL_TYPE="clavis" SS_PACK_DIR="$PACK" bash "$SCRIPT60" > /dev/null
check "segunda corrida sin duplicados" [ "$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["identities"]))' "$HOME/.zen/profile.default/containers.json")" = "8" ]

# --- XDG ~/.config/zen + [Install*] (Zen 1.25b Version=2) ---
export HOME="$WORK/home-xdg"
unset RF_ZEN_HOME || true
mkdir -p "$HOME/.config/zen/43dkstwa.Default (release)" "$HOME/.config/zen/j0flpprl.Default Profile" "$HOME/.zen/legacy.Default"
cat > "$HOME/.config/zen/profiles.ini" << 'INI'
[InstallDEADBEEF]
Default=43dkstwa.Default (release)
Locked=1

[Profile0]
Name=Default (release)
IsRelative=1
Path=43dkstwa.Default (release)

[Profile1]
Name=Default Profile
IsRelative=1
Path=j0flpprl.Default Profile
Default=1

[General]
StartWithLastProfile=1
Version=2
INI
printf '%s\n' '{"version":4,"lastUserContextId":0,"identities":[]}' > "$HOME/.config/zen/43dkstwa.Default (release)/containers.json"
printf '%s\n' '{"version":4,"lastUserContextId":0,"identities":[]}' > "$HOME/.config/zen/j0flpprl.Default Profile/containers.json"

out_xdg="$(SS_HOME="$HOME" SS_SHELL_TYPE="clavis" SS_PACK_DIR="$PACK" bash "$SCRIPT60")"
check "detecta ~/.config/zen por XDG" grep -q "$HOME/.config/zen/43dkstwa.Default (release)/containers.json" <<< "$out_xdg"
check "[Install*] Locked=1 gana a Profile Default=1" [ "$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["identities"]))' "$HOME/.config/zen/43dkstwa.Default (release)/containers.json")" = "7" ]
check "[Install*] no escribe en el perfil vacio" [ "$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["identities"]))' "$HOME/.config/zen/j0flpprl.Default Profile/containers.json")" = "0" ]

# --- Override explicito RF_ZEN_HOME gana aunque exista ~/.config/zen ---
export HOME="$WORK/home-override"
mkdir -p "$HOME/.config/zen/xdg.Default" "$HOME/custom-zen/override.Default"
cat > "$HOME/.config/zen/profiles.ini" << 'INI'
[Profile0]
Name=xdg
IsRelative=1
Path=xdg.Default
Default=1
INI
cat > "$HOME/custom-zen/profiles.ini" << 'INI'
[Profile0]
Name=override
IsRelative=1
Path=override.Default
Default=1
INI
printf '%s\n' '{"version":4,"lastUserContextId":0,"identities":[]}' > "$HOME/custom-zen/override.Default/containers.json"
printf '%s\n' '{"version":4,"lastUserContextId":0,"identities":[]}' > "$HOME/.config/zen/xdg.Default/containers.json"

export RF_ZEN_HOME="$HOME/custom-zen"
out_override="$(SS_HOME="$HOME" SS_SHELL_TYPE="clavis" SS_PACK_DIR="$PACK" bash "$SCRIPT60")"
check "RF_ZEN_HOME override gana a ~/.config/zen" grep -q "$HOME/custom-zen/override.Default/containers.json" <<< "$out_override"
check "override no toca ~/.config/zen" [ "$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["identities"]))' "$HOME/.config/zen/xdg.Default/containers.json")" = "0" ]
unset RF_ZEN_HOME

# --- XDG_CONFIG_HOME custom + XDG gana solo con *.Default* (sin profiles.ini) ---
export HOME="$WORK/home-xdg-custom"
export XDG_CONFIG_HOME="$WORK/xdg-custom-config"
mkdir -p "$XDG_CONFIG_HOME/zen/solo.Default (release)" "$HOME/.zen/legacy.Default"
printf '%s\n' '{"version":4,"lastUserContextId":0,"identities":[]}' > "$XDG_CONFIG_HOME/zen/solo.Default (release)/containers.json"
out_custom="$(SS_HOME="$HOME" SS_SHELL_TYPE="clavis" SS_PACK_DIR="$PACK" bash "$SCRIPT60")"
check "respeta XDG_CONFIG_HOME custom sin profiles.ini" grep -q "$XDG_CONFIG_HOME/zen/solo.Default (release)/containers.json" <<< "$out_custom"
unset XDG_CONFIG_HOME

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
