# Guía del Makefile (`haku`)

Esta guía explica **cómo se trabaja con el `Makefile` de `haku`** y con el comando **`dots`**. Si acabas de llegar al repositorio, empieza por el flujo diario y usa las tablas de referencia al final como consulta rápida.

---

## 1. Tres ideas clave antes de ejecutar nada

1. **Copia canónica (`/z/haku`) vs. clon de trabajo (`$(CURDIR)`):**
   - `make morning` y `make pull` usan la copia de producción en **`/z/haku`** (`HAKU_CANONICAL_DIR`, con fallback a `$(CURDIR)` si `/z/haku/.git` no existe). `make pull` actualiza ambos con `git pull --ff-only`.
   - `make status`, `make diff`, `make lose`, `make safe`, `make apply`, `make root` y `make managed` operan sobre **`$(CURDIR)`**, pensado para probar cambios en tu worktree o rama antes de llevarlos a `main` y `/z/haku`.
   - Desde cualquier directorio puedes usar el atajo **`dots`** (`~/.local/bin/dots`), que siempre apunta a `/z/haku` (o a `HAKU_DIR`).
2. **Arquitectura multi-pack (`profiles.yaml`):**
   - En `haku` ya no existe un único árbol monolítico con `.chezmoiignore`. Cada usuario tiene su perfil, shell y lista ordenada de packs declarados en `dotfiles/.chezmoidata/profiles.yaml` (`00-core`, `shell-*`, `wm-*`, `10-cli`, `20-agents`, `30-apps`, `40-owner`).
   - Puedes inspeccionar tu matriz de packs en cualquier momento con `make profile-show` o `make profile-show USER=all`, y acotar cualquier target diario a un solo pack con `PACK=<nombre>` (por ejemplo `make diff PACK=30-apps`).
3. **`DRY_RUN=1` y comportamiento por defecto de `make apply`:**
   - Los targets de convergencia soportan `DRY_RUN=1` para previsualizar qué harían sin modificar el sistema.
   - `make apply` ejecuta un **apply completo por defecto**: solicita `sudo` una vez (con keepalive que muere al terminar), reconcilia el plano de sistema (`assets/packages.json` + `system-extras`) y aplica los packs del usuario con `--force`. Si quieres aplicar solo al `$HOME` sin riesgo de pisar ediciones locales, usa **`make safe`**.

---

## 2. Flujo de trabajo diario

### Paso 1: Revisar el estado al iniciar (`make morning` o `dots morning`)

```bash
make morning
# o desde cualquier carpeta:
dots morning
```

Muestra un tablero de solo lectura con:

- Rama/commit de `/z/haku` y drift frente a `origin/main` (`ahead` / `behind`).
- Usuario, perfil y packs activos resueltos desde `profiles.yaml`.
- Estado de `sudo` (`yes` / `no`).
- **`lose:`** archivos de tu `$HOME` que un `apply` sobrescribiría o eliminaría.
- **`scripts:`** hooks `run_onchange_*` / `run_after_*` que se volverían a ejecutar.

### Paso 2: Inspeccionar cambios exactos (`status`, `diff`, `lose`)

```bash
make status              # Drift corto por pack (M, D, A, R)
make diff                # Diff completo contra $HOME (usa hunk pager si está instalado)
make diff PACK=30-apps   # Diff acotado a un único pack
make lose                # Lista archivos del $HOME que se pisarían (sale 0 si chezmoi funciona)
```

### Paso 3: Traer cambios del remoto sin tocar tu `$HOME` (`make pull`)

```bash
make pull DRY_RUN=1   # Previsualizar
make pull             # git pull --ff-only en /z/haku y en el clon actual
```

### Paso 4: Aplicar cambios (`dots`, `make safe`, `make root`, `make apply`)

- **Atajo diario desde cualquier ruta (`dots`):**

  ```bash
  dots                 # Actualiza /z/haku (--ff-only) y aplica tus packs con --force
  dots --no-pull       # Aplica tus packs sin hacer pull
  dots --dry-run       # Previsualiza sin tocar red ni archivos
  dots apply           # Ejecuta make apply completo (sudo + sistema + packs)
  dots safe            # Aplica tus packs solo si lose está vacío
  ```

