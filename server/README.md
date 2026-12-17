# PlayText live room server

The room server for live multiplayer games (Phase 13, `docs/LIVE_GAMES_PLAN.md`). It began as the L0 spike and grows Part by Part (S1–S4 in `docs/phases/13_LiveServer_Eights.md`). TypeScript on Node 22.13+, one dependency (`ws`) plus Node's built-in `node:sqlite`.

## What it has, and what's still to come

| Built (L0 spike, S1–S3) | Comes later in Phase 13 (S4) |
|---|---|
| Rooms keyed by ID; per-room member ids (tokens never broadcast); host = earliest-joined present member | Emotes and quick chat |
| Ready toggles, the 3-second countdown, the host's early `start`, house rules (`rules`) (S1) | Global limits (rooms, sockets, hellos per IP) |
| `leaveRoom`; a member away 10 minutes leaves the room but keeps their id and crowns for a return (S1, S3) | JSON event logs and more `/health` fields |
| One-shot `full` status for a full room (no lasting connection) | |
| Deal with server-chosen seats and a 64-bit seed (as a decimal string) | |
| Moves with ordering (`expectSeq`) and `conflict` | |
| 40 s turn timer, `!skip`, the first `ack` sets the turn, later acks checked (`desync`) | |
| Player states, leave game (`!leave:<seat>`), end votes, auto-skip escalation, the log cap (S2) | |
| Rules version (`rv`): a supported range per game at `hello`, and the highest ready `rv` at the deal (S3); protocol version (`pv`) check | |
| Crowns (`wins`), `ended` reasons, 2-minute abandonment | |
| Reconnect with `gameId` / `gameSeq` (only missed moves resent) | |
| Room records in SQLite for 30 days idle, a daily backup (S3) | |
| Restart: SIGTERM saves live games to SQLite and sends close code 1012; start restores them (S3) | |
| Crash recovery: a lost game is rebuilt from a phone's move log (`needLog` / `log`) (S3) | |
| Rate limit per socket, 1 KB inbound frames (20 KB for an asked-for `log`), `/health` | |

## Storage

- **Node 22.13 or newer** (`node:sqlite`), on the Droplet and on your Mac, where `deploy.sh` runs the tests first. Your nvm default is 20.17, so switch it once: `nvm alias default 26`.
- Everything lives in `DATA_DIR` (`/var/lib/playtext-live` on the Droplet, `./data` locally): `rooms.db` (SQLite, WAL mode, so also `rooms.db-wal` and `rooms.db-shm`) and `backup/rooms-YYYYMMDD.db`, one copy per UTC day, newest 7 kept.
- `rooms.db` holds room records (members with their tokens, names and crowns; host; rules; the game counter) and, only between a shutdown and the next start, the live games. A room idle 30 days is deleted.
- The spike's `snapshot.json` is no longer read, so rooms from before S3 open fresh. Delete it (and `snapshot.json.loaded`) from `DATA_DIR` after the first S3 deploy.

## Working on it

```bash
npm install
npm test            # builds, then runs the tests in test/
npm start           # listens on 127.0.0.1:8787
npm run probe       # two clients against the local server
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

**Capacity,** 10,000 sockets (2,500 rooms × 4). Run it from a temporary second Droplet in the same region (about a cent an hour, deleted afterwards) or from your Mac, and watch `htop` on the server:

```bash
ulimit -n 65535
```

```bash
node dist/tools/loadtest.js --url wss://live.1612125.xyz --rooms 2500 --players 4 --duration 300
```

Gate: all 10,000 sockets open, no conflicts or errors, and the server under 50% CPU.

The phone half of L0 (`URLSessionWebSocketTask` in the extension) waits for Phase 15 to finish, per the roadmap.
