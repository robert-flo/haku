---
date: 2026-12-28
updated: 2026-12-28
lang: en_US
tags: [runbook, ai-workflows, pine, grok-bot]
summary: Cómo delegar trabajo desde Grok Bot al agente englead de Pine en la PC de Roberto, por el puente SSH sobre Tailscale, paso a paso.
draft: false
toc: true
---

> [!NOTE]
> Índice: [[notes/ai-workflows/MOC ai-workflows|AI workflows]]. Flujo vecino: [[notes/ai-workflows/grokbot-a-agy|Delegar de Grok Bot a agy]].

## Qué es y cuándo usarlo

Grok Bot corre en una computadora en la nube. Pine corre en la PC de Roberto. Este flujo le permite a Grok Bot mandarle un encargo al agente `englead` de Pine, que trabaja directo en la PC, y leer su respuesta.

Usalo cuando el trabajo necesita la PC: sus repos, sus herramientas (`gh`, `ravn-wt`, `herdr`) o una tarea larga que conviene dejar corriendo allá.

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

## Dos partes: armar el puente y delegar

- **Armar el puente** se hace una sola vez. Después solo se reanuda si la computadora del bot se reinició.
- **Delegar** es lo de todos los días: comprobar el puente, mandar el encargo y seguir la respuesta.

## Requisitos

- En la PC: Tailscale levantado (`sudo tailscale up`, lo corre Roberto) y Pine corriendo.
- En la PC: existe el agente `englead` de Pine.
- En la computadora del bot: Pine instalado con su home en `/workspace/pine-home`, Tailscale en modo userspace y el alias SSH `pine-pc`.
- El puente ya emparejado una vez (`pine peer add pc --ssh pine-pc --trust owner`).

> [!IMPORTANT]
> El paso de la llave SSH toca `~/.ssh` y `sshd` en la PC. Solo se hace con orden expresa de Roberto.

## Parte A: armar el puente (una sola vez)

### A1. Pine local en la computadora del bot

1. Instalá `@pmndre/pine` con prefix de usuario (por ejemplo `~/.local`).
2. Arrancá el daemon con su home dedicado, en segundo plano porque `pine start` corre en primer plano:

```bash
export PINE_HOME=/workspace/pine-home
nohup pine start --home /workspace/pine-home >/workspace/pine-home/pine-daemon.log 2>&1 &
```

> Cómo comprobar que funcionó: `pine list --home /workspace/pine-home` muestra el daemon activo. No te fiés del código de salida de `pine start`.

### A2. Tailscale en modo userspace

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

### A3. Llave SSH restringida (solo con orden expresa de Roberto)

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

### A4. Proxy SOCKS5 y alias `pine-pc`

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

### A5. Emparejar

```bash
export PINE_HOME=/workspace/pine-home
pine peer add pc --ssh pine-pc --trust owner
pine peer status
```

> Cómo comprobar que funcionó: `pine peer status` muestra para `pc` `"transport": "ssh"`, `"online": true` y `remoteAgents` con agentes, entre ellos `englead@pc`.

## Parte B: delegar (cada vez)

### B1. Reanudar el puente si hace falta

Si la computadora del bot se reinició, el estado sigue en `/workspace/tailscale/state` y `/workspace/pine-home`. No repitás el login ni `ssh-keygen`.

```bash
/workspace/pine-home/start-bridge.sh
```

> Cómo comprobar que funcionó: el script muestra la PC en línea en Tailscale y el peer `pc` en `pine peer list`.

### B2. Comprobar que la PC y `englead` responden

```bash
export PINE_HOME=/workspace/pine-home
/workspace/tailscale/bin/tailscale --socket=/workspace/tailscale/tailscaled.sock status
pine peer status
```

> Cómo comprobar que funcionó: la PC aparece en línea y `pc` tiene `"online": true` con `englead@pc` en `remoteAgents`.

Si algo de esto falta, no sigás.

> [!WARNING]
> Si la PC sale `offline` en Tailscale, pará. Pedile a Roberto que corra `sudo tailscale up` en la PC y que confirme que existe el agente `englead` de Pine. No mandés el encargo mientras el peer esté fuera de línea.

