// Simulated rooms against a server, for the capacity gate, with the whole
// protocol. Each room has --players clients, who all ready up (the 3 s
// countdown deals); the player to move plays every --interval ms (with
// jitter), and about 1 move in 150 wins. Every bot sends an emote or quick
// phrase every 8–15 s. Once per game, with 3 or more seats in, one seat
// leaves the game after --leaveAfter moves, and the rest ack its `!leave`.
// Everyone readies again 2 s after a game ends.
//
// A server with the hello limit (120 per IP per minute) needs the load
// machine's IP in LIMIT_EXEMPT_IPS (server/README.md).
// Watch the box's CPU (`htop`) while it runs.
//
//   ulimit -n 65535   # the load-test machine needs file descriptors too
//   node dist/tools/loadtest.js --url wss://live.1612125.xyz --rooms 2500 --players 4 --duration 300
//
// Rooms connect --parallel at a time (default 20); a connection that takes
// longer than 10 s counts as failed instead of stalling the ramp.

import { TestClient, arg, fmt, percentile, randomId } from './client.js';

const url = arg('url', 'ws://127.0.0.1:8787');
const roomCount = Number(arg('rooms', '50'));
const players = Number(arg('players', '4'));
const interval = Number(arg('interval', '4000'));
const durationS = Number(arg('duration', '60'));
const parallel = Number(arg('parallel', '20'));
const leaveAfter = Number(arg('leaveAfter', '6'));
const connectTimeoutMs = 10_000;

const opens: number[] = [];
let window: number[] = [];
const all: number[] = [];
let movesTotal = 0;
let conflicts = 0;
let errors = 0;
let failedConnects = 0;
let abnormalCloses = 0;
let open = 0;
let chats = 0;
let chatsRelayed = 0;
let leaves = 0;
const endings = new Map<string, number>();

function startRoom(clients: TestClient[]): void {
  const pending = new Map<TestClient, { seq: number; at: number }>();

  for (const c of clients) {
    let timer: ReturnType<typeof setTimeout> | null = null;
    let leftGame = 0;
    // Chat at random, slower than the 2 s cooldown, so none is dropped.
    const chat = () => {
      const kind = Math.random() < 0.5 ? 'emote' : 'quick';
      if (c.ws.readyState === c.ws.OPEN) {
        c.chat(kind, Math.floor(Math.random() * 8));
        chats++;
      }
      setTimeout(chat, 8000 + Math.random() * 7000).unref();
    };
    setTimeout(chat, Math.random() * 8000).unref();
    const maybeLeave = () => {
      const seatsIn = c.seats.length - c.left.size;
      if (!c.inGame || leftGame === c.gameId || c.seq < leaveAfter || seatsIn < 3) return;
      if (c.seat !== c.gameId % c.seats.length) return; // one designated seat per game
      leftGame = c.gameId;
      leaves++;
      c.leaveGame();
    };
    const maybePlay = () => {
      if (!c.myTurn || timer) return;
      timer = setTimeout(() => {
        timer = null;
        if (!c.myTurn) return;
        const win = Math.random() < 1 / 150 ? c.seat : undefined;
        pending.set(c, { seq: c.move('p:QS', win), at: performance.now() });
      }, interval * (0.5 + Math.random()));
    };
    c.onFrame = (f, at) => {
      if (f.t === 'moved') {
        const p = pending.get(c);
        if (p && f.by === c.seat && f.seq === p.seq) {
          pending.delete(c);
          const ms = at - p.at;
          window.push(ms);
          all.push(ms);
          movesTotal++;
        }
      } else if (f.t === 'conflict') {
        conflicts++;
      } else if (f.t === 'error') {
        errors++;
      } else if (f.t === 'ended') {
        if (c === clients[0]) endings.set(f.reason, (endings.get(f.reason) ?? 0) + 1);
        setTimeout(() => c.ready(), 2000);
      } else if ((f.t === 'emote' || f.t === 'quick') && f.from === c.you) {
        chatsRelayed++;
      }
      maybeLeave();
      maybePlay();
    };
    c.ws.on('close', (code) => {
      open--;
      if (code !== 1000 && code !== 1005) abnormalCloses++;
    });
  }
  for (const c of clients) c.ready();
}

function withTimeout<T>(p: Promise<T>, ms: number): Promise<T> {
  return new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('timeout')), ms);
    p.then(
      (v) => {
        clearTimeout(t);
        resolve(v);
      },
      (e) => {
        clearTimeout(t);
        reject(e);
      },
    );
  });
}

async function connectRoom(): Promise<void> {
  const roomId = randomId();
  const settle = async (c: TestClient): Promise<boolean> => {
    try {
      opens.push(await withTimeout(c.opened, connectTimeoutMs));
      open++;
      return true;
    } catch {
      failedConnects++;
      c.ws.terminate();
      return false;
    }
  };
  // The host connects first so it's the earliest-joined member; the rest join together.
  const host = new TestClient(url, roomId, randomId(), 'Bot 0');
  if (!(await settle(host))) return;
  const others = Array.from({ length: players - 1 }, (_, p) => new TestClient(url, roomId, randomId(), `Bot ${p + 1}`));
  const ok = await Promise.all(others.map(settle));
  const joined = [host, ...others.filter((_, i) => ok[i])];
  if (joined.length >= 2) startRoom(joined);
}

async function main(): Promise<void> {
  console.log(`${roomCount} rooms × ${players} players = ${roomCount * players} sockets → ${url}`);
  const started = performance.now();

  const progress = setInterval(() => {
    console.log(`ramping: ${open} open, ${failedConnects} failed, ${((performance.now() - started) / 1000).toFixed(0)} s`);
  }, 10_000);

  let nextRoom = 0;
  const worker = async () => {
    while (nextRoom < roomCount) {
      nextRoom++;
      await connectRoom();
    }
  };
  await Promise.all(Array.from({ length: Math.min(parallel, roomCount) }, worker));
  clearInterval(progress);
  console.log(`ramped in ${((performance.now() - started) / 1000).toFixed(0)} s: ${open} open, ${failedConnects} failed; room open p95 ${fmt(percentile(opens, 95))}`);

  const report = setInterval(() => {
    const w = window;
    window = [];
    console.log(
      `open ${open}  moves/10s ${w.length}  p50 ${fmt(percentile(w, 50))}  p95 ${fmt(percentile(w, 95))}  p99 ${fmt(percentile(w, 99))}  conflicts ${conflicts}  errors ${errors}  closes ${abnormalCloses}`,
    );
  }, 10_000);

  await new Promise((res) => setTimeout(res, durationS * 1000));
  clearInterval(report);
  console.log('---');
  console.log(`sockets: ${open} open, ${failedConnects} failed to connect, ${abnormalCloses} closed abnormally`);
  console.log(`room open: p50 ${fmt(percentile(opens, 50))}, p95 ${fmt(percentile(opens, 95))}`);
  console.log(`moves: ${movesTotal}, echo p50 ${fmt(percentile(all, 50))}, p95 ${fmt(percentile(all, 95))}, p99 ${fmt(percentile(all, 99))}`);
  console.log(`conflicts ${conflicts}, errors ${errors}`);
  console.log(`chat: ${chats} sent, ${chatsRelayed} relayed back; leaves: ${leaves}`);
  console.log(`games ended: ${[...endings].map(([r, n]) => `${r} ${n}`).join(', ') || 'none'} (abandoned and desync should be 0)`);
  process.exit(0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
