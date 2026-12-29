---
date: 2026-12-28
updated: 2026-12-28
lang: en_US
tags: [runbook, ai-workflows, pine, grok-bot]
summary: Cómo Grok Bot puede usar Pine en la PC de Roberto como worker (WK) con pine run, con agentes versionados por catálogo, y cómo delegarle encargos a englead por el puente SSH sobre Tailscale.
draft: false
toc: true
---

> [!NOTE]
> Índice: [[notes/ai-workflows/MOC ai-workflows|AI workflows]]. Flujo vecino: [[notes/ai-workflows/grokbot-a-agy|Delegar de Grok Bot a agy]].

## Qué es y cuándo usarlo

Grok Bot orquesta desde la nube y Pine corre en la PC de Roberto. Hay dos formas de que Grok Bot le pase trabajo a Pine:

- **`pine run` desde un shell en la PC.** Ejecuta una tarea de un agente sin interfaz y sin daemon. Sirve para usar Pine como worker (WK) que escribe código.
- **El puente SSH sobre Tailscale.** Le manda encargos al agente `englead` de Pine a través del daemon y de los peers. Está descrito al final de esta nota.

Usá Pine como WK cuando agy se quede sin cuota, o cuando convenga repartir roles: agy como revisor (RV) y Pine como WK. En los dos casos Grok Bot no programa: escribe el ticket, lanza la corrida, verifica el resultado por fuera y decide el siguiente paso.

```mermaid
flowchart LR
  R[Roberto] --> G[Grok Bot: orquesta]
  G -->|pine run --agent wk| W[Pine WK en la PC]
  W --> B[Rama con commit y tests]
  B --> G
  G -->|diff en el prompt| V[agy RV en modo plan]
  V -->|VEREDICTO| G
  G -.->|puente SSH| E[englead@pc]
```

## `pine run`: una tarea, sin daemon

`pine run` existe desde Pine 0.101.0. Recibe un prompt, corre el agente, imprime el resultado y termina. No necesita nada corriendo, así que se puede llamar desde scripts, cron u otro harness.

No lo confundás con `pine send <agente> <texto>`, que pasa por el daemon HTTP y encola la tarea.

| Bandera | Para qué sirve |
| --- | --- |
| `--agent <id>` | Qué agente ejecuta la tarea. |
| `--task-file <file>` | Lee el prompt desde un archivo, en vez de pasarlo como argumento. |
| `--session <nombre>` | Guarda la conversación en un hilo que se puede retomar. Sin ella, cada llamada crea una sesión efímera `run-<id>`. |
| `--cwd <dir>` | Directorio de trabajo del agente. |
| `--model <provider/model>` | Modelo a usar. |
| `--thinking <nivel>` | Nivel de razonamiento. |
| `--mode auto\|safe\|bypass\|manual\|plan` | Modo pedido. Ojo: manda el modo configurado del agente (ver «Riesgos y límites»). |
| `--trajectory <file>` | Graba paso a paso lo que hizo el agente, en el esquema ATIF-v1.6 que exige Harbor. Se escribe de forma incremental. |
| `--json` | Devuelve status, session, stats y el error si lo hubo. Sin ella solo se ve el texto. |

Comprobación rápida de que está disponible:

```bash
/home/niri/.local/bin/pine version   # 0.101.0 o mayor
```

Si `pine` no se encuentra, la causa suele ser el `PATH`, no la instalación.

## Agentes dedicados y versionados

### Por qué no usar `englead` como WK

`englead` está configurado como Orquestador: su `AGENTS.md` le dice que el código no es suyo. Con un prompt vago puede ponerse a hacer su propio arranque fuera de la carpeta de trabajo (por ejemplo, actualizar su copia de HR-ENGLEAD o consultar OpenBoard). Además está en modo bypass, así que no pide aprobación.

La recomendación es crear agentes propios para cada rol, con un prompt de ese rol y sin la rutina de Orquestador:

- **`wk`**: escribe el código del ticket, corre los tests y hace el commit en su rama. Modo bypass, para que corra sin nadie mirando.
- **`rv`** (opcional): revisa un diff y responde con un veredicto. Modo plan, para que no escriba.

Dejá `englead` para lo suyo: orquestar.

### Versionar los agentes con catálogos