- **Aplicar al `$HOME` solo si no pierdes ediciones locales (`make safe`):**

  ```bash
  make safe
  make safe PACK=10-cli
  ```

  Ejecuta `lose` primero. Si detecta archivos locales con cambios que se pisarían, se detiene sin aplicar.

- **Aplicar solo el plano de sistema (`make root`):**

  ```bash
  make root DRY_RUN=1   # Previsualizar
  make root             # Reconcilia packages.json y system-extras; no toca tu $HOME
  ```

- **Apply completo (`make apply`):**

  ```bash
  make apply DRY_RUN=1  # Previsualizar sin pedir sudo ni tocar estado
  make apply            # Sudo una vez + sistema + packs con --force
  ```

---

## 3. Instalación multiusuario y baja de cuentas

Ejecuta `make install` (PADRE) o `make install-hija` desde el usuario puente `omarchy`. Ambos convergen el plano de sistema y los packs de todos los perfiles con `enabled: true` en `dotfiles/.chezmoidata/profiles.yaml`. Prepara el acceso a GitHub y a `sudo` no interactivo antes de empezar; el instalador no solicita credenciales.

Usa `make install DRY_RUN=1` para ver qué perfiles entrarían en la convergencia. Cuando no hay una sesión gráfica activa para un perfil, se aplican sus archivos sin ejecutar sus hooks; puedes completar los hooks con `make apply` desde su sesión gráfica.

`guest`, `sandbox` y `niri-upstream` restauran los archivos de su perfil al iniciar sesión desde semillas locales generadas por `make install`, sin leer el checkout ni ejecutar hooks de packs. `guest` usa RAM y `sandbox` requiere Btrfs en `/home`. Si `sandbox` aún tiene un directorio normal, se conserva como `/home/sandbox.pre-amnesic` al convertirlo.

`make profile-show` muestra qué perfiles están habilitados. Deshabilitar un perfil no borra su cuenta ni su `HOME`: tanto `profile-show` como `make install` avisan si aún existe una cuenta local y muestran su uso de disco si se puede medir. Volver a activar `alexsh` habilita su instalador dedicado.

Para retirar una cuenta:

1. Deshabilita su perfil si no quieres que la siguiente instalación vuelva a crearlo.
2. Ejecuta `make remove-user-init` una sola vez en un terminal. Guarda el hash de una contraseña independiente en `/etc/haku/remove-user.hash` (`root:root`, `0600`).
3. Cierra las sesiones de la cuenta y ejecuta `make remove-user USER=<usuario>` en un terminal. Ingresa la contraseña y revisa el espacio ocupado antes de confirmar escribiendo el nombre de la cuenta.

La baja es irreversible y no permite borrar la cuenta invocadora. No usa credenciales del entorno y rechaza la entrada o salida redirigida. Es una barrera operativa contra borrados accidentales, no un control de acceso contra quien ya tiene acceso a `root`.

---

## 4. Flujo al hacer cambios en el repositorio

Cuando editas packs, scripts, `assets/packages.json` o `make/*.mk` en una rama o worktree:

1. **Diagnostica el host y revisa tu matriz de perfiles:**

   ```bash
   make doctor
   make profile-show USER=all
   ```

2. **Corre la suite de calidad y verificación:**

   ```bash
   make verify           # Ejecuta make lint (pre-commit, markdownlint, shfmt, shellcheck) + make test
   make packages-check   # Valida esquema JSON, duplicados y ausencia de paquetes hypr*-git
   ```

   Si necesitas autoformatear scripts o markdown antes de commitear:

   ```bash
   make format
   ```

3. **Prueba en seco y revisa el estado de Git:**

   ```bash
   make apply DRY_RUN=1
   make git-status
   ```

4. **Valida en entorno aislado (opcional, para cambios de sistema o instalación):**

   ```bash
   make docker-test
   make test-idempotence
   ```

5. **Publica siguiendo el flujo del repo:**
   PR a `dev` (CI verde) → PR de release a `main` → sincroniza `/z/haku` con `make pull` y aplica con `dots` o `make safe`.

---

## 5. Referencia rápida de targets

Puedes listar el catálogo en vivo desde la terminal con `make help`.

