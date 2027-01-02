#!/usr/bin/env bash
# ==============================================================================
# agent-mcps.sh (20-agents)
# Sincronizador declarativo e idempotente de MCPs, plugins, catálogo de skills
# y regla cf CLI para los agentes del usuario (SSoT: mcp-servers.json +
# scripts/sync-agent-mcps.py).
# ==============================================================================
set -Eeuo pipefail

_agent_mcps_resolve_pack_dir() {
  if [[ -n ${SS_PACK_DIR:-} && -d ${SS_PACK_DIR} ]]; then
    printf '%s\n' "$SS_PACK_DIR"
  else
    (cd "$(dirname "${BASH_SOURCE[0]}")/../../../dotfiles/packs/20-agents" && pwd -P)
  fi
}

ss_module_run() {
  local mode="${1:-sync}"
  local home="${SS_HOME:-$HOME}"
  local user="${SS_USER:-${USER:-$(id -un)}}"
  local personal_agents="${SS_PERSONAL_AGENTS:-false}"
  local has_owner_pack="${SS_HAS_OWNER_PACK:-false}"
  local pack_dir="" manifest="" sync_script=""
  local cf_rule="When interacting with Cloudflare, use the cf CLI unless the project has a Wrangler configuration file."

  pack_dir="$(_agent_mcps_resolve_pack_dir)"
  manifest="$pack_dir/.chezmoidata/mcp-servers.json"
  sync_script="$pack_dir/scripts/sync-agent-mcps.py"

  if ! command -v python3 > /dev/null 2>&1; then
    printf 'ERROR: python3 no está disponible para sincronizar MCPs.\n' >&2
    return 1
  fi

  local -a sync_args=(--manifest "$manifest" --home "$home" --user "$user")
  if [[ $personal_agents == "true" ]]; then
    sync_args+=(--group personal-agents)
  fi
  if [[ $has_owner_pack == "true" ]]; then
    sync_args+=(--group owner)
  fi

  if [[ $mode == "check" ]]; then
    python3 "$sync_script" "${sync_args[@]}" --check > /dev/null 2>&1 || return 1
    if [[ $personal_agents != "true" ]]; then
      return 0
    fi
    [[ -f "$home/.gemini/AGENTS.md" ]] && grep -Fqx "$cf_rule" "$home/.gemini/AGENTS.md" || return 1
    [[ -f "$home/.config/opencode/AGENTS.md" ]] && grep -Fqx "$cf_rule" "$home/.config/opencode/AGENTS.md" || return 1

    local cf_skills_src="$home/.gemini/config/plugins/cloudflare/skills"
    local agents_skills_dir="$home/.agents/skills"
    if [[ -d $cf_skills_src ]]; then
      local skill_dir="" skill_name="" dest="" current_target="" link="" target=""
      for skill_dir in "$cf_skills_src"/*; do
        [[ -d $skill_dir && -f "$skill_dir/SKILL.md" ]] || continue
        skill_name="$(basename "$skill_dir")"
        dest="$agents_skills_dir/$skill_name"
        if [[ -L $dest ]]; then
          current_target="$(readlink "$dest")"
          if [[ $current_target != "$skill_dir" && $current_target == "$cf_skills_src"/* ]]; then
            return 1
          fi
        elif [[ ! -e $dest ]]; then
          return 1
        fi
      done
      if [[ -d $agents_skills_dir ]]; then
        for link in "$agents_skills_dir"/*; do
          [[ -L $link && ! -e $link ]] || continue
          target="$(readlink "$link")"
          case "$target" in
            "$cf_skills_src"/*) return 1 ;;
          esac
        done
      fi
    fi

    local grok_bin=""
    if [[ -x "$home/.local/bin/grok" ]]; then
      grok_bin="$home/.local/bin/grok"
    elif command -v grok > /dev/null 2>&1; then
      grok_bin="$(command -v grok)"
    fi
    if [[ -n $grok_bin ]] && command -v jq > /dev/null 2>&1; then
      "$grok_bin" plugin list --json 2> /dev/null | jq -e '
        (if type == "array" then .
          elif type == "object" then (.plugins // [])
          else [] end)
        | any(
            .name == "tinyfish"
            or ((.name // "") | test("(^|/)tinyfish$"))
            or ((.id // "") | test("(^|/)tinyfish$"))
          )
      ' > /dev/null 2>&1 || return 1
    fi
    return 0
  fi

  if [[ $mode == "dry-run" ]]; then
    local dry_rc=0
    python3 "$sync_script" "${sync_args[@]}" --check || dry_rc=$?
    if ((dry_rc > 1)); then
      return "$dry_rc"
    fi
    printf '==> [session-sync] [DRY-RUN] Sincronizaría MCPs y reglas de agentes para %s.\n' "$user"
    return 0
  fi

  printf '==> [session-sync] Sincronizando MCPs declarados para %s...\n' "$user"
  python3 "$sync_script" "${sync_args[@]}"

  if [[ $personal_agents != "true" ]]; then
    return 0
  fi

  if ! command -v jq > /dev/null 2>&1; then
    printf 'ERROR: jq no está disponible para verificar plugins de agentes.\n' >&2
    return 1
  fi

  # 1. Grok: plugin tinyfish
  local grok_bin=""
  if [[ -x "$home/.local/bin/grok" ]]; then
    grok_bin="$home/.local/bin/grok"
  elif command -v grok > /dev/null 2>&1; then
    grok_bin="$(command -v grok)"
  fi

  if [[ -n $grok_bin ]]; then
    if "$grok_bin" plugin list --json | jq -e '
      (if type == "array" then .
        elif type == "object" then (.plugins // [])
        else [] end)
      | any(
          .name == "tinyfish"
          or ((.name // "") | test("(^|/)tinyfish$"))
          or ((.id // "") | test("(^|/)tinyfish$"))
        )
    ' > /dev/null; then
      printf '==> [session-sync] Plugin tinyfish de Grok ya instalado.\n'
    else
      local install_err="" install_rc=0
      install_err="$("$grok_bin" plugin install tinyfish --trust 2>&1)" || install_rc=$?
      if ((install_rc != 0)) && grep -Fq 'No marketplace plugin' <<< "$install_err"; then
        printf '%s\n' "$install_err" >&2
        "$grok_bin" plugin marketplace add xai-org/plugin-marketplace
        "$grok_bin" plugin install tinyfish --trust
      elif ((install_rc != 0)); then
        printf '%s\n' "$install_err" >&2
        return "$install_rc"
      else
        printf '%s\n' "$install_err"
      fi
    fi
  elif [[ ${RF_APPLY_FULL:-0} == "1" ]]; then
    printf 'ERROR: grok no está en PATH ni en %s/.local/bin/grok.\n' "$home" >&2
    return 1
  else
    printf '==> [session-sync] Aviso: grok no está en PATH; se omite plugin tinyfish de Grok.\n'
  fi

  # 2. AGY: plugin oficial cloudflare@antigravity-plugins-partners
  local agy_bin=""
  if [[ -x "$home/.local/share/mise/shims/agy" ]]; then
    agy_bin="$home/.local/share/mise/shims/agy"
  elif command -v agy > /dev/null 2>&1; then
    agy_bin="$(command -v agy)"
  elif [[ -x "$home/.local/bin/agy" ]]; then
    agy_bin="$home/.local/bin/agy"
  fi

  if [[ -n $agy_bin ]]; then
    if HOME="$home" "$agy_bin" plugin list --json 2> /dev/null | jq -e '
      (if type == "array" then .
        elif type == "object" then (.plugins // [])
        else [] end)
      | any(.name == "cloudflare")
    ' > /dev/null; then
      printf '==> [session-sync] Plugin cloudflare de AGY ya instalado.\n'
    else
      printf '==> [session-sync] Instalando plugin cloudflare@antigravity-plugins-partners en AGY...\n'
      local agy_err="" agy_rc=0
      agy_err="$(HOME="$home" "$agy_bin" plugin install cloudflare@antigravity-plugins-partners 2>&1)" || agy_rc=$?
      if ((agy_rc == 0)); then
        printf '%s\n' "$agy_err"
      elif grep -Eqi 'unknown marketplace|not logged in|unauthorized|keyring' <<< "$agy_err"; then
        printf '%s\n' "$agy_err" >&2
        printf '==> [session-sync] Aviso: AGY requiere sesión iniciada / keyring desbloqueado para instalar cloudflare@antigravity-plugins-partners; omitiendo sin bloquear session-sync.\n' >&2
      else
        printf '%s\n' "$agy_err" >&2
        return "$agy_rc"
      fi
    fi
  else
    printf '==> [session-sync] Aviso: agy no está en PATH; se omite plugin cloudflare de AGY.\n'
  fi

  # Enlazar skills del plugin Cloudflare en ~/.agents/skills/
  local cf_skills_src="$home/.gemini/config/plugins/cloudflare/skills"
  local agents_skills_dir="$home/.agents/skills"
  if [[ -d $cf_skills_src ]]; then
    mkdir -p "$agents_skills_dir"
    local linked_cf=0 skill_dir="" skill_name="" dest="" current_target="" link="" target=""
    for skill_dir in "$cf_skills_src"/*; do
      [[ -d $skill_dir && -f "$skill_dir/SKILL.md" ]] || continue
      skill_name="$(basename "$skill_dir")"
      dest="$agents_skills_dir/$skill_name"
      if [[ -L $dest ]]; then
        current_target="$(readlink "$dest")"
        if [[ $current_target == "$skill_dir" ]]; then
          continue
        fi
        if [[ $current_target != "$cf_skills_src"/* ]]; then
          continue
        fi
      elif [[ -e $dest ]]; then
        continue
      fi
      ln -sfn "$skill_dir" "$dest"
      linked_cf=$((linked_cf + 1))
    done
    for link in "$agents_skills_dir"/*; do
      [[ -L $link && ! -e $link ]] || continue
      target="$(readlink "$link")"
      case "$target" in
        "$cf_skills_src"/*) rm -f -- "$link" ;;
      esac
    done
    if ((linked_cf > 0)); then
      printf '==> [session-sync] Enlazadas %d skills de Cloudflare en %s.\n' "$linked_cf" "$agents_skills_dir"
    else
      printf '==> [session-sync] Skills de Cloudflare ya enlazadas en %s.\n' "$agents_skills_dir"
    fi
  fi

  # 3. Enlazar catálogo local de skills empaquetado (rf-agent-skills)
  if [[ ${HAKU_SESSION_SYNC_SKIP_SYSTEM_SKILLS:-false} != "true" ]] &&
    [[ -x "/usr/bin/rf-skills-link" && -d "/usr/share/rf-skills/skills" ]]; then
    HOME="$home" /usr/bin/rf-skills-link --source /usr/share/rf-skills/skills > /dev/null 2>&1 || true
  fi

  # 4. Regla oficial de cf CLI en AGENTS.md de usuario (idempotente)
  local target_md=""
  for target_md in "$home/.gemini/AGENTS.md" "$home/.config/opencode/AGENTS.md"; do
    if [[ -f $target_md ]] && grep -Fqx "$cf_rule" "$target_md"; then
      continue
    fi
    mkdir -p "$(dirname "$target_md")"
    if [[ -s $target_md ]]; then
      printf '\n%s\n' "$cf_rule" >> "$target_md"
    else
      printf '%s\n' "$cf_rule" > "$target_md"
    fi
    printf '==> [session-sync] Regla de cf CLI añadida en %s.\n' "$target_md"
  done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  ss_module_run "${1:-sync}"
fi
