# Arquitectura de almacenamiento en la nube: `synchub` y Clavis

Esta nota documenta cómo conviven **`synchub`** (sincronización automática de `/z-drive/`), el montaje FUSE de Google Drive (`/z-drive/cloud`) y la integración de **Cloud storage** de **Clavis** (`/Uploads` y `/Backups`), evitando carpetas duplicadas y protegiendo la nube frente a carpetas locales vacías.

---

## 1. Vista general de responsabilidades

| Componente | Qué gestiona | Destino en Google Drive | Mecanismo |
| :--- | :--- | :--- | :--- |
| **`rclone-gdrive-mount.service`** | Acceso bajo demanda a todo Drive en `/z-drive/cloud` (`~/Cloud`) | `gdrive:` | Montaje FUSE (`rclone mount`) |
| **`synchub@idalia.timer`** | Biblioteca multimedia local (`/z-drive/idalia`, ~29–31 GB) | `gdrive:Idalia` | Sync cada 30 min + `hybrid_bootstrap` con `ALMACEN_BTRFS` |
| **`synchub@boveda.timer`** | Bóveda privada cifrada AES-256 (`/z-drive/boveda`) | `gdrive_boveda:` | Sync cada 30 min con escudo de carpeta vacía |
| **Clavis → Upload (`CloudUploadService.qml`)** | Subidas puntuales (arrastrar y soltar en la pestaña *Upload*) | `gdrive:Uploads` | Copia directa desde UI |
| **Clavis → Backups (`RcloneService.qml`)** | Respaldos versionados de carpetas por máquina | `gdrive:Backups/<hostname>/` | `rclone sync --backup-dir ...` |

Todos comparten un único archivo de credenciales y remotos: **`/etc/rclone/rclone.conf`** (expuesto globalmente con `RCLONE_CONFIG=/etc/rclone/rclone.conf` por el paquete `synchub` en `/etc/environment.d/20-rclone.conf`, `/etc/profile.d/20-rclone.sh` y `/etc/fish/conf.d/rclone.fish`).

---

## 2. `synchub` y protección contra borrados accidentales

La configuración declarativa vive en:

- **`dotfiles/.chezmoidata/synchub.yaml`** en `haku` (lista de `timers` y `watchers` activos).
- **`/etc/synchub/targets.d/*.conf`** (paquete `robert-flo/aur-synchub-arch`).
- Binario **`/usr/bin/synchub`** y unidades en `/usr/lib/systemd/system/synchub@{.service,.timer}`.

### Escudo de carpeta vacía (`empty_folder_shield=true`)

Si una carpeta local en `/z-drive/<target>` está vacía (por ejemplo, tras una instalación limpia o un disco sin montar), `synchub`:

1. **Bloquea la sincronización hacia la nube** para impedir que una carpeta vacía borre el contenido remoto.
2. En sesiones **sin TTY** (`systemd`), registra `REPOSO: ESCUDO ACTIVADO` y termina con **exit `0`** para no llenar `systemctl --failed` de falsos errores.
3. En sesiones interactivas o con `--strict`, muestra las instrucciones para sembrar primero con `synchub sync <target> --pull`.

### Restauración híbrida de 3 pasos (`hybrid_bootstrap=true` en `idalia`)

Para evitar descargar ~29–31 GB desde internet en cada instalación o reseteo, `synchub sync idalia --pull` usa el disco externo **`ALMACEN_BTRFS`** (`/run/media/*/ALMACEN_BTRFS`):

1. **Paso 1/3 (local, velocidad SSD/USB):** si `${LOCAL_MOUNT}/idalia` existe y no está vacío, restaura con `rsync` hacia `/z-drive/idalia`.
2. **Paso 2/3 (delta nube):** descarga de `gdrive:Idalia` únicamente lo nuevo o faltante con `rclone sync --skip-links` (y excluyendo los patrones de `/etc/rclone/exclusiones-sync.txt`).
3. **Paso 3/3 (espejo Btrfs + snapshot CoW):** actualiza `${LOCAL_MOUNT}/idalia` y toma un snapshot en `${LOCAL_MOUNT}/.snapshots/`.

Una vez sembrada `/z-drive/idalia`, `synchub@idalia.timer` sale automáticamente de `REPOSO` y sincroniza cada 30 minutos.

> [!NOTE]
> Al ejecutar `synchub` manualmente con `sudo`, pasar `RCLONE_CONFIG=/etc/rclone/rclone.conf` (`sudo env RCLONE_CONFIG=/etc/rclone/rclone.conf synchub ...`), ya que `sudo` suele limpiar esa variable. Los servicios `systemd` ya la fijan en `Environment=RCLONE_CONFIG=/etc/rclone/rclone.conf`.

---

## 3. Clavis: `/Uploads` y `/Backups`

Clavis expone su configuración en *Control Center → Advanced → Cloud storage* (`Modules/ControlCenter/AdvancedPage.qml`):

- **Defaults en código:** `/etc/xdg/quickshell/clavis/Services/UiPreferences.qml` (`cloudUploadRoot: "Uploads"`, `cloudBackupRoot: "Backups"`).
- **Preferencias por usuario:** `~/.config/clavis/ui-preferences.json` (`cloudUploadRoot`, `cloudBackupRoot`).

### Cómo funciona `/Uploads` (`CloudUploadService.qml`)

- Usado por la pestaña **Upload** (*"Drag files or folders here"*).
- Sube archivos o carpetas directamente a `gdrive:<cloudUploadRoot>` (por defecto `gdrive:Uploads`).
- No tiene versionado por host ni timer local.

### Cómo funciona `/Backups` (`RcloneService.qml`)

- Solo respalda **carpetas** (iniciado desde la UI de Clavis).
- Separa los respaldos por equipo (`SystemIdentityService.hostName`) y mantiene historial automático:
  - Espejo vivo: `gdrive:Backups/<hostname>/current/<carpeta>-<hash>`
  - Historial: `gdrive:Backups/<hostname>/versions/<YYYY-MM-DDTHH-MM-SS>/<carpeta>-<hash>`
- Comando subyacente:

  ```bash
  rclone sync <origen> gdrive:Backups/<hostname>/current/<carpeta>-<hash> \
    --backup-dir gdrive:Backups/<hostname>/versions/<timestamp>/<carpeta>-<hash> \
    --create-empty-src-dirs --check-first --stats=1s --stats-log-level=NOTICE --use-json-log
  ```

- Si un archivo se modifica o elimina localmente, **no se pierde en la nube**: la versión anterior se mueve a `versions/<timestamp>/`.

---

## 4. Objetivos retirados de `/z-drive/`

| Objetivo | Estado actual | Motivo |
| :--- | :--- | :--- |
| **`vaughan`** | Solo en nube (`gdrive:vaughan`) y copia fría en `ALMACEN_BTRFS/OLD/vaughan` (~105 GB) | No se descarga ni sincroniza localmente. |
| **`tries`** | Retirado de `synchub.yaml` y `/z-drive/` | El código vive en Git/GitHub (SSoT) y copias puntuales en `ALMACEN_BTRFS`. |
| **`uploads-gracie`** | Retirado de `synchub.yaml`, `/z-drive/` y `gdrive:` | Estaba vacía; unificado en **`/Uploads`** de Clavis. |