### Día a día (`make/daily.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make morning` | Tablero de solo lectura: commit vs `origin/main`, perfil, packs, `sudo`, `lose` y `scripts` | No (hace `git fetch`) |
| `make lose` | Lista archivos de `$HOME` que un `apply` pisaría (`PACK=<p>`) | No |
| `make pull` | `git pull --ff-only` en `/z/haku` y en el clon actual | Sí (`DRY_RUN=1`) |
| `make safe` | Corre `lose` y aplica packs del usuario solo si no hay pérdida (`PACK=<p>`) | Sí (`DRY_RUN=1`) |
| `make root` | Ejecuta solo etapas de sistema (`packages.json` + `system-extras`); no toca `$HOME` | Sí (`DRY_RUN=1`) |

### Dotfiles multi-pack (`make/dotfiles.mk` y `make/profiles.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make status` | Muestra drift por pack para el usuario actual (`PACK=<p>`) | No |
| `make diff` | Muestra diff completo por pack contra `$HOME` (`PACK=<p>`; usa `hunk` si existe) | No (`DRY_RUN=1`) |
| `make apply` | Apply completo: `sudo` una vez + `--force` (sistema + packs del usuario; `PACK=<p>`) | Sí (`DRY_RUN=1`) |
| `make managed` | Lista archivos y symlinks gestionados por pack (`PACK=<p>`) | No |
| `make ignored` | Lista rutas ignoradas por pack (`PACK=<p>`) | No |
| `make profile-show` | Muestra perfil, shell, sesión SDDM y packs activos (`USER=<u>\|all`) | No |

### Paquetes SSoT (`make/packages.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make packages-check` | Valida `assets/packages.json` (JSON, canales, duplicados, sin `hypr*-git`) | No |
| `make packages-summary` | Cuenta paquetes por canal (`official`, `personal`, `aur`, total) | No |
| `make packages-missing` | Lista paquetes declarados que no están instalados localmente | No |
| `make packages-sync` | Reconcilia paquetes faltantes, Java 21 y `wallpaper-collection` | Sí (`DRY_RUN=1`) |
| `make stack-update` | Ejecuta `/usr/bin/rf-stack-update` (actualización integral del stack) | Sí |

### Navegadores y Electron (`make/browser.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make browser-flags-check` | Verifica que cada flag de `BROWSER_FLAGS` exista en `BROWSER_BIN` | No |
| `make browser-flags-check-all` | Valida todos los archivos `*-flags.conf` contra sus binarios instalados | No |
| `make browser-bench` | Mide rendimiento (decode, CPU, typing, estabilidad) en un perfil temporal (~60 s) | No (perfil temporal) |
| `make electron-bench` | Mide una app Electron/CEF (`ELECTRON_APP=code`) vía su wrapper (~30 s) | No (perfil temporal) |

### Calidad, hooks, diagnóstico y Git (`make/quality.mk`, `make/hooks.mk`, `make/doctor.mk`, `make/git.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make hooks-install` | Verifica `pre-commit`, `shfmt`, `shellcheck` e instala los hooks del repo | Sí (`DRY_RUN=1`) |
| `make repository-bootstrap` | Alias de arranque del repo (instala Quality Gate local) | Sí |
| `make format` | Aplica reglas de formato al repositorio | Sí |
| `make lint` | Audita higiene de archivos, Markdown (`markdownlint-cli2`) y shell (`shfmt`/`shellcheck`) | No |
| `make test` | Ejecuta la suite de pruebas en `tests/cases/*.sh` (incluyendo render de packs y duos) | No |
| `make verify` | Ejecuta `make lint` y `make test` en secuencia | No |
| `make doctor` | Diagnóstico integral (Nyxuri, Clavis, SDDM, Java/Android, Sudoers, Dotfiles, Timers) | No |
| `make git-status` | Muestra rama actual, drift vs `origin/main`, worktree y últimos commits | No |

