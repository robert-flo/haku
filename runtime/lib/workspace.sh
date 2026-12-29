#!/usr/bin/env bash
# Stage 2 PADRE (a) of onboarding: meta-workspace deployment ($WORKSPACE_DIR),
# child repository alignment (via ./pj listo on fresh clone or proyecto.yml /
# clone-repos.sh fallback), and non-fatal check for the .code-workspace file.

set -Eeuo pipefail

# Requires git on PATH before cloning or inspecting repositories.
require_workspace_git() {
  if ! command -v git > /dev/null 2>&1; then
    log_err "No se encontró git en el PATH."
    exit 1
  fi
}

# Parses the `repos:` list from a proyecto.yml manifest into tab-separated
# "dir<TAB>repo<TAB>rama" records using portable POSIX awk (no yq dependency).
parse_workspace_manifest() {
  awk '
    function unquote(v) {
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
      gsub(/^["'\'']|["'\'']$/, "", v)
      return v
    }
    BEGIN { in_repos = 0; dir = ""; repo = ""; rama = "" }
    /^[[:space:]]*repos:[[:space:]]*$/ { in_repos = 1; next }
    in_repos && /^[[:alnum:]_]+:/ { in_repos = 0 }
    in_repos {
      if ($0 ~ /^[[:space:]]*-[[:space:]]*dir:/) {
        if (dir != "") { print dir "\t" repo "\t" rama }
        sub(/^[[:space:]]*-[[:space:]]*dir:[[:space:]]*/, "")
        dir = unquote($0); repo = ""; rama = ""
      } else if ($0 ~ /^[[:space:]]*repo:/) {
        sub(/^[[:space:]]*repo:[[:space:]]*/, "")
        repo = unquote($0)
      } else if ($0 ~ /^[[:space:]]*rama:/) {
        sub(/^[[:space:]]*rama:[[:space:]]*/, "")
        rama = unquote($0)
      }
    }
    END {
      if (dir != "") { print dir "\t" repo "\t" rama }
    }
  '
}

# Runs a command as the invoking user (never root under sudo), honoring DRY_RUN.
run_as_invoker() {
  if [[ $DRY_RUN == "true" ]]; then
    printf '[DRY-RUN] %s\n' "$*"
  else
    as_invoker "$@"
  fi
}

# Stage 2.2: clones the meta-workspace when absent; never pulls an existing
# checkout so local changes are preserved. Sets WORKSPACE_IS_FRESH_CLONE.
ensure_meta_workspace() {
  WORKSPACE_IS_FRESH_CLONE=false

  log_info "Verificando meta-workspace de la flota en ${WORKSPACE_DIR}..."
  if [[ -d "$WORKSPACE_DIR/.git" ]]; then
    log_ok "[✓] ya el meta-workspace ${WORKSPACE_DIR} existe (se conserva sin pull para proteger cambios locales)."
    return 0
  fi

  require_workspace_git
  WORKSPACE_IS_FRESH_CLONE=true
  log_change "[CAMBIO] Clonando meta-repositorio en ${WORKSPACE_DIR}..."
  CHANGES=$((CHANGES + 1))

  if [[ ! -d $ZROOT ]]; then
    run mkdir -p -- "$ZROOT"
  fi
  run_as_invoker git clone "$META_REPO_URL" "$WORKSPACE_DIR"
}

# Loads child repo declarations from proyecto.yml (or origin/HEAD:proyecto.yml)
# into the three caller arrays (dirs, repos, ramas).
load_workspace_manifest_entries() {
  local -n out_dirs="$1"
  local -n out_repos="$2"
  local -n out_ramas="$3"
  local manifest_path="${WORKSPACE_DIR}/${WORKSPACE_MANIFEST_FILE}"
  local d="" r="" b=""

  out_dirs=()
  out_repos=()
  out_ramas=()

  if [[ -f $manifest_path ]]; then
    while IFS=$'\t' read -r d r b; do
      [[ -n $d ]] || continue
      out_dirs+=("$d")
      out_repos+=("$r")
      out_ramas+=("$b")
    done < <(parse_workspace_manifest < "$manifest_path")
  elif [[ -d "$WORKSPACE_DIR/.git" ]] && git -C "$WORKSPACE_DIR" rev-parse --verify origin/HEAD > /dev/null 2>&1; then
    while IFS=$'\t' read -r d r b; do
      [[ -n $d ]] || continue
      out_dirs+=("$d")
      out_repos+=("$r")
      out_ramas+=("$b")
    done < <(git -C "$WORKSPACE_DIR" show "origin/HEAD:${WORKSPACE_MANIFEST_FILE}" 2> /dev/null | parse_workspace_manifest)
  fi
}

