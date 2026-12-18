# PlayText live room server

The room server for live multiplayer games (Phase 13, `docs/LIVE_GAMES_PLAN.md`). It began as the L0 spike and grows Part by Part (S1–S4 in `docs/phases/13_LiveServer_Eights.md`). TypeScript on Node 22.13+, one dependency (`ws`) plus Node's built-in `node:sqlite`.

## What it has

Built Part by Part: the L0 spike, then S1–S4.

| Area | What it does |
|---|---|
| Rooms | Keyed by ID; per-room member ids (tokens never broadcast); host = earliest-joined present member; one-shot `full` status for a full room (no lasting connection) |
| Waiting room (S1) | Ready toggles, the 3-second countdown, the host's early `start`, house rules (`rules`); `leaveRoom`; a member away 10 minutes leaves the room but keeps their id and crowns for a return (S3) |
| Games | Deal with server-chosen seats and a 64-bit seed (as a decimal string); moves with ordering (`expectSeq`) and `conflict`; 40 s turn timer, `!skip`, the first `ack` sets the turn, later acks checked (`desync`); reconnect with `gameId` / `gameSeq` (only missed moves resent) |
| Room life (S2) | Player states, leave game (`!leave:<seat>`), end votes, auto-skip escalation, the log cap; crowns (`wins`), `ended` reasons, 2-minute abandonment |
| Versions (S3) | `pv` check; a supported `rv` range per game at `hello`, and the highest ready `rv` at the deal |
| Storage (S3) | Room records in SQLite for 30 days idle and a daily backup; SIGTERM saves live games and sends close code 1012, and start restores them; a game lost in a crash is rebuilt from a phone's move log (`needLog` / `log`) |
| Chat (S4) | `emote` / `quick` ids 0–7, relayed to the whole room with the sender's member id; a 2 s cooldown per member drops faster ones silently |
| Limits | Per socket: 10 frames a second (burst 30), 1 KB inbound frames (20 KB for an asked-for `log`). Global (S4): 50,000 rooms in memory, 20,000 sockets, 120 hellos per IP per minute, each closing with 1013 |
| Operations (S4) | One JSON log line per event; `/health` |

## Limits

- Over a global limit the socket closes with **1013** ("try again later"), and the phone shows Couldn't connect. Each refusal logs `{"event":"limit","kind":"rooms"|"sockets"|"hellos"}` (at most once a minute per kind, without the IP).
- The per-IP count uses the `X-Forwarded-For` header Caddy sets, trusted only from 127.0.0.1. Anything else counts by the socket's own address.
- **`LIMIT_EXEMPT_IPS`** (comma-separated) exempts IPs from the hello limit, for load tests only. Without it, one load machine gets 120 sockets a minute.
  - Locally: `LIMIT_EXEMPT_IPS=127.0.0.1 npm start`.
  - On the Droplet, before a load test from a temporary Droplet: `sudo systemctl edit playtext-live`, add the two lines below, save, then `sudo systemctl restart playtext-live`. Afterwards run `sudo systemctl revert playtext-live && sudo systemctl restart playtext-live`, and destroy the temporary Droplet.

```ini
[Service]
Environment=LIMIT_EXEMPT_IPS=<the temporary Droplet's public IPv4>
```

If the load test's sockets still close with 1013 after the first 120, the load machine is connecting over IPv6: add its IPv6 address to the list too (comma-separated).

## Logs and `/health`

- **Logs** go to stdout (journald), one JSON object per line, never tokens or names. A room appears as the first 8 characters of its id, since the whole id is the invite. Events: `roomCreated`, `deal` (players, spectators, `rv`), `gameEnded` (`reason`, moves), `recovery` (`asked`, `refused`, `restored`, `abandoned`), `limit`, plus `restored`, `shutdown`, `expired` and `backup`. Failures (`storeFailed` and others) go to stderr.
- **`/health`** returns:
  - `rooms` and `games` in memory
  - `members`: phones in a room
  - `spectators`: of those, the ones watching a game they aren't in
  - `dealsLastHour`, `sockets`, `uptimeS`, `rssMB`
  - `version`, from `package.json`, so you can see a deploy landed

## Uptime monitor

