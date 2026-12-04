# Fieldnotes on Render — fleet node (US, Ohio)

A Render **free Web Service** that presents as a tiny static journal
("Fieldnotes") and carries a private, UUID-authenticated **VLESS + WebSocket**
endpoint behind it. Same cover concept as the Ample app; same protocol shape
as the Cloady node.

## Layout

| File | Purpose |
|---|---|
| `Dockerfile` | Alpine + nginx + pinned Xray-core (checksum-verified at build) |
| `entrypoint.sh` | Renders configs from env, boots Xray (loopback) + nginx (`$PORT`) |
| `nginx.conf.template` | nginx front: cover page on `/`, WS proxy on `$WS_PATH` |
| `www/index.html` | The Fieldnotes cover page |
| `render.yaml` | Blueprint deploy path (alternative to the manual flow) |
| `xray-release-verified.json` | Archived GitHub API response used to pin the Xray version + SHA-256 |

## How it fits together

Render gives the service **one** public port (`$PORT`, default 10000) and
terminates TLS at its edge. Inside the container:

- **nginx** binds `0.0.0.0:$PORT`. `GET /` (and any non-WS path) serves the
  static Fieldnotes journal.
- Requests to exactly **`$WS_PATH`** with a WebSocket upgrade are proxied to
  **Xray** on `127.0.0.1:10001` (loopback only, never exposed).
- Xray runs a single VLESS inbound (WS transport, no TLS inside — Render's
  edge provides TLS, so clients connect with `security=tls` to the public
  `*.onrender.com` host on 443). Private-IP destinations are blackholed.

Xray alone can't serve the cover page (its WS listener only answers the WS
path and 404s everything else), which is why nginx sits in front. The WS
route is unaffected: nginx passes the upgrade through with a 3600s read
timeout for long-lived tunnels.

## Pinned Xray version

- **v26.11.9** (XTLS/Xray-core, published 2026-11-09) — the release the
  official GitHub API reported as `latest` on 2026-12-04.
- Asset `Xray-linux-64.zip`, **SHA-256
  `b651f7e1d9966ee2c1b1ee1bf8b52c72771824d3065dce96bbc8bcc19ed95f82`**,
  taken from the `digest` field of the official release asset record
  (`xray-release-verified.json` in this folder). The Dockerfile re-checks
  this hash on every build and fails if it doesn't match.
- Note: v26.11.9 logs a warning that the WebSocket transport is deprecated
  upstream in favour of XHTTP. WS still works and matches the rest of the
  fleet; revisit if a future pinned version removes it.

## Required environment variables

| Var | Required | Default | Notes |
|---|---|---|---|
| `UUID` | **yes** | — | VLESS client UUID. Service refuses to boot without it. Generate with `uuidgen`; record it in the fleet ledger, never in git. |
| `WS_PATH` | no | `/assets/journal-sync` | WebSocket path. Keep it looking like a static-asset route. |
| `PORT` | no | `10000` | Injected by Render automatically. |

## Deploy route A — Public Git Repository (manual)

1. Push this folder's contents to a **public** Git repo (the UUID is *not*
   in the repo — it only ever lives in Render env vars, so a public repo is
   safe; double-check no one committed a real UUID first).
2. Render dashboard → **New + → Web Service**.
3. Choose **Public Git Repository**, paste the repo URL, continue.
4. Settings: **Language/Runtime: Docker**, **Region: Ohio (US East)**,
   **Instance Type: Free**. Render detects the `Dockerfile` automatically.
5. **Environment variables:** add `UUID` = the generated UUID,
   `WS_PATH` = `/assets/journal-sync` (or a fresh path).
6. **Create Web Service.** First build downloads Xray (~17 MB) and verifies
   its checksum; watch the deploy log for `Configuration OK` from the
   entrypoint's `xray run -test`.
7. Note the service URL: `https://<name>.onrender.com`.

## Deploy route B — Blueprint

1. Push this folder (including `render.yaml`) to a Git repo (public or a
   connected private repo).
2. Render dashboard → **New + → Blueprint** → select the repo.
3. Render reads `render.yaml` (web service, free plan, Ohio, Docker) and
   prompts for `UUID` because it is marked `sync: false` — paste the
   generated UUID there. It is stored as a dashboard-only env var.
4. **Apply.** Same build/verification as route A.

## Client configuration

- Address: `<name>.onrender.com`, port **443**, TLS on (SNI = the host)
- Protocol: VLESS, UUID = the `UUID` env var, encryption none
- Transport: WebSocket, path = `WS_PATH` value, Host header = the host
- First connection after idle takes a while — see spin-down below.

## Post-deploy verification

1. **Cover page:** `curl -s https://<name>.onrender.com/ | head` → the
   Fieldnotes HTML.
2. **WS handshake** (proves the tunnel path reaches Xray):
   ```sh
   curl -s -o /dev/null -w "%{http_code}\n" \
     -H "Connection: Upgrade" -H "Upgrade: websocket" \
     -H "Sec-WebSocket-Version: 13" \
     -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
     https://<name>.onrender.com/assets/journal-sync
   ```
   Expect **101**. (A plain GET on the WS path returns 400 from Xray — that
   also proves reachability; a 404 means the path doesn't match `WS_PATH`.)
3. **Exit IP:** point a client (sing-box / v2rayN / Streisand) at the node
   and open an IP-echo page (e.g. `https://api.ipify.org`). Expect a Render
   datacenter IP in the US (Ohio region egress). Then run the fleet purity
   acceptance in `../PURITY_CHECK.md` against that IP and log the grade in
   `../LEDGER.md`.
4. **Logs:** Render dashboard → service → Logs should show
   `fieldnotes: nginx on :10000, xray ws on 127.0.0.1:10001/...` and no
   Xray config errors.

## Caveats

- **Spin-down:** free Web Services spin down after ~15 minutes without
  inbound traffic. The next request/connection cold-starts the container
  (typically tens of seconds). First WS connect after idle will be slow;
  retries succeed once warm. This is expected and accepted for this fleet.
- **750 free instance-hours/month** per workspace — one always-on-ish free
  service fits; don't deploy a second free service in the same workspace
  without doing the hours maths.
- **No card on file:** per fleet rules, nothing here may prompt for a
  payment method. If Render ever gates the free plan behind a card, stop
  and report rather than entering one.
- Egress purity is whatever Render's Ohio datacenter range gives — grade it
  with `PURITY_CHECK.md` after deployment, don't assume.

## Local test performed (2026-12-04)

- Downloaded the pinned `Xray-linux-64.zip` from the official GitHub
  release; `sha256sum -c` passed against the pinned digest; binary reports
  `Xray 26.11.9`.
- Rendered `config.json` with a dummy UUID using the entrypoint's exact
  heredoc; `python3 -m json.tool` valid; `xray run -test` → **Configuration
  OK** (plus the upstream WS-deprecation warning noted above).
- Live smoke test: started Xray with the rendered config; WebSocket upgrade
  request to the WS path returned **101 Switching Protocols**.
- `entrypoint.sh` passes `sh -n`; the nginx template's sed substitution was
  verified (all placeholders replaced, correct listen/location/proxy_pass).
- Not tested locally: `nginx -t` and a full `docker build` — neither nginx
  nor Docker is installed on this VM. The entrypoint runs both
  `xray run -test` and `nginx -t` at container boot and fails the deploy
  loudly if either config is bad, so a bad build surfaces in Render's
  deploy log immediately.