### Instalación, convergencia y regeneración de usuarios (`make/install.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make install` / `make install-padre` | Preflight + instalación completa rol `PADRE` | Sí (`DRY_RUN=1`) |
| `make install-hija` | Preflight + instalación completa rol `HIJA` | Sí (`DRY_RUN=1`) |
| `make install-as` | Ejecuta `make install` como `USER=<usuario>` (E2E bare-metal) | Sí (`DRY_RUN=1`) |
| `make install-clavis` / `make install-clavis-fast` | Convergencia completa o rápida (`--clavis-only`) para `niri` | Sí (`DRY_RUN=1`) |
| `make install-alexsh` | Converge perfil `alexsh` (`--alexsh-only`) | Sí (`DRY_RUN=1`) |
| `make converge` / `make audit` | Ejecuta o audita en seco las capas opt-in `01–07` de `workstation-converge` | `converge`: Sí / `audit`: No |
| `make test-idempotence` | Verifica idempotencia estricta en dry-run | No |
| `make regen-user` / `make regen-test-users` | Regenera el home de `USER=<u>` o todos los `disposable_users` conservando UID/GID | Sí (`DRY_RUN=1`) |

### Ecosistema operativo (`make/forks.mk`, `make/sync.mk`, `make/sandbox.mk`, `make/secrets.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make forks` / `make forks-audit` / `make forks-sync` | Estado, auditoría y sincronización upstream vía `forkhub` | `forks-sync`: Sí |
| `make sync` / `make sync-status` | Sincroniza o consulta `/z-drive` y nube vía `synchub` | `sync`: Sí |
| `make sandbox-status` / `make sandbox-reset` | Estado del subvolumen Btrfs o rollback de fábrica del sandbox | `sandbox-reset`: Sí |
| `make secrets` / `make lock-secrets` / `make test-secrets` | Desbloquea, recifra o verifica el bundle vía `aur-secrets` | `secrets`/`lock-secrets`: Sí |

### Docker (`make/docker.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make docker-build` | Construye la imagen local Arch con `systemd` | Sí (imagen local) |
| `make docker-run` | Arranca el sandbox en contenedor y abre una shell de prueba | No (contenedor efímero) |
| `make docker-test` | Ejecuta las pruebas E2E de dotfiles en un contenedor limpio | No (contenedor efímero) |
| `make docker-clean` / `make docker-clean-all` | Elimina la imagen gestionada o todas las imágenes locales de prueba | Sí |

### Sitio web (`make/website.mk`)

| Target | Qué hace | ¿Muta? |
| :--- | :--- | :--- |
| `make website` | Muestra el catálogo completo de `website/Makefile` | No |
| `make website-doctor` | Audita el entorno de desarrollo del sitio web | No |
| `make website-install` | Instala dependencias `npm` y Daybook CLI | Sí |
| `make website-og` | Instala Playwright y Chromium (`OG_FLAGS=...`) | Sí |
| `make website-build` | Construye el vault en `website/public/` (`VERBOSE=1`) | Sí |
| `make website-serve` | Previsualiza el sitio estático (`ADDR=host:port`) | No |
| `make website-dev` | Levanta `wrangler dev` local (`DEV_PORT=...`) | No |
| `make website-version` | Imprime la versión instalada de Daybook CLI | No |
| `make website-clean` | Elimina `website/public/` | Sí |
| `make website-up` | Encadena `doctor` → `install` → `og` → `build` → `dev` | Sí |
| `make website-test` | Ejecuta `test:worker` y `test:runtime` del sitio | No |
| `make website-verify` | Construye el sitio y ejecuta todas las pruebas web | Sí (build) |
| `make website-migrate` | Aplica migraciones D1 remotas (requiere `CONFIRM=1`) | Sí (remoto) |
| `make website-deploy` | Aplica migraciones D1 y despliega el Worker (requiere `CONFIRM=1`) | Sí (remoto) |

---

## 6. Variables útiles

- `DRY_RUN=1`: Previsualiza comandos sin modificar archivos ni ejecutar cambios.
- `PACK=<nombre>`: Limita `status`, `diff`, `lose`, `safe`, `apply` o `managed` a un único pack (ej. `PACK=30-apps`).
- `USER=<usuario>|all`: Selecciona usuario en `make profile-show`, `make install-as` o `make regen-user`.
- `HAKU_CANONICAL_DIR=/ruta/a/haku`: Sobrescribe la ruta canónica por defecto (`/z/haku`) para `morning` y `pull`.
- `BROWSER_FLAGS=...` / `BROWSER_BIN=...` / `ELECTRON_APP=...`: Selecciona flags y binario para `browser-flags-check`, `browser-bench` y `electron-bench`.
- `CONFIRM=1`: Requerido por `website-migrate` y `website-deploy` para acciones remotas en producción.