# Stage 2.3: initializes child repositories via ./pj listo on a fresh clone,
# or ensures missing child repos on an existing checkout without pulling.
ensure_workspace_child_repos() {
  local -a repo_dirs=() repo_urls=() repo_ramas=()
  local i="" r_dir="" r_repo="" r_rama=""
  local pj_path="${WORKSPACE_DIR}/${WORKSPACE_PJ_CLI}"
  local clone_script="${WORKSPACE_DIR}/${WORKSPACE_CLONE_SCRIPT}"

  # Disable ravn-wt rename-migrate heuristic during bootstrap (rf-2027 transfer).
  export RAVN_WT_NO_RENAME_MIGRATE=1
  log_info "Alineando repositorios hijos en ${WORKSPACE_DIR}..."

  if [[ ${WORKSPACE_IS_FRESH_CLONE:-false} == "true" && ($DRY_RUN == "true" || -x $pj_path) ]]; then
    log_change "[CAMBIO] Inicializando ecosistema ${WORKSPACE_PJ_CLI} en clon nuevo mediante './${WORKSPACE_PJ_CLI} listo'..."
    CHANGES=$((CHANGES + 1))
    run_as_invoker bash -c "cd \"\$1\" && ./\"\$2\" listo" _ "$WORKSPACE_DIR" "$WORKSPACE_PJ_CLI"
    return 0
  fi

  load_workspace_manifest_entries repo_dirs repo_urls repo_ramas
  if ((${#repo_dirs[@]} > 0)); then
    require_workspace_git
    for i in "${!repo_dirs[@]}"; do
      r_dir="${repo_dirs[$i]}"
      r_repo="${repo_urls[$i]}"
      r_rama="${repo_ramas[$i]}"

      if [[ -d "${WORKSPACE_DIR}/${r_dir}/.git" ]]; then
        log_ok "[✓] ya el repositorio '${r_dir}' (${r_repo}) está presente."
      else
        log_change "[CAMBIO] Repositorio faltante: '${r_dir}' (${r_repo} -> rama ${r_rama})..."
        CHANGES=$((CHANGES + 1))
        run_as_invoker git clone -b "$r_rama" "${WORKSPACE_GITHUB_BASE_URL}/${r_repo}.git" "${WORKSPACE_DIR}/${r_dir}"
      fi
    done
    return 0
  fi

  if [[ -x $clone_script ]]; then
    log_change "[CAMBIO] Ejecutando ${WORKSPACE_CLONE_SCRIPT} para alinear repositorios..."
    CHANGES=$((CHANGES + 1))
    run_as_invoker bash -c "cd \"\$1\" && ./\"\$2\"" _ "$WORKSPACE_DIR" "$WORKSPACE_CLONE_SCRIPT"
    return 0
  fi

  if [[ $DRY_RUN == "true" ]]; then
    log_info "[DRY-RUN] Repositorios hijos no disponibles en simulación (no se encontraron ni ${WORKSPACE_MANIFEST_FILE} ni ${WORKSPACE_CLONE_SCRIPT} en ${WORKSPACE_DIR})."
    return 0
  fi

  log_err "No se encontró ni ${WORKSPACE_MANIFEST_FILE} ni ${WORKSPACE_CLONE_SCRIPT} en ${WORKSPACE_DIR}."
  exit 1
}

# Stage 2.4: non-fatal verification that the .code-workspace file exists.
check_workspace_code_file() {
  local code_file="${WORKSPACE_DIR}/${WORKSPACE_CODE_FILE}"

  if [[ -f $code_file ]]; then
    log_ok "[✓] ya existe ${code_file}."
  elif [[ $DRY_RUN == "true" ]]; then
    log_info "[DRY-RUN] ${code_file} no existe; se esperaría tras ./${WORKSPACE_PJ_CLI} listo."
  else
    log_err "Falta ${code_file}. Es del meta-repo: actualizalo (git pull). haku no lo crea; se continúa."
  fi
}