En vez de editar a mano `~/.pine/agents`, versioná las definiciones de los agentes en un repo, como propone el [ADR 0015: Decentralized agent catalogs](https://github.com/pmndre/pine/blob/main/docs/adr/0015-decentralized-agent-catalogs.md) de Pine.

Lo que propone el ADR:

- Catálogos descentralizados, sin servidor central, cuentas ni telemetría. Cada fuente es opcional y se puede quitar.
- La primera fase son catálogos en cualquier repo Git o carpeta local, con un manifiesto `marketplace.json` (formato Agent Plugins / Claude marketplace). Pine los guarda en caché bajo `<home>/cache/catalogs/<id>`.
- Una entrada se instala como agente nuevo (`mode: "agent"`) o se adjunta a un agente existente (`mode: "attach"`).
- Al instalar: vista previa con dry-run, rutas confinadas, escaneo de secretos de `.env`, y `MEMORY.md` e historial nunca se empaquetan.
- Cada instalación guarda su origen (`origin.json`: catálogo, fuente, plugin, versión y commit). La skill `catalog-sync` hace merges de tres vías y prepara PRs hacia el repo de origen, siempre con aprobación del dueño.
- Las fases siguientes suman directorios entre peers y federación abierta (ARD / AI Catalog).

Cómo aplicarlo acá:

1. Creá un repo privado con un catálogo, por ejemplo `pine-agents`, con una carpeta por agente (`wk`, `rv`) y su `marketplace.json`.
2. Poné ahí las instrucciones del rol, las skills y la configuración del agente. Nunca pongás llaves ni secretos.
3. En cada máquina, agregá el catálogo e instalá los agentes:

   ```bash
   pine catalog add <repo-o-carpeta-del-catalogo> --id roberto-agents
   pine catalog refresh roberto-agents
   pine catalog install roberto-agents wk --mode agent --dry-run
   pine catalog install roberto-agents wk --mode agent
   ```

4. Cuando cambie un prompt, cambialo en el repo y sincronizá. Así todas las máquinas usan la misma versión y queda historial de cada cambio.

> Cómo comprobar que funcionó: `pine catalog list` muestra el catálogo, y `pine run "..." --agent wk` usa el agente instalado.

## Patrón de delegación con `pine run`

Cada ticket vive en su propia carpeta, con el prompt, la salida, los errores, la trayectoria y el repo de trabajo.

```bash
D=/tmp/pine-wk/<ticket>
mkdir -p "$D"
# Escribí el ticket en "$D/ticket.md" y prepará el repo o worktree en "$D/repo".

setsid nohup timeout 1800 /home/niri/.local/bin/pine run \
  --task-file "$D/ticket.md" --agent wk --session <ticket> --json \
  --trajectory "$D/traj.atif.json" --cwd "$D/repo" \
  > "$D/out.txt" 2> "$D/err.txt" < /dev/null &
echo $! > "$D/pid"

# Consultar si sigue corriendo, sin gastar cuota:
kill -0 "$(cat "$D/pid")" && echo corriendo || echo terminó

# Leer el resultado (el JSON puede venir precedido por un aviso):
sed -n '/^{/,$p' "$D/out.txt" | jq '{status, exitCode, text}'
```

- `setsid nohup` deja la corrida viva aunque se cierre el shell que la lanzó.
- `timeout 1800` corta la corrida a los 30 minutos. Ajustalo según el tamaño del ticket.
- Para seguir la misma conversación (por ejemplo, aplicar correcciones del RV), repetí la llamada con la misma `--session`.

## Verificar por fuera de Pine

La respuesta del agente no alcanza. Verificá siempre el resultado en el repo:

1. **Estado de la corrida.** `status` debe ser `done` y el código de salida 0. Si la corrida terminó por `timeout`, queda como interrumpida.
2. **Resultado declarado.** `done` solo dice que el agente terminó, no que logró el ticket. Por eso el ticket pide que la respuesta empiece con `RESULTADO: OK` o `RESULTADO: FALLÓ`.
3. **Rama y commits.** Revisá la rama actual, `git log` (autor y cuerpo del mensaje) y `git diff --stat` contra la base.
4. **Tests.** Corré los tests del repo vos mismo.
5. **Sin firmas de herramientas.** Buscá en los commits y en el diff cualquier firma:

```bash
git log <base>..HEAD --format='%an <%ae>%n%B' | grep -iE 'co-authored|made with|generated by'
git diff <base>..HEAD | grep -iE 'co-authored|made with|generated by'
```

> Cómo comprobar que funcionó: la respuesta dice `RESULTADO: OK`, la rama tiene el commit esperado a nombre de Roberto y sin firmas, y los tests pasan.

## Reglas para el ticket

- Decí explícito que el agente es el WK y que el código lo escribe él.
- Limitá las rutas que puede tocar: repo, rama y archivos permitidos, y lo que no debe tocar.
- Pedí la primera línea de respuesta `RESULTADO: OK` o `RESULTADO: FALLÓ`, con una explicación corta si falló.
- Decí si debe hacer commit, en qué rama y con qué formato de mensaje.
- Usá una sesión por ticket. Nunca corras dos tareas en paralelo con la misma sesión: se pierde historial sin aviso.
- Las corridas en paralelo sí funcionan si cada una tiene su propia sesión y su propio `--cwd`.

## agy como RV

agy puede revisar el trabajo del WK de Pine. Pasale el diff dentro del prompt: en modo headless, si le dejás correr `git diff`, se lo niega y devuelve una respuesta vacía.

```bash
DIFF=$(git -C "$D/repo" diff <base>..HEAD)
agy -p "Revisá este diff contra el ticket <ticket>. Respondé con una primera línea VEREDICTO: APROBADO o VEREDICTO: CAMBIOS, y después los hallazgos.

$DIFF" --mode plan --output-format json --print-timeout 4m
```

- `--mode plan` evita que el revisor escriba.
- Si el veredicto es `VEREDICTO: CAMBIOS`, mandá los hallazgos al WK de Pine en la misma sesión del ticket y volvé a verificar.

## Riesgos y límites

| Riesgo | Qué pasa | Cómo cubrirlo |
| --- | --- | --- |
| El bypass no tiene límites de rutas | El agente puede escribir fuera de la carpeta de trabajo. | Decí las rutas permitidas en el ticket y revisá el diff y `git status` por fuera. |
| El modo del agente manda | `--mode safe` y `--mode manual` no cambian nada si el agente está configurado en bypass. Solo `--mode plan` evita que escriba. | Configurá el modo en el agente (`wk` en bypass, `rv` en plan), no en la llamada. |
| Variables de entorno filtradas | Pine borra las variables cuyo nombre contiene `KEY`, `TOKEN` o `SECRET`. Por ejemplo, `GIT_CONFIG_KEY_0` desaparece y git puede fallar. | Limpiá esas variables antes de lanzar: `env -u GIT_CONFIG_COUNT ...`. |
| Ruido antes del JSON | La salida empieza con un error de bonjour/mDNS, `Service name is already in use on the network`, antes del JSON. La corrida termina bien igual. | Leé el JSON desde la primera `{` con `sed -n '/^{/,$p'`. |
| Fallos antes de correr | Un modelo, agente o archivo de tarea inválido termina con código 1 y sin JSON. | Revisá `$D/err.txt` y el código de salida del proceso. |
| `pine run --help` | Muestra solo la ayuda general. | Usá la tabla de banderas de esta nota. |
| Trayectoria incompleta para archivos | La trayectoria lista los comandos bash, pero no siempre los archivos tocados. | Sacá los archivos tocados de `git diff`. |
| Costo y tiempo | El consumo se cobra a SubQ con la llave del usuario `niri` (trabajo). Un ticket chico cuesta alrededor de USD 0.001 a 0.004 y tarda unos 15 a 25 segundos. | Separá trabajo y uso personal; ajustá `timeout` para tickets grandes. |

## Ideas abiertas

- Un script envoltorio que arme la carpeta del ticket, lance `pine run`, espere y haga la verificación por fuera.
- Un agente `rv` en Pine, en modo plan, como alternativa a agy cuando agy no tenga cuota.
- Un catálogo de agentes por rol (`wk`, `rv`, y otros) versionado según el ADR 0015.
- Reglas de respaldo: qué hacer cuando se acaba la cuota de agy, cuándo pasar a Pine como WK y cuándo usar agy solo como RV.

## Otra vía: el puente SSH al daemon de Pine

Grok Bot corre en una computadora en la nube. Pine corre en la PC de Roberto. Este flujo le permite a Grok Bot mandarle un encargo al agente `englead` de Pine, que trabaja directo en la PC, y leer su respuesta.

Usalo cuando el trabajo necesita la PC: sus repos, sus herramientas (`gh`, `ravn-wt`, `herdr`) o una tarea larga que conviene dejar corriendo allá, y cuando querás que el encargo quede en una sesión del daemon.

La idea es simple: es como mandar una carta por un tubo. El tubo es una conexión SSH que pasa por Tailscale. Una vez armado, mandar un encargo es un solo envío.

```mermaid
sequenceDiagram
  participant G as Grok Bot (nube)
  participant D as Pine local del bot
  participant P as Pine en la PC
  participant E as englead@pc
  G->>D: POST /peers/chat (peer pc, agent englead)
  D->>P: SSH por Tailscale (SOCKS5 local)
  P->>E: entrega el encargo en la sesión
  E-->>G: respuesta en la misma sesión
  E-->>G: PR o comentario en GitHub
```

### Dos partes: armar el puente y delegar

- **Armar el puente** se hace una sola vez. Después solo se reanuda si la computadora del bot se reinició.
- **Delegar** es lo de todos los días: comprobar el puente, mandar el encargo y seguir la respuesta.

### Requisitos

- En la PC: Tailscale levantado (`sudo tailscale up`, lo corre Roberto) y Pine corriendo.
- En la PC: existe el agente `englead` de Pine.
- En la computadora del bot: Pine instalado con su home en `/workspace/pine-home`, Tailscale en modo userspace y el alias SSH `pine-pc`.
- El puente ya emparejado una vez (`pine peer add pc --ssh pine-pc --trust owner`).

> [!IMPORTANT]
> El paso de la llave SSH toca `~/.ssh` y `sshd` en la PC. Solo se hace con orden expresa de Roberto.

### Parte A: armar el puente (una sola vez)

#### A1. Pine local en la computadora del bot

1. Instalá `@pmndre/pine` con prefix de usuario (por ejemplo `~/.local`).
2. Arrancá el daemon con su home dedicado, en segundo plano porque `pine start` corre en primer plano:

```bash
export PINE_HOME=/workspace/pine-home
nohup pine start --home /workspace/pine-home >/workspace/pine-home/pine-daemon.log 2>&1 &
```

> Cómo comprobar que funcionó: `pine list --home /workspace/pine-home` muestra el daemon activo. No te fiés del código de salida de `pine start`.

#### A2. Tailscale en modo userspace

La computadora del bot no deja salir UDP, así que el invite WebRTC `pine://peer#...` se traba. TCP sí sale. Tailscale sin root ni `/dev/net/tun` usa `userspace-networking` y ofrece un proxy SOCKS5 en `127.0.0.1:1055`; SSH entra por ese proxy.

```bash
mkdir -p /workspace/tailscale/state
nohup /workspace/tailscale/bin/tailscaled \
  --tun=userspace-networking \
  --statedir=/workspace/tailscale/state \
  --socket=/workspace/tailscale/tailscaled.sock \
  --socks5-server=localhost:1055 \
  >/workspace/tailscale/tailscaled.log 2>&1 &

/workspace/tailscale/bin/tailscale --socket=/workspace/tailscale/tailscaled.sock up --hostname=<nombre-nodo>
```

Roberto aprueba la URL de login en su tailnet.

> Cómo comprobar que funcionó: `/workspace/tailscale/bin/tailscale --socket=/workspace/tailscale/tailscaled.sock status` lista la PC en línea con una IP `100.x.y.z`. Esa IP es `<IP_TAILSCALE_PC>`.

#### A3. Llave SSH restringida (solo con orden expresa de Roberto)

En la computadora del bot:

```bash
ssh-keygen -t ed25519 -N "" -f /workspace/pine-home/id_ed25519_pine_pc -C "grok-bot-pine-peer"
```

En la PC, Roberto (o alguien con su orden):

1. Deja `sshd` activo: `systemctl enable --now sshd`.
2. Respalda `~/.ssh/authorized_keys` y anota el cambio en la bitácora del sistema.
3. Agrega la llave pública limitada a un solo comando:

```text
command="/home/<usuario>/.local/bin/pine peer stdio",restrict ssh-ed25519 <PUBKEY> grok-bot-pine-peer
```

`restrict` cierra shell, reenvío de agente y túneles. Sin él, la misma llave abriría todo eso.

> Cómo comprobar que funcionó: un SSH con esa llave no da shell ni port forwarding; solo abre el canal `pine peer stdio`.

#### A4. Proxy SOCKS5 y alias `pine-pc`

OpenSSH no trae cliente SOCKS5 para `ProxyCommand`. Se usa un script corto de Python 3, sin dependencias, en `/workspace/tailscale/bin/ts-socks5-proxy.py`, que abre el TCP hacia `%h:%p` pasando por `127.0.0.1:1055`.

:::fold[Script ts-socks5-proxy.py]

```python
#!/usr/bin/env python3
import select
import socket
import sys

SOCKS_HOST = "127.0.0.1"
SOCKS_PORT = 1055


def socks5_connect(dest_host: str, dest_port: int) -> socket.socket:
    s = socket.create_connection((SOCKS_HOST, SOCKS_PORT))
    s.sendall(b"\x05\x01\x00")
    resp = s.recv(2)
    if resp != b"\x05\x00":
        raise SystemExit("SOCKS5 handshake failed: %r" % (resp,))
    host_b = dest_host.encode("idna")
    s.sendall(b"\x05\x01\x00\x03" + bytes([len(host_b)]) + host_b + dest_port.to_bytes(2, "big"))
    hdr = s.recv(4)
    if len(hdr) < 4 or hdr[0] != 5 or hdr[1] != 0:
        raise SystemExit("SOCKS5 CONNECT failed: %r" % (hdr,))
    atyp = hdr[3]
    if atyp == 1:
        s.recv(6)
    elif atyp == 3:
        n = s.recv(1)[0]
        s.recv(n + 2)
    elif atyp == 4:
        s.recv(18)
    else:
        raise SystemExit("SOCKS5 unknown ATYP %r" % (atyp,))
    return s


def pump(sock: socket.socket) -> None:
    stdin = sys.stdin.buffer
    stdout = sys.stdout.buffer
    sock_fd = sock.fileno()
    in_fd = stdin.fileno()
    while True:
        readable, _, _ = select.select([sock_fd, in_fd], [], [])
        if sock_fd in readable:
            data = sock.recv(65536)
            if not data:
                return
            stdout.write(data)
            stdout.flush()
        if in_fd in readable:
            data = stdin.read(65536)
            if not data:
                return
            sock.sendall(data)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: ts-socks5-proxy.py <host> <port>")
    sock = socks5_connect(sys.argv[1], int(sys.argv[2]))
    try:
        pump(sock)
    finally:
        sock.close()
```

:::

```bash
chmod +x /workspace/tailscale/bin/ts-socks5-proxy.py
```

Entrada en `~/.ssh/config` de la computadora del bot:

```sshconfig
Host pine-pc
  HostName <IP_TAILSCALE_PC>
  User <usuario>
  IdentityFile /workspace/pine-home/id_ed25519_pine_pc
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new
  UserKnownHostsFile /workspace/pine-home/known_hosts
  ServerAliveInterval 15
  ServerAliveCountMax 3
  ProxyCommand /usr/bin/python3 /workspace/tailscale/bin/ts-socks5-proxy.py %h %p
```

> Cómo comprobar que funcionó: `~/.ssh/config` tiene `Host pine-pc`, y la conexión SOCKS5 a `<IP_TAILSCALE_PC>:22` por `127.0.0.1:1055` llega hasta el saludo de `sshd`.

#### A5. Emparejar

```bash
export PINE_HOME=/workspace/pine-home
pine peer add pc --ssh pine-pc --trust owner
pine peer status
```

> Cómo comprobar que funcionó: `pine peer status` muestra para `pc` `"transport": "ssh"`, `"online": true` y `remoteAgents` con agentes, entre ellos `englead@pc`.

### Parte B: delegar (cada vez)

#### B1. Reanudar el puente si hace falta

Si la computadora del bot se reinició, el estado sigue en `/workspace/tailscale/state` y `/workspace/pine-home`. No repitás el login ni `ssh-keygen`.

```bash
/workspace/pine-home/start-bridge.sh
```

> Cómo comprobar que funcionó: el script muestra la PC en línea en Tailscale y el peer `pc` en `pine peer list`.

#### B2. Comprobar que la PC y `englead` responden

```bash
export PINE_HOME=/workspace/pine-home
/workspace/tailscale/bin/tailscale --socket=/workspace/tailscale/tailscaled.sock status
pine peer status
```

> Cómo comprobar que funcionó: la PC aparece en línea y `pc` tiene `"online": true` con `englead@pc` en `remoteAgents`.

Si algo de esto falta, no sigás.

> [!WARNING]
> Si la PC sale `offline` en Tailscale, pará. Pedile a Roberto que corra `sudo tailscale up` en la PC y que confirme que existe el agente `englead` de Pine. No mandés el encargo mientras el peer esté fuera de línea.

#### B3. Escribir el encargo

1. Escribí el encargo completo en un archivo, por ejemplo `prompt.md`. `englead` trabaja en modo bypass, sin aprobaciones interactivas, así que el prompt tiene que bastarse solo: repo, rama, comandos, límites y formato de respuesta.
2. Usá la plantilla oficial del rol que corresponda. No inventés un formato propio.
3. Mandá directo a `englead@pc`. No le pidás a `main@pc` que lo lance: el mensaje entra al agente equivocado.

> Cómo comprobar que funcionó: `prompt.md` no está vacío y dice repo, rama, límites y cómo debe responder el agente.

#### B4. Revisar el envío sin mandarlo

El mensaje va a `POST /peers/chat` del Pine local del bot. El campo del prompt se llama `text`; si se manda `message`, la API responde HTTP 400. El helper arma el JSON con `jq`, así ese error no pasa.

```bash
/workspace/HR-ENGLEAD/scripts/pine-chat.sh --session <repo>-<issue> --title "<título corto>" --text "$(cat prompt.md)"
```

Sin `--url`, el helper solo imprime el JSON.

> Cómo comprobar que funcionó: el JSON tiene `"peer": "pc"`, `"agent": "englead"`, la `session` elegida y el prompt dentro de `text`. Un `text` vacío sale con código 2.

#### B5. Enviar

```bash
PINE_HTTP_TOKEN="$(cat /workspace/pine-home/data/http-token)" \
  /workspace/HR-ENGLEAD/scripts/pine-chat.sh --session <repo>-<issue> --title "<título corto>" --text "$(cat prompt.md)" \
  --url http://127.0.0.1:7463
```

El token va por variable de entorno, nunca como argumento, y nunca se imprime. Con `wait: false` (el valor por defecto) la API responde `202` enseguida y el agente sigue trabajando.

Usá una `session` por tarea, por ejemplo `<repo>-<issue>`, y repetila para seguir la misma conversación.

> Cómo comprobar que funcionó: la respuesta es `202` (o confirma que el mensaje quedó en la sesión). Un `400` con `text or attachments required` significa que el campo no se llamaba `text`.

#### B6. Leer la respuesta

```bash
curl -fsS -G http://127.0.0.1:7463/peers/chat \
  -H "Authorization: Bearer $(cat /workspace/pine-home/data/http-token)" \
  --data-urlencode peer=pc --data-urlencode agent=englead \
  --data-urlencode session=<repo>-<issue>
```

> Cómo comprobar que funcionó: la conversación muestra el encargo y, cuando termina, la respuesta de `englead`.

#### B7. Seguir el trabajo sin gastar cuota

- Para esperar un PR, usá un aviso de GitHub cuando se abre el PR, en vez de preguntar cada pocos minutos.
- Contrastá lo que reporta el agente con GitHub: el PR, sus checks y el issue.
- El merge sigue la política del repo y la tabla de confianza de Roberto. Que el agente diga «listo» no significa que esté mergeado.

> Cómo comprobar que funcionó: el PR existe en GitHub y su contenido coincide con el reporte.

### Problemas comunes

| Síntoma | Causa probable | Qué hacer |
| --- | --- | --- |
| El peer `pc` sale `online: false` | Tailscale apagado en la PC, o el puente del bot caído | Corré `start-bridge.sh`. Si la PC sigue fuera de línea, pedile a Roberto `sudo tailscale up`. |
| `remoteAgents` vacío | Pine no corre en la PC, o el agente `englead` no existe | Pedile a Roberto que revise Pine y el agente `englead` en la PC. |
| HTTP 400 `text or attachments required` | El prompt se mandó en `message` | Usá el campo `text` o el helper. |
| El encargo lo tomó otro agente | Se mandó a `main@pc` | Mandá directo a `englead@pc`. |
| Falla el saludo SOCKS5 | `tailscaled` userspace no escucha en `1055` | Revisá `/workspace/tailscale/tailscaled.log` y volvé a correr `start-bridge.sh`. |

### Referencias

- El puente SSH sobre Tailscale userspace está documentado en el runbook 02 de pine-hub y en su lección 02, que explican por qué no sirve el invite WebRTC desde la nube.
