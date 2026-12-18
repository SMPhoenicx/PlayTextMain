// PlayText live room server. Listens on localhost; Caddy terminates HTTPS in
// front of it and forwards wss://<host>/room/<roomID> and /health.

import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { WebSocketServer, WebSocket } from 'ws';
import { HelloLimiter, clientIp, deals, logEvent, logLimit, parseExempt, socketsFull } from './ops.js';
import { MAX_LOG_BYTES, parseInbound } from './protocol.js';
import { CloseCode, Room, admit, type Conn, type Member } from './room.js';
import { Store } from './store.js';

const PORT = Number(process.env.PORT ?? 8787);
const HOST = process.env.HOST ?? '127.0.0.1';
/** Holds `rooms.db` and `backup/`. */
const DATA_DIR = process.env.DATA_DIR ?? './data';
/** IPs the hello limit skips, comma-separated: only for load tests. */
const limiter = new HelloLimiter(Date.now, parseExempt(process.env.LIMIT_EXEMPT_IPS));
/** dist/src/ → package.json, which deploy.sh copies next to dist/. */
const VERSION = (JSON.parse(readFileSync(new URL('../../package.json', import.meta.url), 'utf8')) as { version: string }).version;

/** 128-bit room IDs in base64url are 22 characters; allow some slack. */
const ROOM_ID = /^[A-Za-z0-9_-]{16,64}$/;
const HELLO_TIMEOUT_MS = 10_000;
const HEARTBEAT_MS = 30_000;
const SWEEP_MS = 60_000;
/** A quiet room leaves memory after this long; its record stays in SQLite. */
const IDLE_ROOM_MS = 10 * 60_000;
/** Expiry and the daily backup are checked this often (each runs once a day at most). */
const MAINTENANCE_MS = 60 * 60_000;
/** Per-socket token bucket. */
const RATE_PER_SEC = 10;
const RATE_BURST = 30;

const rooms = new Map<string, Room>();
const startedAt = Date.now();

interface SocketState {
  roomId: string;
  ip: string;
  room: Room | null;
  member: Member | null;
  conn: Conn;
  alive: boolean;
  tokens: number;
  refilledAt: number;
}
const states = new WeakMap<WebSocket, SocketState>();

// MARK: restore

const store = new Store(DATA_DIR);

{
  // Games saved by the last graceful shutdown. A skipped one is still in its
  // room's record as never ended, so the phones' logs can recover it.
  const { games, skipped } = store.takeGames();
  let restored = 0;
  let failed = 0;
  for (const { roomId, game } of games) {
    try {
      const rec = store.loadRoom(roomId, Date.now());
      if (!rec) {
        failed++;
        continue;
      }
      rooms.set(roomId, Room.load(rec, game, undefined, store));
      restored++;
    } catch (e) {
      // One bad game (say, from a game dropped from the table) mustn't lose the rest.
      failed++;
      console.error(JSON.stringify({ event: 'restoreFailed', error: e instanceof Error ? e.message : 'unknown' }));
    }
  }
  logEvent('restored', { games: restored, failed, skipped });
}

// MARK: HTTP

const http = createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    let games = 0;
    let members = 0;
    let spectators = 0;
    for (const r of rooms.values()) {
      if (r.hasGame) games++;
      members += r.connectedCount;
      spectators += r.spectatorCount;
    }
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(
      JSON.stringify({
        ok: true,
        rooms: rooms.size,
        games,
        members,
        spectators,
        dealsLastHour: deals.lastHour(Date.now()),
        sockets: wss.clients.size,
        uptimeS: Math.round((Date.now() - startedAt) / 1000),
        rssMB: Math.round(process.memoryUsage().rss / 1e6),
        version: VERSION,
      }),
    );
    return;
  }
  res.writeHead(404).end();
});

// MARK: WebSocket

// Up to a log's size: parseInbound holds every other frame to 1 KB.
const wss = new WebSocketServer({ noServer: true, maxPayload: MAX_LOG_BYTES });

