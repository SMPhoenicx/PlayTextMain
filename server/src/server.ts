// PlayText live room server. Listens on localhost; Caddy terminates HTTPS in
// front of it and forwards wss://<host>/room/<roomID> and /health.

import { createServer } from 'node:http';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { WebSocketServer, WebSocket } from 'ws';
import { MAX_INBOUND_BYTES, parseInbound } from './protocol.js';
import { Room, admit, type Conn, type Member, type RoomSnapshot } from './room.js';

const PORT = Number(process.env.PORT ?? 8787);
const HOST = process.env.HOST ?? '127.0.0.1';
const DATA_DIR = process.env.DATA_DIR ?? './data';
const SNAPSHOT = join(DATA_DIR, 'snapshot.json');

/** 128-bit room IDs in base64url are 22 characters; allow some slack. */
const ROOM_ID = /^[A-Za-z0-9_-]{16,64}$/;
const HELLO_TIMEOUT_MS = 10_000;
const HEARTBEAT_MS = 30_000;
const SWEEP_MS = 60_000;
/** Spike only: L1 keeps room records (members, crowns) for 30 days idle. */
const IDLE_ROOM_MS = 10 * 60_000;
/** Per-socket token bucket. */
const RATE_PER_SEC = 10;
const RATE_BURST = 30;

const rooms = new Map<string, Room>();
const startedAt = Date.now();

interface SocketState {
  roomId: string;
  room: Room | null;
  member: Member | null;
  conn: Conn;
  alive: boolean;
  tokens: number;
  refilledAt: number;
}
const states = new WeakMap<WebSocket, SocketState>();

// MARK: restore

/**
 * Bumped when `RoomSnapshot` changes shape. 1 was the L0 spike's bare array,
 * 2 added member ids (S1), 3 per-seat states and votes (S2).
 */
const SNAPSHOT_VERSION = 3;

if (existsSync(SNAPSHOT)) {
  try {
    const file = JSON.parse(readFileSync(SNAPSHOT, 'utf8')) as { v?: unknown; rooms?: RoomSnapshot[] };
    if (file.v === SNAPSHOT_VERSION && Array.isArray(file.rooms)) {
      let failed = 0;
      for (const s of file.rooms) {
        // One bad room (say, a game dropped from the table) mustn't lose the rest.
        try {
          rooms.set(s.id, Room.restore(s));
        } catch {
          failed++;
        }
      }
      console.log(JSON.stringify({ event: 'restored', rooms: file.rooms.length - failed, failed }));
    } else {
      // An older server's games can't be restored into this one; their phones see the room fresh.
      console.log(JSON.stringify({ event: 'snapshotSkipped', reason: 'version' }));
    }
  } catch (e) {
    // The error text can quote the file, which holds tokens and names.
    console.error(JSON.stringify({ event: 'snapshotUnreadable', error: e instanceof Error ? e.name : 'unknown' }));
  }
  renameSync(SNAPSHOT, `${SNAPSHOT}.loaded`);
}

// MARK: HTTP

const http = createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    let games = 0;
    for (const r of rooms.values()) if (r.hasGame) games++;
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(
      JSON.stringify({
        ok: true,
        rooms: rooms.size,
        games,
        sockets: wss.clients.size,
        uptimeS: Math.round((Date.now() - startedAt) / 1000),
        rssMB: Math.round(process.memoryUsage().rss / 1e6),
      }),
    );
    return;
  }
  res.writeHead(404).end();
});

// MARK: WebSocket

const wss = new WebSocketServer({ noServer: true, maxPayload: MAX_INBOUND_BYTES });

http.on('upgrade', (req, socket, head) => {
  const m = /^\/room\/([^/?#]+)$/.exec(req.url ?? '');
  const roomId = m?.[1];
  if (!roomId || !ROOM_ID.test(roomId)) {
    socket.write('HTTP/1.1 404 Not Found\r\n\r\n');
    socket.destroy();
    return;
  }
  wss.handleUpgrade(req, socket, head, (ws) => onConnection(ws, roomId));
});

function onConnection(ws: WebSocket, roomId: string): void {
  const conn: Conn = {
    send: (frame) => {
      if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(frame));
    },
    close: (code, reason) => ws.close(code, reason),
  };
  const st: SocketState = {
    roomId,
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
    if (isBinary) return ws.close(1003, 'text only');
    if (!takeToken(st)) return conn.send({ t: 'error', code: 'rate' });
    const f = parseInbound(data.toString());
    if (!f) return conn.send({ t: 'error', code: 'bad' });

    if (!st.member) {
      if (f.t !== 'hello') return conn.send({ t: 'error', code: 'bad' });
      const joined = admit(rooms, roomId, conn, f);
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
    if (r.connectedCount === 0 && !r.hasGame && now - r.lastActive > IDLE_ROOM_MS) rooms.delete(id);
  }
}, SWEEP_MS);

// MARK: shutdown (a deploy): save games, tell phones to reconnect

let stopping = false;
function shutdown(signal: string): void {
  if (stopping) return;
  stopping = true;
  console.log(`${signal}: saving ${rooms.size} rooms`);
  clearInterval(heartbeat);
  clearInterval(sweep);
  try {
    mkdirSync(DATA_DIR, { recursive: true });
    const snaps = [...rooms.values()].filter((r) => r.hasGame || r.members.size > 0).map((r) => r.snapshot());
    writeFileSync(`${SNAPSHOT}.tmp`, JSON.stringify({ v: SNAPSHOT_VERSION, rooms: snaps }));
    renameSync(`${SNAPSHOT}.tmp`, SNAPSHOT);
  } catch (e) {
    console.error('snapshot failed', e);
  }
  for (const ws of wss.clients) ws.close(1012, 'restarting');
  http.close();
  setTimeout(() => process.exit(0), 500).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

http.listen(PORT, HOST, () => console.log(`listening on ${HOST}:${PORT}`));
