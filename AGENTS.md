# AGENTS.md — haku

Bosquejo 1. Todavía no es la versión final.

Guía para cualquier agente o desarrollador que trabaje en `robert-flo/haku`. Las secciones están ordenadas para construir el contexto de a poco.

## Tabla de contenidos

1. [Estructura y propósito del repositorio](#estructura-y-propósito-del-repositorio)
2. [Una sola vía](#una-sola-vía)
3. [Ciclo](#ciclo)
4. [Verificación](#verificación)
5. [Historial de pull requests](#historial-de-pull-requests)
6. [Código embebido por el usuario](#código-embebido-por-el-usuario)
7. [Estilo](#estilo)
8. [Manejo de errores](#manejo-de-errores)
9. [ShellCheck y seguridad de scripts](#shellcheck-y-seguridad-de-scripts)
10. [Quality Gate](#quality-gate)
11. [Flujo de worktrees (desarrollo)](#flujo-de-worktrees-desarrollo)
12. [Política de ramas y release](#política-de-ramas-y-release)
13. [Planificación y flujo de skills (Matt Pocock)](#planificación-y-flujo-de-skills-matt-pocock)
14. [Flujo de ejecución de tareas](#flujo-de-ejecución-de-tareas)
15. [Git](#git)

## Estructura y propósito del repositorio

- `website/`: proyecto Daybook. El build, la vista previa y el deploy se corren desde acá.
  - `scripts/build.sh`: prepara Daybook, construye el sitio y corre los tests. Lo invoca `npm run build`.
  - `worker/`: Worker de Cloudflare del sitio.
  - `wrangler.jsonc`: configuración del Worker.
  - `migrations/`: migraciones de D1.
  - `vault`: enlace a `../vault`, para que Daybook encuentre el vault desde `website/`.
- `vault/`: vault de Obsidian, en la raíz. Acá vive el contenido del sitio.
  - `memos/`: memos.
  - `notes/`: notas y runbooks.
  - `pages/`: páginas del sitio.
  - `attachments/`: adjuntos.
  - `_templates/`: plantillas de Daybook.
- `dotfiles/`: chezmoi. `.chezmoiroot` contiene `dotfiles`.
- `tui/`: reservada.
- `README.md`: presentación mínima del repositorio.
- `AGENTS.md`: esta guía.
- El fork `rf-2027/haku-fo_daybook-vault`, rama `personal`, es la fuente de las personalizaciones del sitio.
- Sitio publicado: <https://haku.25asab015.workers.dev/en_US/>

## Una sola vía

Si hay más de una forma de hacer lo mismo, usá la que indica este archivo. Si este archivo no la indica, preguntale a Roberto antes de elegir.

- Hacé los cambios en una rama y abrí un pull request. Mergeá con squash.
- Creá el worktree con `ravn-wt`.
- Escribí los commits como Roberto Flores, sin firma de herramienta ni de agente.

## Ciclo

1. Del pedido, sacá qué tiene que quedar hecho y qué archivos alcanza.
2. Cambiá solo lo necesario para eso.
3. Corré la verificación.
4. Si falla, usá esa salida para corregir y corré la verificación otra vez.
5. Parás cuando la verificación pasa. Si no puede pasar, dejá la salida del fallo.

## Verificación

Corré `make verify`. Ese comando revisa higiene, documentación y shell, y corre los tests del sitio en `website/`.

Si el cambio toca el sitio o el vault:

1. Desde `website/`, corré `npm run build`.
   Terminado: el comando sale con código 0.
2. Si un test falla y al repetirlo pasa, no lo des por aprobado. Guardá las dos salidas.
3. Abrí en la vista previa local la página que cambió. Si no hay un servidor local escuchando, levantalo.
   Terminado: la página abre y muestra el cambio.
4. Si el pedido incluye publicar, desplegá y abrí la URL de producción de esa página.
   Terminado: la URL de producción responde y muestra el cambio.
5. Reportá la ruta del archivo y el link de la vista previa. Si hubo deploy, el último link es el de producción.
6. Preguntale a Roberto si quiere que apagues el servidor local de la vista previa. No lo apagues hasta que diga que sí, porque puede seguir iterando sobre lo que está viendo. Si dice que sí, apagá solo ese proceso.
   Terminado: le preguntaste, y si dijo que sí, ese proceso ya no está escuchando.

Si el cambio es solo de `dotfiles/`, de `tui/` o de documentación, no construyas el sitio ni levantes la vista previa. `make verify` alcanza. Reportá la ruta del archivo y la salida de ese comando. `tui/` todavía no tiene una comprobación propia.

## Historial de pull requests

Provisorio. Se va a afinar más adelante.

- `main` recibe solo de `dev`, en un solo commit, con squash.
- `dev` recibe de cualquier rama. Esa rama puede tener docenas de commits.

```text
*
|\
| * un solo commit desde la rama dev
|/
*
```

## Código embebido por el usuario

Esta convención aplica cuando Roberto te pasa código funcional, muchas veces de un repositorio anterior, o señala código nuevo o archivos sin seguimiento que acaba de agregar. Asumí que ese código ya funciona y que está listo para integrarse. Adaptalo con los cambios mínimos. No lo reinventes ni lo reescribas. Muchas veces alcanza con cambiar una ruta.

Conservá su diseño, arquitectura, lenguaje visual y comportamiento reconocible.

- `to-tickets <ruta>` pide integrar el código señalado. Se permiten mejoras incrementales, pero hay que conservar la esencia de la implementación. La integración no puede convertirse en una reescritura.
- `grill-with-docs <ruta>` pide evaluar una refactorización del código señalado mediante una sesión `grill-me`. No la implementes hasta llegar a un acuerdo explícito con Roberto sobre el alcance, las decisiones y los puntos de validación.
- Aplicá las mejoras de forma incremental y atómica, preservando primero el estado funcional.
- No conviertas una integración en una reescritura sin autorización explícita.
- Fuera de este caso, `to-tickets` sigue siendo el comportamiento normal esperado del repositorio.

## Estilo

Estas reglas aplican cuando escribís o modificás un script de shell. No reescribas un script existente solo para que cumpla el estilo.

- Usá dos espacios para indentar. No uses tabs.
- Usá condicionales de bash 5: `[[ ]]` para pruebas de texto o de archivos, y `(( ))` para pruebas numéricas.
- Dentro de `[[ ]]`, no cites las variables, pero sí citá los literales de texto al comparar valores (por ejemplo, `[[ $branch == "dev" ]]`).
  > Esto aplica solo dentro de `[[ ]]`. Fuera de `[[ ]]`, en los argumentos de un comando, citá siempre la variable. Ver SC2086 en «ShellCheck y seguridad de scripts».
- Preferí `(( ))` antes que los operadores numéricos dentro de `[[ ]]` (por ejemplo, `(( count < 50 ))`, no `[[ $count -lt 50 ]]`).
- Para textos o rutas con espacios, citalos. No escapes los espacios con una barra invertida (por ejemplo, `"$APP_DIR/Disk Usage.desktop"`).
- Los scripts de bash usan `#!/usr/bin/env bash`. No uses `#!/usr/bin/env sh` ni `#!/bin/bash`.
- **`local` en funciones**: toda variable de una función se declara con `local`. Si el valor viene de un comando, declará la variable vacía primero y asignala en otra línea. No uses `local var=$(cmd)` en una sola línea, porque oculta el código de salida del comando (SC2155). Ejemplo correcto:

  ```bash
  local key_id=""
  key_id=$(gpg --list-secret-keys ... || true)
  ```

- **Nombres**:
  - Variables y funciones: `snake_case`.
  - Constantes de solo lectura (colores, iconos, configuración del script): `UPPER_SNAKE_CASE` + `readonly`.
  - Funciones: prefijo de verbo o categoría según la responsabilidad, no según el archivo (por ejemplo, `print_*`, `verify_*`, `setup_*`, `configure_*`, `get_*`, `do_*`).

## Manejo de errores

- En scripts con manejo estricto de errores (`set -e` / `pipefail`), protegé las tuberías o las sustituciones de comando en asignaciones que puedan devolver un estado distinto de cero (por ejemplo, un `grep` sin resultados). Agregá `|| true` o `|| echo ""` para que el shell no termine antes de tiempo.

## ShellCheck y seguridad de scripts

- **Cero advertencias**: todo script de shell nuevo o modificado tiene que pasar `shellcheck` sin advertencias ni errores antes del commit. El Quality Gate corre `shellcheck` al hacer commit. Si el gate todavía no está instalado, corré `shellcheck` vos.
- **Sin lista de exclusión**: entra todo archivo de shell (`*.sh` o con shebang de shell).
- **Comprobación directa (SC2181/SC2319)**: no revises `$?` de forma indirecta (por ejemplo, `if [ $? -eq 0 ]`). Comprobá el comando directamente (por ejemplo, `if my_command; then`) o usá una variable de seguimiento (`success=0; my_command || success=1; if (( success == 0 )); then`).
- **Citar expansiones (SC2086)**: citá siempre las expansiones de variables cuando son argumentos de un comando, para evitar que se partan (por ejemplo, `"$var"`). La excepción es dentro de `[[ ]]`, donde la expansión es segura.
- **Expansión de parámetros (SC2001)**: no llames herramientas externas como `sed` o `awk` para reemplazos simples sobre una variable. Preferí la expansión de parámetros de bash (por ejemplo, `${var//search/replace}`).
- **Falsos positivos**: no ignores un archivo entero por una advertencia del linter. Usá `# shellcheck disable=SCxxxx` solo en la línea donde ocurre el falso positivo.

## Quality Gate

### Quality Gate (automático al hacer commit)

El **Quality Gate** lo posee el framework **pre-commit**, como único **Entrypoint** de Git. No configures un `core.hooksPath` que compita con él. Al hacer commit corre tres dominios:

| Dominio | Qué hace |
| --- | --- |
| **File Hygiene Gate** | archivos grandes, marcadores de conflicto, enlaces simbólicos, archivos estructurados, espacios al final, fin de archivo |
| **Doc Quality Gate** | perfil estricto de documentación con `markdownlint-cli2` administrado por el framework (no Docker) |
| **Shell Quality Gate** | hook local `.git-hooks/ravn-shell-quality`: solo shell en staging, `shfmt` y después `shellcheck` |

Detalles de shell:

- **shfmt**: corrige en el lugar y vuelve a poner el archivo en staging. Flags: `shfmt -i 2 -sr -kp -ci -w`.
- **shellcheck**: cero advertencias. Si falla, escribe un **Shell Failure Report** en `logs/shellcheck-report-<timestamp>.log` del worktree actual. Imprime la ruta. `logs/` está en `.gitignore`.
- Si un archivo de shell está en staging parcial y hay hunks sin stage, la corrida directa lo rechaza. Bajo pre-commit, los cambios sin stage se guardan en stash antes de los hooks, para que el formato no amplíe el commit.

### Gate Bootstrap

Configurá el Quality Gate local en un clon: verificá las herramientas en `PATH` e instalá el Entrypoint.

```bash
make repository-bootstrap
```

Herramientas requeridas en el host: `pre-commit`, `shfmt`, `shellcheck`. En Arch, por ejemplo: `sudo pacman -S pre-commit shfmt shellcheck`.

Usá `make hooks-install` cuando solo haga falta refrescar el Entrypoint local.

`make repository-bootstrap` instala el gate local. En Template, `CONFIGURE_REMOTE=1` sincroniza etiquetas de changelog y reemplaza la protección de la rama por defecto. En haku esa parte remota no está incluida: no cambies la protección de `main` con ese comando.

### Escape hatches

| Nivel | Mecanismo | Efecto |
| --- | --- | --- |
| **Full Gate Bypass** | `git commit --no-verify` | Salta todo el Quality Gate en ese commit |
| **Selective Hook Skip** | `SKIP=<hook-id>[,...]` | Salta solo los hooks nombrados (por ejemplo, `SKIP=ravn-shell-quality`) |

No uses `SKIP_HOOKS=1`. Está retirado y no forma parte del contrato.

### Manual (auditoría de todo el repo)

Para auditar el repositorio más allá de los archivos en staging, por ejemplo antes de un release:

```bash
# Chequeo completo que no modifica archivos (higiene + documentación + shell + tests)
make verify

# O solo los lint que no modifican archivos:
make lint

# O todos los hooks de pre-commit sobre el repositorio:
pre-commit run --all-files

# O aplicar las reglas de formato:
make format
```

## Flujo de worktrees (desarrollo)

### Limpieza al completar un issue

Cuando un issue se mergea bien en la rama base desde la que se creó su worktree, verificá que el issue esté cerrado. Después borrá la rama local y remota que ya se mergeó, y borrá el worktree local del issue, salvo que Roberto diga lo contrario. No borres la rama base ni su worktree. No limpies después de un merge fallido, parcial o sin verificar.

Para aislar cada tarea y no perder cambios sin commit:

- Los clones bare se crean con `ravn-wt clone`. En la PC, quedan en `/z-home-repos/.bare/<repo>.git`.
- Los worktrees de desarrollo quedan en `/z-home-repos/repos/<repo>/<branch>`.
- Los directorios bajo `/z/` son clones maestros de solo lectura. No desarrolles ahí.

- **Desarrollo aislado**: todo el trabajo activo se hace en un worktree creado con `ravn-wt`. No uses un clon compartido ni `git worktree add` a mano.
- **Sin modificar el clon maestro**: no desarrolles ni hagas commit dentro de los clones de solo lectura bajo `/z/`.

- **Preflight obligatorio de la base**: antes de crear una rama normal de feature o chore desde `dev`, corré `git fetch origin --prune` y verificá `git merge-base --is-ancestor origin/main origin/dev`. Si sale con código 0, el historial publicado ya está en `dev`. Si falla, actualizá `dev` con `git merge --ff-only origin/main` desde un worktree limpio de `dev`, después pusheá `dev`, volvé a hacer fetch y repetí la comprobación. Eso avanza la rama sin crear un commit directo ni un commit de merge. Si el fast-forward no es posible, no lo fuerces ni saques trabajo nuevo de ahí: usá una rama de sincronización aislada y un pull request para resolver la divergencia. Así las features no se quedan sin lo ya publicado.

- **Utilidades**:
  - **Obligatorio**: usá `ravn-wt create` para ramas generales de feature o chore.
  - **Obligatorio**: usá `ravn-wt issue` para issues seguidos en GitHub.
  - No crees worktrees con `git worktree` directo ni con otro procedimiento improvisado.
  - **Obligatorio**: usá `ravn-wt clone` para crear el repositorio bare. No lo crees con comandos `git` directos.

## Política de ramas y release

Todos los cambios se crean en ramas temporales, dentro de worktrees aislados. Estas reglas no son negociables.

- **Ramas temporales**: creá cada cambio en una rama propia con `ravn-wt create`. Pusheala al remoto y abrí un pull request.
- **`main`**: es la rama de integración. Nunca recibe commits directos. Los cambios entran a `main` solo por pull request.
- **Merge**: pendiente de decisión al final. El template pide rebasar la rama sobre su base remota antes de mergear, no mergear la base dentro de la rama, y actualizar el remoto solo con `git push --force-with-lease`. En este repo ya están escritos el squash y la prohibición de `push --force`. `git push --force-with-lease` sí se usa para actualizar una rama ya publicada después de un rebase. La forma de mergear sigue pendiente: no apliques el squash ni el merge del template hasta cerrar esa decisión.

> [!WARNING]
> Esta política se cumple solo por convención, no por una herramienta. El Quality Gate revisa formato y lint, pero no bloquea commits directos a `main`. Hasta que exista protección de rama, cumplila igual que si estuviera bloqueada.
>
> [!TIP]
> Para operaciones de GitHub (issues, pull requests, releases, metadatos del repo), preferí `gh`. No uses `gh repo sync`: puede pisar cambios locales y saltarse el aislamiento de worktrees. Para actualizar una rama, usá `git fetch` y `git rebase`.

## Planificación y flujo de skills (Matt Pocock)

Este repositorio usa las [skills de ingeniería de Matt Pocock](https://github.com/mattpocock/skills) para planificar y revisar el trabajo. `/setup-matt-pocock-skills` configura el issue tracker y el vocabulario de triage, que viven en `docs/agents/issue-tracker.md` y `docs/agents/triage-labels.md`.

> [!NOTE]
> Si no sabés qué skill corresponde, corré `/ask-matt`. Es el router de las skills instaladas.

### Tamaño de la tarea (antes de elegir un camino)

> Esta clasificación es una convención local. No viene del repo de skills de Matt Pocock, que separa por sesión única o varias sesiones, no por trivial o ingeniería. Se suma al flujo oficial de abajo; no lo reemplaza. No la confundas con `/triage`: `/triage` mueve issues o pull requests entrantes por una máquina de estados. No sirve para medir una tarea que estás por empezar.

1. **Tareas triviales o administrativas**: cambios simples de configuración (por ejemplo, `.gitignore`), correcciones de tipeo en documentación, o subidas menores de dependencias.
   - **Vía rápida**: pasá directo a `/implement` y cerrá con `/code-review`.
2. **Tareas de ingeniería**: cualquier cosa que altere, agregue o quite comportamiento del sitio, del vault, del Worker, de los dotfiles o de la arquitectura.
   - **Pipeline completo**: ejecutá la cadena de 5 pasos de abajo, en orden, sin excepciones.

> [!IMPORTANT]
> **Clasificá en voz alta. No decidas en silencio.** `/grill-with-docs` tiene `disable-model-invocation: true` a propósito: Matt Pocock reservó para la persona la decisión de empezar una entrevista, no para el agente. Clasificar una tarea como trivial en silencio y saltar a `/implement` anula esa decisión. En cambio:
>
> 1. Clasificá la tarea con los criterios de arriba.
> 2. **Decí la clasificación y el camino antes de escribir código.** Por ejemplo: _"Clasifico esto como trivial y voy directo a `/implement`. Decime si preferís empezar con `/grill-with-docs`."_ Así Roberto puede frenarlo antes de empezar, no después.
> 3. **Si hay duda, usá el pipeline completo**, no el atajo. La vía rápida es para cambios realmente claros y de bajo riesgo. Si hay ambigüedad de diseño o de dominio, esa ambigüedad es justo lo que `/grill-with-docs` resuelve.

### La cadena principal de construcción

```txt
/grill-with-docs → /to-spec → /to-tickets → /implement → /code-review
```

Este es el flujo principal oficial de las skills de Matt Pocock (según la lógica de ruteo de `ask-matt`). Cada paso se invoca solo por el usuario (el agente no los toma por su cuenta), pero según «Reglas operativas estrictas» de abajo, una vez que una tarea se clasifica como tarea de ingeniería, el agente debe recorrer esta cadena él mismo, en secuencia, sin esperar que se le pida paso por paso.

| Paso | Comando            | Propósito                                                                                                                                  | Puerta de salida                                      |
| :--: | :----------------- | :----------------------------------------------------------------------------------------------------------------------------------------- | :---------------------------------------------------- |
|  1   | `/grill-with-docs` | Una entrevista exigente para afinar un plan o un diseño. Escribe los términos resueltos en `CONTEXT.md` y las decisiones duras como ADRs.   | Ambigüedades de diseño resueltas; glosario y ADRs actualizados. |
|  2   | `/to-spec`         | Sintetiza la conversación actual en una spec (sin volver a entrevistar) y la publica en el issue tracker con la etiqueta `ready-for-agent`. | Spec publicada en el tracker.                         |
|  3   | `/to-tickets`      | Parte la spec o la conversación en tickets tracer-bullet, cada uno con sus bloqueos, y los publica en el tracker.                            | Conjunto de tickets atómicos con sus bloqueos publicado. |
|  4   | `/implement`       | Implementa una pieza de trabajo desde una spec o un ticket, y usa `/tdd` por dentro en los puntos acordados. Corre typecheck y tests con regularidad. | Código funcionando y tests pasando. Nada de «vibe coding». |
|  5   | `/code-review`     | Revisión paralela en dos ejes del diff desde un punto fijo: Standards (convenciones del repo) y Spec (si coincide con el ticket o el PRD).  | Informe lado a lado de Standards contra Spec.         |

> [!IMPORTANT]
> **Encuadre estándar de la revisión**: cada invocación de `/code-review` en este repositorio debe llevar esta instrucción literal:
>
> ```text
> Review this repository as if you are blocking or approving a production PR.
> ```
>
> Este encuadre es obligatorio y no se negocia. Produce una revisión más estricta y con más señal que un «revisá esto» neutral, y es el que se usa en todo lugar donde se invoca `/code-review` en este repo (incluido «Flujo de ejecución de tareas», fase 4).
>
> [!NOTE]
> **Higiene de contexto** (según `ask-matt`): mantené los pasos 1 a 3 en una sola ventana de contexto, sin cortes. No hagas `/compact` ni limpies el contexto hasta terminar `/to-tickets`, para que la entrevista, la spec y los tickets se apoyen en el mismo razonamiento. Cada `/implement` empieza de cero desde el ticket. Si una sesión se acerca a la ventana efectiva de razonamiento del modelo antes de terminar `/to-tickets`, usá `/handoff` en vez de seguir con el contexto degradado.

### Árbol de decisión

```txt
                              Pedido nuevo
                                   │
                                   ▼
                    Clasificá: ¿trivial o ingeniería?
                    (ver criterios de «Tamaño de la tarea»)
                                   │
              ┌────────────────────┴────────────────────┐
              ▼                                          ▼
          TRIVIAL                                   INGENIERÍA
              │                                          │
              ▼                                          ▼
   Decí la clasificación +                    Decí la clasificación +
   el camino en voz alta.                     el camino en voz alta.
   Dale a Roberto un veto                     Dale a Roberto un veto
   barato antes de empezar.                   barato antes de empezar.
              │                                          │
              │ (sin objeción)                           │ (sin objeción)
              ▼                                          ▼
        /implement                              /grill-with-docs
              │                                          │
              │                            ┌─────────────┴─────────────┐
              │                            ▼                           │
              │                   ¿Sigue sin resolverse                │
              │                   la ambigüedad de diseño?             │
              │                            │                           │
              │                    SÍ ─────┘                          NO
              │                     │                                  │
              │              Seguí entrevistando                       ▼
              │              (misma ventana                       /to-spec
              │               de contexto;                             │
              │               todavía sin                              ▼
              │               /compact)                  ¿Construcción de varias sesiones?
              │                                       (según ask-matt, NO «cuántos
              │                                        archivos se tocan»)
              │                                                        │
              │                                        ┌───────────────┴───────────────┐
              │                                        ▼                               ▼
              │                                       NO                              SÍ
              │                                        │                               │
              │                                        ▼                               ▼
              │                                  /implement                     /to-tickets
              │                                  (misma ventana                       │
              │                                   de contexto)               /implement por ticket
              │                                        │                    (contexto nuevo cada vez,
              │                                        │                     con /handoff si hace falta)
              └────────────────────┬───────────────────┴───────────────────────────────┘
                              ▼
                       /code-review
                          (Standards + Spec)
                                    │
                                    ▼
                       Commit → push → abrí un PR
                    (nunca commits directos; ver
                     «Política de ramas y release»)
```

### Entradas

- **Bugs o pedidos entrantes que no creaste vos** → primero `/triage` (los mueve por categorizar → verificar → entrevistar → brief listo para el agente), y eso alimenta `/implement`. Los tickets que `/to-tickets` ya produjo ya están listos para el agente: no los vuelvas a triagear.
- **Un bug difícil y resistente** (intermitente, o que regresó entre estados que se sabían buenos) → `/diagnosing-bugs`, en vez de adivinar.

### Reglas operativas estrictas y anti-racionalización

- **Sin caminos paralelos**: la cadena de skills de Matt Pocock no es una sugerencia ni una opción entre varias. Es _el_ flujo de este repositorio. El agente no debe inventar, improvisar ni sustituir su propio proceso de planificación ad hoc (su secuencia informal de «déjame pensarlo», una checklist propia, otro orden de pasos) en lugar de `/grill-with-docs → /to-spec → /to-tickets → /implement → /code-review`. Si la tarea es de ingeniería, el camino ya está decidido: el trabajo del agente es recorrerlo, no diseñar una alternativa.
- **Interno por defecto**: el agente debe recorrer esta cadena él mismo, por dentro, como su procedimiento operativo por defecto. No es algo que hace solo cuando le piden explícitamente «usá las skills» o «seguí el flujo de Matt Pocock». Tratá cada tarea aplicable como si la cadena ya se hubiera invocado en silencio al empezar el trabajo, igual que «Estilo» o «ShellCheck y seguridad de scripts» aplican sin que nadie las pida.
- **Secuencialidad absoluta**: nunca corras `/implement` para una tarea de ingeniería si no existen ya una spec válida (`/to-spec`) y tickets desglosados (`/to-tickets`) que la respalden.
- **No saltear bajo presión**: la presión de tiempo, un tono urgente del usuario, un «hacelo rápido» o la confianza del agente de que «ya entiende la tarea» no son razones válidas para saltarse un paso. Si un paso parece innecesario, esa sensación es la señal para consultarlo con el usuario (según «Tamaño de la tarea»), no para saltarlo en silencio.
- **La verificación no se negocia**: no des una tarea por completa por intuición. Las puertas de salida de `/implement` y `/code-review` piden prueba determinista (tests que pasan, builds exitosos, confirmación explícita en la terminal). Ver «Verificación» para los comandos de build y las comprobaciones de este repo que lo respaldan.
- **El mandato socrático**: durante `/grill-with-docs`, no seas complaciente. Buscá activamente fallas, requisitos faltantes y conflictos de arquitectura _antes_ de escribir una sola línea de código de producción.

### Cómo encaja con el flujo propio de haku

`/implement` (paso 4) es donde el flujo genérico de Pocock se encuentra con las mecánicas propias de haku. «Flujo de ejecución de tareas» (abajo) es el proceso detallado y específico del repo — aislamiento en worktrees, Quality Gate, build y vista previa local — que gobierna _cómo_ se llevan a cabo `/implement` y los pasos de alrededor en este repositorio. Leé las dos juntas: esta sección decide _qué skills invocar y cuándo_; «Flujo de ejecución de tareas» define _qué pasa dentro de cada fase_ para haku en particular.

## Flujo de ejecución de tareas

> [!IMPORTANT]
> **Obligatorio y no negociable**: para tareas de ingeniería (ver «Planificación y flujo de skills» § Tamaño de la tarea), estas fases describen qué pasa durante `/implement` y alrededor de él. Cuando se pide una tarea o una feature nueva, el agente debe ejecutar estas fases en secuencia estricta. No se puede saltar ninguna fase. Cada fase remite a la sección que define sus reglas: no las repitas ni las saltees.

### Fase 1 — Entorno y preparación de la tarea

1. **Creá un worktree aislado del issue** cuando el usuario active `/implement` para un issue de GitHub. Usá `ravn-wt issue` con el número del issue. El worktree debe salir de la rama que se está desarrollando en ese momento, no automáticamente de `main` o de `dev`.
   - No reemplaces `ravn-wt issue` con un `git worktree` directo ni con una ruta absoluta al helper.
   - Anotá la rama base antes de empezar a implementar. Esa misma rama es el destino del merge después.
   - No implementes ni hagas commit del issue directo en el worktree de la base.
2. **Elegí el enfoque de implementación** para la tarea pedida. Cambiá solo lo necesario, en la carpeta que corresponde: `website/` para el sitio, el Worker y el build; `vault/` para el contenido; `dotfiles/` para chezmoi. Si Roberto pasó código funcional, adaptalo con cambios mínimos (ver «Código embebido por el usuario»).

### Fase 2 — Contenido y configuración

1. **Actualizá los archivos del cambio** en `website/`, `vault/` o `dotfiles/`, según lo que pida la tarea. Las personalizaciones del sitio salen del fork `rf-2027/haku-fo_daybook-vault`, rama `personal`. No edites el sitio en el fork y en este repo a la vez.
2. **No hay sincronización de `Configs/` hacia `$HOME`** en este repo. No copies ese paso. Si el cambio es de dotfiles, dejalo en `dotfiles/` y validalo con la verificación de abajo.

### Fase 3 — Pruebas y validación

1. **Corré `make verify`** (ver «Quality Gate» y «Verificación»). El commit ya corre `shfmt` y `shellcheck` en los scripts de shell.
2. **Si el cambio toca el sitio o el vault**, construí desde `website/` con `npm run build`. Terminado: el comando sale con código 0. Si el cambio es solo de `dotfiles/`, de `tui/` o de documentación, no construyas el sitio.
3. **Si el cambio toca el sitio o el vault, validá en la vista previa local**:
   - Abrí la página que cambió. Si no hay un servidor local escuchando, levantalo.
   - Iterá hasta que el cambio esté confirmado y cumpla lo que pidió Roberto.
   - Si el pedido incluye publicar, desplegá y abrí la URL de producción de esa página.
   - Preguntale a Roberto antes de apagar el servidor local de la vista previa. No lo apagues hasta que diga que sí.

### Fase 4 — Merge, limpieza y entrega

1. **Corré `/code-review`** contra el punto fijo desde el que salió el worktree, con el encuadre estándar de revisión (ver «Planificación y flujo de skills» § La cadena principal de construcción): revisión de Standards y de Spec. Resolvé los hallazgos Blocker o Major antes de seguir.
2. **Hacé commit, push y abrí un pull request** desde la rama remota de la tarea (ver «Política de ramas y release»). No hagas commits directos a `main`. El destino del merge y la forma de mergear quedan pendientes de la decisión del final.
3. **Sincronizá el worktree de la base** después de que el pull request se mergee, y verificá el resultado mergeado y que el estado esté limpio.
4. **Limpiá solo después de confirmar el merge.** Borrá la rama mergeada, local y remota, y el worktree del issue, salvo que Roberto diga lo contrario. No borres `dev`, `main`, la rama base activa, ni una rama que no se mergeó.
5. **Dale a Roberto las instrucciones de validación manual antes de proponer el siguiente issue.** Explicá la ruta del archivo y el link de la vista previa. Si hubo deploy, el último link es el de producción. Después reportá que la rama base está lista para el siguiente issue. No empieces el siguiente issue en silencio en esa misma entrega.

## Git

- No hagas push a `main`.
- No uses `push --force`. Para actualizar una rama ya publicada después de un rebase, usá `git push --force-with-lease`.
- Las ramas mergeadas se borran, salvo que Roberto diga lo contrario.
