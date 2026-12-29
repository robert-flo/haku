---
date: 2026-12-28
updated: 2026-12-28
lang: en_US
tags: [runbook, ai-workflows, agy, grok-bot]
summary: Cómo delegar un issue desde Grok Bot a un agente agy en la PC de Roberto con pj-trio y herdr, y acompañarlo hasta el merge.
draft: false
toc: true
---

> [!NOTE]
> Índice: [[notes/ai-workflows/MOC ai-workflows|AI workflows]]. Flujo vecino: [[notes/ai-workflows/grokbot-a-pine|Delegar de Grok Bot a Pine]].

## Qué es y cuándo usarlo

Grok Bot escribe un ticket como issue de GitHub. En la PC, `pj-trio` abre un workspace de herdr con un agente agy (Antigravity CLI) y le pasa el arranque. El agente lee el issue, trabaja en su propio worktree, abre el PR y, si el issue lo autoriza, lo mergea.

Usalo para tareas acotadas que un solo agente puede llevar de punta a punta, por ejemplo un bloque de la migración a haku. Grok Bot no programa: escribe el ticket, lanza, supervisa y le pasa a Roberto las decisiones.

```mermaid
flowchart TD
  R[Roberto pide el trabajo] --> T[Grok Bot escribe el issue con ready-for-agent]
  T --> L[pj-trio start --oneshot --kind agy]
  L --> V{herdr agent list: ¿working?}
  V -- no --> D[Destrabar diálogo o aviso y reenviar el arranque]
  D --> V
  V -- sí --> W[agy trabaja en su worktree]
  W --> S{¿El issue pide diseño antes?}
  S -- sí --> OK[Diseño /show-me en el issue y OK de Roberto]
  OK --> W
  S -- no --> PR[PR según la política del repo]
  W --> PR
  PR --> C[pj-trio close]
```

## Requisitos

- Acceso a la PC de Roberto, donde corren `pj-trio`, `herdr`, `agy`, `ravn-wt` y `gh`.
- El servidor de herdr corriendo.
- El meta proyecto clonado en `/z-home-repos/HR-HAKU`.
- El repo de código clonado con `ravn-wt`.

## Pasos

### 1. Escribir el ticket

1. Creá un issue en GitHub, en español, con la etiqueta `ready-for-agent`.
2. Poné el alcance, lo que no debe tocar y cómo se verifica.
3. Agregá al final una sección `## Notas de flujo` con la política de merge del repo y la ruta del worktree.

Por qué: el arranque que arma `pj-trio` para el agente OS trae reglas propias (por ejemplo, merge con squash). Si contradicen el issue, mandan las reglas del issue. Por eso el issue las dice explícitas.

Ejemplo de `## Notas de flujo` para haku:

```markdown
## Notas de flujo

- Rama desde `dev`; PR contra `dev`; merge con merge commit (`gh pr merge --merge --delete-branch`), nunca squash, y nunca tocar `main`.
- Worktrees con `ravn-wt` en `/z-home-repos/repos/robert-flo/haku/<rama>`.
- Commits como `Roberto Flores <25asab015@ujmd.edu.sv>` sin trailers.
- Si hay puerta de diseño, publicá el diseño de `/show-me` como comentario en este issue y esperá el OK de Roberto antes de implementar.
```

Para los demás repos, la política habitual es squash: `gh pr merge --squash --delete-branch`. Los worktrees van bajo `/z-home-repos/repos/<owner-o-repo>/<rama>`, creados con `ravn-wt`, nunca con `git worktree add` a mano.

Para los bloques de la migración del onboard, el cuerpo del ticket sale de la plantilla `prompt_migracion_04` de Notion, llenando `{{N}}`, `{{TITULO}}`, `{{LINEAS}}` y `{{OBJETIVO}}`. Esa plantilla no trae `## Notas de flujo`: agregala vos.

> Cómo comprobar que funcionó: `gh issue view <n> -R <owner/repo> --json labels,body` muestra `ready-for-agent` y la sección `## Notas de flujo` con la política y la ruta correctas.

### 2. Probar el lanzamiento sin ejecutar

Desde el meta proyecto:

```bash
cd /z-home-repos/HR-HAKU
pj-trio start --dry-run --oneshot --kind agy HR-HAKU <n> --repo <miembro-o-ruta> --ticket-repo <owner/repo> --base dev
```

- `--repo`: el repo donde trabaja el agente.
- `--ticket-repo`: el repo de GitHub donde vive el issue, si no es el mismo.
- `--base dev`: en haku, el worktree sale de `origin/dev` y el PR va contra `dev`. En repos sin `dev`, omitilo.

> Cómo comprobar que funcionó: el dry-run muestra el workspace, el agente y el repo esperados, y no abre nada.

### 3. Lanzar

```bash
cd /z-home-repos/HR-HAKU
pj-trio start --oneshot --kind agy HR-HAKU <n> --repo <miembro-o-ruta> --ticket-repo <owner/repo> --base dev
```

