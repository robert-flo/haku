# AGENTS.md

Instrucciones para el agente que trabaja en `robert-flo/haku`.

## Cambio

1. Creá un worktree con `ravn-wt`.
2. Trabajá en una rama.
3. Hacé el cambio que pide el pedido, y solo ese.
4. Verificá.
5. Abrí un pull request hacia `main`.
6. Mergeá con squash cuando Roberto lo indique.

Terminado: el pull request existe, y la verificación de ese commit pasó.

## Verificación

Desde `website/`, corré:

```sh
npm run build
```

Terminado: el comando sale con código 0. Si sale distinto, leé el error, corregí y volvé a correrlo.

Si un test falla y al repetirlo pasa, tratalo como fallo. Reportá las dos salidas.

Si el pedido incluye publicar, comprobá la URL publicada después del deploy. Terminado: la respuesta coincide con lo pedido.

## Git

- Escribí los commits como Roberto Flores.
- Dejá el mensaje sin firma de herramienta ni de agente.
- Publicá la rama con un push normal.
- Borrá la rama después del merge, salvo que Roberto diga lo contrario.

## Elección

Si hay más de una forma de hacer lo mismo, usá la que indica este archivo. Si este archivo no la indica, preguntale a Roberto antes de elegir.