Set up once, by you: a free monitor such as [UptimeRobot](https://uptimerobot.com), an HTTP(S) keyword monitor on `https://live.1612125.xyz/health` every 5 minutes, alerting by email when the keyword `"ok":true` is missing.

## Storage

- **Node 22.13 or newer** (`node:sqlite`), on the Droplet and on your Mac, where `deploy.sh` runs the tests first. Your nvm default is 20.17, so switch it once: `nvm alias default 26`.
- Everything lives in `DATA_DIR` (`/var/lib/playtext-live` on the Droplet, `./data` locally): `rooms.db` (SQLite, WAL mode, so also `rooms.db-wal` and `rooms.db-shm`) and `backup/rooms-YYYYMMDD.db`, one copy per UTC day, newest 7 kept.
- `rooms.db` holds room records (members with their tokens, names and crowns; host; rules; the game counter) and, only between a shutdown and the next start, the live games. A room idle 30 days is deleted.
- The spike's `snapshot.json` is no longer read, so rooms from before S3 open fresh. Delete it (and `snapshot.json.loaded`) from `DATA_DIR` after the first S3 deploy.

### Restoring a backup

Backups are in `/var/lib/playtext-live/backup/rooms-YYYYMMDD.db` (UTC dates). Restoring one rolls every room back to that day: crowns, members and rules changed since then are lost, and live games end (their phones' logs can recover them). On the Droplet:

```bash
sudo systemctl stop playtext-live
cd /var/lib/playtext-live
sudo cp rooms.db rooms.db.before-restore
sudo rm -f rooms.db-wal rooms.db-shm
sudo cp backup/rooms-YYYYMMDD.db rooms.db
sudo chown playtext:playtext rooms.db
sudo systemctl start playtext-live
```

Check `/health`, then delete `rooms.db.before-restore` once you're happy.

## Working on it

```bash
npm install
npm test            # builds, then runs the tests in test/
npm start           # listens on 127.0.0.1:8787
npm run probe       # two clients against the local server
LIMIT_EXEMPT_IPS=127.0.0.1 npm start   # for a local load test (see Limits)
```

## One-time server setup

Done once on the Droplet, after the base setup (user `deploy`, firewall, Node, Caddy):

```bash
sudo useradd --system --no-create-home --shell /usr/sbin/nologin playtext
sudo mkdir -p /opt/playtext-live && sudo chown deploy:deploy /opt/playtext-live
```

Let `deploy` restart the service without a password (deploys run over SSH):

```bash
echo 'deploy ALL=(root) NOPASSWD: /usr/bin/systemctl restart playtext-live' | sudo tee /etc/sudoers.d/playtext-live && sudo chmod 440 /etc/sudoers.d/playtext-live && sudo visudo -c
```

From your Mac, copy the service and Caddy config up:

```bash
scp server/deploy/playtext-live.service server/deploy/Caddyfile deploy@live.1612125.xyz:~
```

Then on the Droplet:

```bash
sudo cp ~/playtext-live.service /etc/systemd/system/ && sudo systemctl daemon-reload && sudo systemctl enable playtext-live
```

## Deploying

From your Mac (needs Node 22.13+ locally, see Storage):

```bash
server/deploy/deploy.sh
```

It builds, runs the tests, copies `dist/` up, installs the one runtime dependency, restarts the service (live games are saved and restored) and prints `/health`.

The first time, switch Caddy from the placeholder page to the server, on the Droplet:

```bash
sudo cp ~/Caddyfile /etc/caddy/Caddyfile && sudo systemctl reload caddy
```

Check from anywhere:

```bash
curl https://live.1612125.xyz/health
```

Logs:

```bash
sudo journalctl -u playtext-live -f
```

## Measuring the L0 gate

**Latency and reconnect,** from your Mac (also once over a European VPN):

```bash
cd server && npm run probe -- --url wss://live.1612125.xyz
```

Gate: room open about 1 s or less, "to other player" p95 under 300 ms, reconnect under 2 s.

**Restart restores games:** start a small load test (`--rooms 20 --duration 600`), check `/health` shows `"games":20`, run `server/deploy/deploy.sh`, and check `/health` again right after: it should still show 20 games. (The load-test bots don't reconnect, so those games are abandoned 2 minutes later; reconnect speed is measured by the probe.)

**Capacity,** 10,000 sockets (2,500 rooms × 4), with the full protocol (ready, countdown, moves, emotes, one `leaveGame` per room per game). Exempt the load machine's IP first (see Limits). Run it from a temporary second Droplet in the same region (about a cent an hour, deleted afterwards) or from your Mac, and watch `htop` on the server:

```bash
ulimit -n 65535
```

```bash
node dist/tools/loadtest.js --url wss://live.1612125.xyz --rooms 2500 --players 4 --duration 300
```

Gate: all 10,000 sockets open, no conflicts or errors, no `abandoned` or `desync` games in the summary, and the server under 50% CPU.

**The S4 rerun,** 5,000 players from a temporary Droplet in the same region: `--rooms 1250 --players 4 --duration 300`. Pass: 0 failed, 0 errors, and memory under 800 MB (`free -m` on the server, or `rssMB` plus Caddy in `htop`).

The phone half of L0 (`URLSessionWebSocketTask` in the extension) waits for Phase 15 to finish, per the roadmap.
