# Web Telegram (Caddy → tproxy → teleproxy-web)

Human name: **Web Telegram**. Code/Make short id: `web-tg-*`, `ENABLE_WEB_TG`, `.data/web-tg/` (kept short in scripts).

Browser / phone ingress for **Telegram Web** (product name: Web Telegram). Host companion L3 — not Docker compose ingress.

## Path

```
Client → Caddy (WEB_TG_BIND_IP:443, SNI=WEB_TG_HOSTNAME)
     → tproxy-server (127.0.0.1:WEB_TG_TPROXY_PORT)      # default 18080
     → web-tg-backend / teleproxy-web (127.0.0.1:WEB_TG_BACKEND_PORT)  # default 2398
     → xray socks (127.0.0.1:SOCKS_PORT)                 # default 1080
     → VLESS OUT
```

```mermaid
flowchart LR
  C[Client / Web Telegram]
  subgraph host ["IN host — kit L3 (not compose)"]
    CAD["caddy<br/>WEB_TG_BIND_IP:443"]
    TP["tproxy-server<br/>:WEB_TG_TPROXY_PORT"]
    BE["web-tg-backend<br/>docker run teleproxy<br/>:WEB_TG_BACKEND_PORT"]
  end
  X["vpn-xray SOCKS<br/>:SOCKS_PORT"]
  OUT[OUT VLESS REALITY]
  C --> CAD --> TP --> BE -->|SOCKS5| X --> OUT
```

Units (restart order): `tproxy-firewall` → `web-tg-backend` → `tproxy-server` → `caddy` (`WEB_TG_UNIT_NAMES`).

This is **not** the removed kit HTTP CONNECT webproxy (`:9450` Basic-auth).

## Enable

In `.data/.env` (see `.env.example`):

```
ENABLE_WEB_TG=1
WEB_TG_HOSTNAME=static.example.com
WEB_TG_BIND_IP=203.0.113.10
WEB_TG_NAT_INFO=127.0.0.1:203.0.113.10   # or omit — render defaults 127.0.0.1:<first IPv4 in IN_INGRESS>
ACME_EMAIL=ops@example.com
SOCKS_PASSWORD=<same as kit SOCKS — required for render>
```

Optional (defaults shown): `WEB_TG_CARRIER_MODE=websocket` (default when `make web-tg-add` has no `MODE=`), `WEB_TG_SITE_ROOT=/srv/tproxy-site`, `WEB_TG_TPROXY_PORT=18080`, `WEB_TG_ADMIN_PORT=8081`, `WEB_TG_BACKEND_PORT=2398`, `WEB_TG_BACKEND_STATS_PORT=2399`.

`SOCKS_USER` / `SOCKS_PASSWORD` / `SOCKS_PORT` come from the kit SOCKS block — render embeds them into teleproxy `config.toml`.

Binaries required on host: `/usr/local/bin/caddy`, `/usr/local/bin/tproxy-server`.  
Teleproxy image: `ghcr.io/teleproxy/teleproxy:$TELEPROXY_VERSION` (pulled by `make images` when Web Telegram **or** MTProxy is enabled).

## First boot

Without `.data/web-tg/profiles.json`, **render fails** (`make web-tg-add` first).

1. Set `ENABLE_WEB_TG=1` and required env (above) in `.data/.env`.
2. Install host binaries (`caddy`, `tproxy-server`) under `/usr/local/bin/`.
3. `make web-tg-add NAME=default` — creates SSOT secret in `.data/web-tg/profiles.json` (prints secret once).
4. Apply one of:
   - `make web-tg-ensure` — render → install `/etc/*` → restart units; or
   - `sudo make deploy-host` — L3 runs render+install when enabled (start/ensure separately if units not yet active); or
   - `make web-tg-install` — render + install only (no restart).
5. Verify: `make verify-web-tg` then `make check 12` / `make web-tg-smoke`.

Later: `make refresh-full` ends with `web-tg-ensure` (no-op if `ENABLE_WEB_TG=0`).

## Operator commands