> Cómo comprobar que funcionó: `pj-trio` termina e informa el workspace (por ejemplo `wN`) y el nombre del agente. Que termine sin error no prueba que el agente arrancó: seguí con el paso 4.

### 4. Verificar que el agente arrancó

```bash
herdr agent list
```

> Cómo comprobar que funcionó: el agente del ticket aparece como `working`.

Si no está `working`, `pj-trio` pudo salir con código 0 igual. Mirá la pantalla:

```bash
herdr pane read <wN>:p1 --lines 40
```

Dos fallos silenciosos conocidos:

| Lo que se ve en pantalla | Qué hacer |
| --- | --- |
| `Do you trust the contents of this project?` | Mandá Enter (`herdr agent send-keys <agente> enter`). agy agrega la carpeta a sus carpetas de confianza. |
| `Introducing Gemini Helium … esc to dismiss` | Mandá Esc (`herdr agent send-keys <agente> esc`). |

Después reenviá el arranque:

```bash
herdr agent prompt <agente> "Lee y segui al pie de la letra las instrucciones de arranque del archivo /z-home-repos/HR-HAKU/.trio/<repo>-<n>/kickoff.md"
herdr agent wait <agente> --until working
```

> Cómo comprobar que funcionó: `herdr agent wait <agente> --until working` vuelve, y `herdr agent list` muestra el agente `working`.

### 5. Acompañar y aprobar

Para darle una instrucción o corregir el rumbo:

```bash
herdr agent prompt <agente> "<instrucción>"
```

Si el agente se detiene porque el arranque contradice el issue, mandale que siga las `## Notas de flujo` del issue.

Puerta de diseño: cuando el issue lo pide, el agente publica su diseño de `/show-me` como comentario en el issue y espera.

1. Leé el diseño y revisalo contra el issue.
2. Pasáselo a Roberto con tu recomendación.
3. Con su OK, dejalo como comentario en el issue y mandáselo al agente:

```bash
gh issue comment <n> -R <owner/repo> --body "OK al diseño. Procedé según las Notas de flujo."
herdr agent prompt <agente> "Roberto dio el OK al diseño en el issue. Procedé según las Notas de flujo del issue."
```

> Cómo comprobar que funcionó: el OK está en los comentarios del issue y el agente vuelve a `working`.

### 6. Vigilar

- Ver la pantalla en vivo: `herdr workspace focus <wN> && herdr`.
- Leer las últimas líneas: `herdr pane read <wN>:p1 --lines 40`.
- Ver el estado que escribe el agente: `/z-home-repos/HR-HAKU/.trio/<repo>-<n>/status.json` (`en-curso`, `needs-roberto` o `hecho`, con el paso y el PR).
- Desde Grok Bot, una rutina puede revisar GitHub cada 20 minutos: comentarios nuevos en el issue, PRs abiertos, checks y merges. Si no hay cambios, no avisa.

> Cómo comprobar que funcionó: sabés en qué paso está el agente y si espera algo de Roberto.

### 7. Revisar el resultado y cerrar

1. Cuando el agente reporte, revisá en GitHub el PR: base correcta, método de merge correcto y checks en verde.

   ```bash
   gh pr view <pr> -R <owner/repo> --json state,baseRefName,mergeCommit
   gh pr list -R <owner/repo> --state merged --limit 5 --json number,baseRefName
   ```

2. Si el PR se mergeó, cerrá el workspace:

   ```bash
   pj-trio close HR-HAKU <repo>-<n>
   ```

> Cómo comprobar que funcionó: el PR está mergeado en la rama y con el método que pide el issue, y el workspace ya no aparece en herdr.

Cerrá el workspace solo después de confirmar el merge en GitHub.

> [!IMPORTANT]
> «Listo» o «done» del agente significa que terminó su trabajo, no que el PR esté mergeado, salvo que hable claro del merge. Confirmalo en GitHub.

## Problemas comunes

| Síntoma | Causa probable | Qué hacer |
| --- | --- | --- |
| `pj-trio` sale 0 pero el agente no trabaja | Diálogo de confianza o aviso de Helium en pantalla | Paso 4: Enter o Esc, y reenviar el arranque. |
| El agente queda en `needs-roberto` por reglas contradictorias | El arranque OS dice squash y el issue dice otra cosa | Mandale por `herdr agent prompt` que mandan las `## Notas de flujo` del issue. |
| El estado dice «sin cuota» pero agy sigue trabajando | El detector de cuota de `pj-trio fleet` confunde el pie de agy `Semanal disp.: 96%` con falta de cuota | Confirmá en la pantalla con `herdr pane read` antes de relevar al agente. |
| PR mergeado con squash en haku | El agente siguió el arranque y no el issue | Avisale a Roberto; no reescribas la historia sin su orden. |

## Referencias

- `pj-trio start --help` y `pj-trio close --help` en la PC.
- `ravn-wt --help` para las rutas de worktrees.