http.on('upgrade', (req, socket, head) => {
  const m = /^\/room\/([^/?#]+)$/.exec(req.url ?? '');
  const roomId = m?.[1];
  if (!roomId || !ROOM_ID.test(roomId)) {
    socket.write('HTTP/1.1 404 Not Found\r\n\r\n');
    socket.destroy();
    return;
  }
  const ip = clientIp(req.socket.remoteAddress, req.headers['x-forwarded-for']);
  // Before the upgrade, so the count is of sockets already open.
  const full = socketsFull(wss.clients.size);
  wss.handleUpgrade(req, socket, head, (ws) => {
    if (full) {
      logLimit('sockets', Date.now());
      // A malformed frame during the close handshake emits 'error'; unheard, it would crash the server.
      ws.on('error', () => ws.terminate());
      return ws.close(CloseCode.busy, 'busy');
    }
    onConnection(ws, roomId, ip);
  });
});

function onConnection(ws: WebSocket, roomId: string, ip: string): void {
  const conn: Conn = {
    send: (frame) => {
      if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(frame));
    },
    close: (code, reason) => ws.close(code, reason),
  };
  const st: SocketState = {
    roomId,
    ip,
    room: null,
    member: null,
    conn,
    alive: true,
    tokens: RATE_BURST,
    refilledAt: Date.now(),
  };
  states.set(ws, st);

  const helloTimer = setTimeout(() => {
    if (!st.member) ws.close(1008, 'hello');
  }, HELLO_TIMEOUT_MS);

  ws.on('pong', () => {
    st.alive = true;
  });

  ws.on('message', (data, isBinary) => {
    if (stopping) return; // the database is closed; the phone reconnects after 1012
    if (isBinary) return ws.close(1003, 'text only');
    if (!takeToken(st)) return conn.send({ t: 'error', code: 'rate' });
    const f = parseInbound(data.toString(), st.room?.awaitingLogFrom(st.member) ?? false);
    if (!f) return conn.send({ t: 'error', code: 'bad' });

    if (!st.member) {
      if (f.t !== 'hello') return conn.send({ t: 'error', code: 'bad' });
      if (!limiter.allow(st.ip)) return ws.close(CloseCode.busy, 'busy');
      const joined = admit(rooms, roomId, conn, f, undefined, store);
      if (!joined) return;
      st.room = joined.room;
      st.member = joined.member;
      clearTimeout(helloTimer);
      return;
    }
    st.room!.handle(st.member, conn, f);
  });

  ws.on('close', () => {
    clearTimeout(helloTimer);
    st.room?.disconnect(conn);
  });

  ws.on('error', () => ws.terminate());
}

function takeToken(st: SocketState): boolean {
  const now = Date.now();
  st.tokens = Math.min(RATE_BURST, st.tokens + ((now - st.refilledAt) / 1000) * RATE_PER_SEC);
  st.refilledAt = now;
  if (st.tokens < 1) return false;
  st.tokens -= 1;
  return true;
}

// MARK: housekeeping

const heartbeat = setInterval(() => {
  for (const ws of wss.clients) {
    const st = states.get(ws);
    if (!st) continue;
    if (!st.alive) {
      ws.terminate();
      continue;
    }
    st.alive = false;
    ws.ping();
  }
}, HEARTBEAT_MS);

const sweep = setInterval(() => {
  const now = Date.now();
  for (const [id, r] of rooms) {
    if (r.connectedCount === 0 && !r.busy && now - r.lastActive > IDLE_ROOM_MS) rooms.delete(id);
  }
  limiter.prune();
}, SWEEP_MS);

function maintain(): void {
  const now = Date.now();
  try {
    const expired = store.expire(now);
    if (expired > 0) logEvent('expired', { rooms: expired });
  } catch (e) {
    console.error(JSON.stringify({ event: 'expireFailed', error: e instanceof Error ? e.message : 'unknown' }));
  }
  try {
    const file = store.backup(now);
    if (file) logEvent('backup', { file });
  } catch (e) {
    console.error(JSON.stringify({ event: 'backupFailed', error: e instanceof Error ? e.message : 'unknown' }));
  }
}
maintain();
const maintenance = setInterval(maintain, MAINTENANCE_MS);

// MARK: shutdown (a deploy): save games, tell phones to reconnect

let stopping = false;
function shutdown(signal: string): void {
  if (stopping) return;
  stopping = true;
  clearInterval(heartbeat);
  clearInterval(sweep);
  clearInterval(maintenance);
  // Room records are already saved at every change; only live games need writing.
  const games = [...rooms].flatMap(([roomId, r]) => {
    const game = r.gameSnapshot();
    return game ? [{ roomId, game }] : [];
  });
  try {
    store.saveGames(games);
    store.close();
    logEvent('shutdown', { signal, games: games.length });
  } catch (e) {
    console.error(JSON.stringify({ event: 'saveGamesFailed', error: e instanceof Error ? e.message : 'unknown' }));
  }
  for (const ws of wss.clients) ws.close(1012, 'restarting');
  http.close();
  setTimeout(() => process.exit(0), 500).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

http.listen(PORT, HOST, () => console.log(`listening on ${HOST}:${PORT}`));
