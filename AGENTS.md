# AGENTS.md

Bosquejo 1. Todavía no es la versión final.

Guía para agentes que trabajan en `robert-flo/haku`. Roberto supervisa. El agente escribe, verifica y deja evidencia.

## Mapa

- `website/`: proyecto Daybook. El build se corre desde acá.
- `website/vault` es un enlace a `../vault`.
- `vault/`: vault de Obsidian, en la raíz.
- `dotfiles/`: chezmoi. `.chezmoiroot` contiene `dotfiles`.
- `tui/`: reservada.
- El fork `rf-2027/haku-fo_daybook-vault`, rama `personal`, es la fuente de las personalizaciones del sitio.
- Sitio publicado: https://haku.25asab015.workers.dev/en_US/

## Una sola vía

Cuando haya más de una forma de hacer lo mismo, usá la que está escrita acá. Si no hay una vía escrita, preguntá antes de elegir.

- Cambios: rama y pull request. El merge es squash. No hay push directo a `main`.
- Worktree: `ravn-wt`.
- Commits a nombre de Roberto Flores, sin firma de herramienta ni de agente.
- La raíz del sitio publicado redirige a `/en_US/`.
- El chino se cambia a español más adelante, en el fork. Hasta entonces se queda.
- Los memos de ejemplo del fork se quedan hasta que entren los memos propios. No los reemplaces por los de `haku-os/haku` salvo pedido explícito.
- Las notas de ejemplo no se restauran salvo pedido explícito.

## Ciclo

1. Leé el pedido y nombrá los archivos que vas a tocar.
2. Hacé el cambio más chico que cumpla el pedido.
3. Verificá.
4. Si la verificación falla, leé el fallo, corregí y volvé a verificar.
5. Terminá solo cuando la verificación pase, o cuando el fallo quede dicho con su salida.

## Verificación

Desde `website/`:

```sh
npm run build
```

Ese comando prepara Daybook, construye el sitio y corre los tests. Si `website/vault` es un enlace, el build copia el vault real para incluir los adjuntos, y después restaura el enlace.

- Corré la verificación después del cambio, no solo al final de una tanda larga.
- Un test que a veces pasa y a veces falla no cuenta como aprobado. Repetí la corrida y reportá las dos salidas.
- No declares listo un deploy sin comprobar la URL publicada.

Comprobación del sitio en vivo:

- `https://haku.25asab015.workers.dev/` responde 302 hacia `/en_US/`.
- `https://haku.25asab015.workers.dev/en_US/` responde 200.

## Salida y configuración

- Preferí la salida estructurada y corta: el comando, el código de salida y el error.
- La configuración describe hechos del proyecto: rutas, nombre del Worker, idioma de entrada. No agregues opciones de gusto.

## Búsqueda

Buscá el símbolo o la ruta antes de leer archivos enteros. Abrí solo lo que la búsqueda señale.

## Git

- No hagas push a `main`.
- No uses `push --force`.
- Las ramas mergeadas se borran, salvo que Roberto diga lo contrario.
