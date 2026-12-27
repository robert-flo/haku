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

## Salida y configuración

- Preferí la salida estructurada y corta: el comando, el código de salida y el error.
- La configuración describe hechos del proyecto: rutas, nombre del Worker, idioma de entrada. No agregues opciones de gusto.

## Búsqueda

Buscá el símbolo o la ruta antes de leer archivos enteros. Abrí solo lo que la búsqueda señale.

## Git

- No hagas push a `main`.
- No uses `push --force`.
- Las ramas mergeadas se borran, salvo que Roberto diga lo contrario.