### B3. Escribir el encargo

1. Escribí el encargo completo en un archivo, por ejemplo `prompt.md`. `englead` trabaja en modo bypass, sin aprobaciones interactivas, así que el prompt tiene que bastarse solo: repo, rama, comandos, límites y formato de respuesta.
2. Usá la plantilla oficial del rol que corresponda. No inventés un formato propio.
3. Mandá directo a `englead@pc`. No le pidás a `main@pc` que lo lance: el mensaje entra al agente equivocado.

> Cómo comprobar que funcionó: `prompt.md` no está vacío y dice repo, rama, límites y cómo debe responder el agente.

### B4. Revisar el envío sin mandarlo

El mensaje va a `POST /peers/chat` del Pine local del bot. El campo del prompt se llama `text`; si se manda `message`, la API responde HTTP 400. El helper arma el JSON con `jq`, así ese error no pasa.

```bash
/workspace/HR-ENGLEAD/scripts/pine-chat.sh --session <repo>-<issue> --title "<título corto>" --text "$(cat prompt.md)"
```

Sin `--url`, el helper solo imprime el JSON.

> Cómo comprobar que funcionó: el JSON tiene `"peer": "pc"`, `"agent": "englead"`, la `session` elegida y el prompt dentro de `text`. Un `text` vacío sale con código 2.

### B5. Enviar

```bash
PINE_HTTP_TOKEN="$(cat /workspace/pine-home/data/http-token)" \
  /workspace/HR-ENGLEAD/scripts/pine-chat.sh --session <repo>-<issue> --title "<título corto>" --text "$(cat prompt.md)" \
  --url http://127.0.0.1:7463
```

El token va por variable de entorno, nunca como argumento, y nunca se imprime. Con `wait: false` (el valor por defecto) la API responde `202` enseguida y el agente sigue trabajando.

Usá una `session` por tarea, por ejemplo `<repo>-<issue>`, y repetila para seguir la misma conversación.

> Cómo comprobar que funcionó: la respuesta es `202` (o confirma que el mensaje quedó en la sesión). Un `400` con `text or attachments required` significa que el campo no se llamaba `text`.

### B6. Leer la respuesta

```bash
curl -fsS -G http://127.0.0.1:7463/peers/chat \
  -H "Authorization: Bearer $(cat /workspace/pine-home/data/http-token)" \
  --data-urlencode peer=pc --data-urlencode agent=englead \
  --data-urlencode session=<repo>-<issue>
```

> Cómo comprobar que funcionó: la conversación muestra el encargo y, cuando termina, la respuesta de `englead`.

### B7. Seguir el trabajo sin gastar cuota

- Para esperar un PR, usá un aviso de GitHub cuando se abre el PR, en vez de preguntar cada pocos minutos.
- Contrastá lo que reporta el agente con GitHub: el PR, sus checks y el issue.
- El merge sigue la política del repo y la tabla de confianza de Roberto. Que el agente diga «listo» no significa que esté mergeado.

> Cómo comprobar que funcionó: el PR existe en GitHub y su contenido coincide con el reporte.

## Problemas comunes

| Síntoma | Causa probable | Qué hacer |
| --- | --- | --- |
| El peer `pc` sale `online: false` | Tailscale apagado en la PC, o el puente del bot caído | Corré `start-bridge.sh`. Si la PC sigue fuera de línea, pedile a Roberto `sudo tailscale up`. |
| `remoteAgents` vacío | Pine no corre en la PC, o el agente `englead` no existe | Pedile a Roberto que revise Pine y el agente `englead` en la PC. |
| HTTP 400 `text or attachments required` | El prompt se mandó en `message` | Usá el campo `text` o el helper. |
| El encargo lo tomó otro agente | Se mandó a `main@pc` | Mandá directo a `englead@pc`. |
| Falla el saludo SOCKS5 | `tailscaled` userspace no escucha en `1055` | Revisá `/workspace/tailscale/tailscaled.log` y volvé a correr `start-bridge.sh`. |

## Referencias

- El puente SSH sobre Tailscale userspace está documentado en el runbook 02 de pine-hub y en su lección 02, que explican por qué no sirve el invite WebRTC desde la nube.
