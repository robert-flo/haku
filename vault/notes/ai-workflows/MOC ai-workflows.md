---
date: 2026-12-28
updated: 2026-12-28
lang: en_US
tags: [moc, ai-workflows]
summary: Índice de los flujos de trabajo con IA de Roberto, con los pasos para que un agente los repita.
draft: false
toc: true
---

## Qué hay acá

Cada nota de esta carpeta documenta un flujo de trabajo con IA: cómo Roberto delega trabajo de un agente a otro. Cada una explica en pocas líneas qué es y cuándo usarla, y después da los pasos numerados, con comandos exactos y una comprobación al final de cada paso, para que un agente la pueda seguir solo.

```mermaid
flowchart LR
  R[Roberto] --> G[Grok Bot]
  G -->|encargo por el puente SSH| P[Pine en la PC: englead@pc]
  G -->|issue + pj-trio + herdr| A[agy en la PC]
  P --> GH[GitHub: issues y PRs]
  A --> GH
```

| Flujo | Nota | Para qué sirve |
| --- | --- | --- |
| Grok Bot → Pine | [[notes/ai-workflows/grokbot-a-pine]] | Mandarle un encargo al agente `englead` de Pine, que corre en la PC, por el puente SSH sobre Tailscale. |
| Grok Bot → agy | [[notes/ai-workflows/grokbot-a-agy]] | Lanzar un agente agy en la PC con `pj-trio` y herdr a partir de un issue, y acompañarlo hasta el merge. |

## Cómo sumar un flujo nuevo

1. Creá la nota en esta carpeta con el mismo frontmatter.
2. Seguí el mismo orden: qué es y cuándo usarlo, diagrama, requisitos, pasos con su comprobación, problemas comunes y cierre.
3. Agregá una fila a la tabla de arriba y, si aplica, un nodo al diagrama.
4. No escribas estados del momento (qué está corriendo, fechas de una corrida). Si ponés un ejemplo, marcalo como ejemplo.