| Make | Purpose |
|------|---------|
| `make web-tg-list` | Profiles + **carrier mode** + masked secrets |
| `make web-tg-add NAME=` | New/update; **rotates secret** (clients re-import); new default **websocket**; `MODE=` override → ensure |
| `make web-tg-carrier NAME= MODE=` | Flip `carrier_mode` only; **secret unchanged** → ensure |
| `make web-tg-rotate NAME=` | Rotate secret only; **mode unchanged** (refuses unknown) → ensure |
| `make web-tg-remove NAME=` | Remove profile by name (refuses last profile) → ensure |
| `make web-tg-ensure` | Render → install `/etc/*` → restart units |
| `make web-tg-install` | Render → install only (no restart; needs root for install) |
| `make verify-web-tg` | Template/build gates (no root) |
| `make check 12` / `web-tg-smoke` | Live phase 12 (units/listen/HTTPS/**carrier_mode**) |

## Carrier modes

Per-profile field in `.data/web-tg/profiles.json` (not `config.json`). If the field is absent, tproxy treats it as `https` (`make web-tg-list` shows CARRIER fallback). New profiles: `WEB_TG_CARRIER_MODE` (default `websocket`); `MODE=` overrides. Flip a **live** profile with `make web-tg-carrier` — **not** `web-tg-add` (add rotates secret). `tproxy-server` selects the mode from the profile; **no client-side setting**.

| mode | behavior | trade-off |
|------|----------|-----------|
| `https` | serialized POST `/api/v1/up` + long-poll `/api/v1/down` | **legacy**; TLS session churn / correlation |
| `https-lanes` | independent HTTP lanes | better RTT, still many short requests |
| `websocket` | one multiplexed `GET /api/v1/ws` | **recommended** |
| `websocket-lanes` | one WS per stream | best HOL isolation; more handshakes (macOS WebKit may serialize) |

### Why `https` churns

Example DPI audit (`carrier_mode=https`): ~**987** short TLS sessions / 10 min, up to **129** new 4-tuples / 60 s, **24** parallel, ~**33** packets/session — serialized long-poll looks like bursty same-SNI reconnects.

### Why `websocket`

One long-lived WebSocket multiplexes streams → **target after soak**: **one** WS, **&lt;10** new 4-tuples / 60 s, no flood of `POST /api/v1/up|down` (measure; not a guaranteed fact).

### Score honesty

This change targets **P3 (L7)** and **P6 (flow shape)** only. It does **not** fix **DPI P1** (WebKit JA4) or **DPI P5** (RU ASN / no CDN). **DPI score ~65.5** without browser-class client **and** CDN/IP move (unrelated to MTProxy SNI «9+»).

### Switch / staging / rollback

```bash
# typical existing (flip mode; secret unchanged)
make web-tg-carrier NAME=default MODE=websocket && make web-tg-ensure

# typical new
make web-tg-add NAME=<name> && make web-tg-ensure

# staging (pin MODE=websocket even if .env has https)
make web-tg-add NAME=staging MODE=websocket && make web-tg-ensure
# verify staging link in Telegram → then flip default via carrier

# rollback
make web-tg-carrier NAME=default MODE=https && make web-tg-ensure
```

`make web-tg-add NAME=` → `WEB_TG_CARRIER_MODE` (default `websocket`); `MODE=` overrides. Existing `https` rows stay until `web-tg-carrier`.

Expected after `websocket` + ensure: loopback `GET /api/v1/ws` + `101 Switching Protocols`; not hundreds of short HTTPS carrier POSTs.



SSOT secrets: `.data/web-tg/profiles.json`, `.data/web-tg/token.key` (token auto-generated on first render if missing).  
Host copies (derived): `/etc/tproxy-server`, `/etc/caddy/Caddyfile.kit`, `/etc/web-tg-backend/config.toml`, `WEB_TG_SITE_ROOT` (default `/srv/tproxy-site`).

Site HTML/robots/sitemap are rendered from `WEB_TG_HOSTNAME` (placeholder in `config/web-tg/site/`).

`tproxy-server.service` declares `Requires=tproxy-firewall` and `Wants/After=web-tg-backend` in the main unit (no `tproxy-server.service.d/backend.conf` drop-in).

## Lifecycle

- `make build` / `render-config` renders `.data/build/web-tg/` when enabled (does not install).
- `make refresh-full` ends with `web-tg-ensure` (no-op if disabled).
- Stock host `mtproxy.service` **Conflicts** with `web-tg-backend` — keep stock ME disabled when Web Telegram is on.

## Conflict with compose MTProxy

Docker `vpn-teleproxy` (kit MTProxy on loopback publish) can coexist.  
Host stock ME + ipt2socks egress must stay off while web-backend runs.

## Host remove

`sudo make host-remove` also disables/removes L3 Web Telegram systemd units (`WEB_TG_UNIT_NAMES`) and the Caddy `20-kit.conf` drop-in. It does **not** delete `/etc/tproxy-server`, site files under `WEB_TG_SITE_ROOT`, or `.data/web-tg/` secrets.

## Related

- Port / inbound policy: [PORT-443.md](./PORT-443.md)
- Preflight phase 12: [CHECK.md](./CHECK.md)
- Compose MTProxy (separate): [MTPROXY.md](./MTPROXY.md)
