# PlayText live room server

The room server for live multiplayer games (Phase 13, `docs/LIVE_GAMES_PLAN.md`). This is the **L0 spike**: enough of the protocol to measure the L0 gate on the real box. TypeScript on Node, one dependency (`ws`).

## What it has, and what's still to come

| Built (L0 spike + S1) | Comes later in Phase 13 |
|---|---|
| Rooms keyed by ID; per-room member ids (tokens never broadcast); host = earliest-joined present member | Leave game (`!leave:<seat>`), end votes, 5-auto-skip removal |
| Ready toggles, the 3-second countdown, the host's early `start`, house rules (`rules`) (S1) | Room records in SQLite for 30 days (the spike keeps rooms in memory, swept 10 min after they go quiet) |
| `leaveRoom`, and removing members away 10 minutes (S1) | Emotes and quick chat |
| One-shot `full` status for a full room (no lasting connection) | The `log` / `needLog` recovery after a crash |
| Deal with server-chosen seats and a 64-bit seed (as a decimal string) | |
| Moves with ordering (`expectSeq`) and `conflict` | |
| 40 s turn timer, `!skip`, the first `ack` sets the turn, later acks checked (`desync`) | |
| Rules version (`rv`) check before the deal; protocol version (`pv`) check | |
| Crowns (`wins`), `ended` reasons, 2-minute abandonment | |
| Reconnect with `gameId` / `gameSeq` (only missed moves resent) | |
| Restart: SIGTERM saves games and sends close code 1012; start restores them | |
| Rate limit per socket, 1 KB inbound frames, `/health` | |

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

From your Mac (needs Node 22+ locally):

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
