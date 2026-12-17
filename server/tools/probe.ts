// Measures what the L0 gate asks for, from one machine, with two clients:
// room open time, move round trip and delivery to the other player, and
// reconnect-to-game time.
//
//   node dist/tools/probe.js --url wss://live.1612125.xyz --moves 40

import { TestClient, arg, fmt, percentile, randomId, type Frame } from './client.js';

const url = arg('url', 'ws://127.0.0.1:8787');
const moves = Number(arg('moves', '40'));

function waitFor(c: TestClient, pred: (f: Frame) => boolean): Promise<Frame> {
  return new Promise((resolve) => {
    const prev = c.onFrame;
    c.onFrame = (f, at) => {
      prev(f, at);
      if (pred(f)) {
        c.onFrame = prev;
        resolve(f);
      }
    };
  });
}

async function main(): Promise<void> {
  const roomId = randomId();
  const a = new TestClient(url, roomId, randomId(), 'Probe A');
  const openA = await a.opened;
  const b = new TestClient(url, roomId, randomId(), 'Probe B');
  const openB = await b.opened;

  const gameA = waitFor(a, (f) => f.t === 'game');
  const gameB = waitFor(b, (f) => f.t === 'game');
  a.ready();
  b.ready(); // the 3 s countdown then deals
  await Promise.all([gameA, gameB]);

  const roundTrips: number[] = [];
  const deliveries: number[] = [];
  for (let i = 0; i < moves; i++) {
    const mover = a.myTurn ? a : b;
    const other = mover === a ? b : a;
    const t0 = performance.now();
    const echo = waitFor(mover, (f) => f.t === 'moved').then(() => performance.now() - t0);
    const seen = waitFor(other, (f) => f.t === 'moved').then(() => performance.now() - t0);
    mover.move(`m${i}`);
    const [e, s] = await Promise.all([echo, seen]);
    roundTrips.push(e);
    deliveries.push(s);
  }

  // Reconnect: B drops and comes back to the same game.
  const gameId = b.gameId;
  const gameSeq = b.seq;
  b.close();
  await new Promise((r) => setTimeout(r, 200));
  const t0 = performance.now();
  const b2 = new TestClient(url, roomId, b.token, 'Probe B', { gameId, gameSeq });
  const back = await waitFor(b2, (f) => f.t === 'game');
  const reconnectMs = performance.now() - t0;

  console.log(`server:          ${url}`);
  console.log(`room open:       A ${fmt(openA)}, B ${fmt(openB)}   (gate: about 1 s or less)`);
  console.log(`echo to mover:   p50 ${fmt(percentile(roundTrips, 50))}, p95 ${fmt(percentile(roundTrips, 95))}   over ${moves} moves`);
  console.log(`to other player: p50 ${fmt(percentile(deliveries, 50))}, p95 ${fmt(percentile(deliveries, 95))}   (gate: p95 under 300 ms)`);
  console.log(`reconnect:       ${fmt(reconnectMs)} to the game frame, ${back.moves.length} missed moves resent   (gate: under 2 s)`);

  a.close();
  b2.close();
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
