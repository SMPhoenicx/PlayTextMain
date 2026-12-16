import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Room, CloseCode, type Conn, type Timers } from '../src/room.js';
import { ABANDON_MS, ACK_TIMEOUT_MS, PROTOCOL_VERSION, TURN_MS, type Hello } from '../src/protocol.js';

// MARK: fakes

class FakeTimers implements Timers {
  private t = 0;
  private nextId = 1;
  private pending = new Map<number, { at: number; fn: () => void }>();
  now(): number {
    return this.t;
  }
  set(fn: () => void, ms: number): unknown {
    const id = this.nextId++;
    this.pending.set(id, { at: this.t + ms, fn });
    return id;
  }
  clear(h: unknown): void {
    this.pending.delete(h as number);
  }
  advance(ms: number): void {
    const end = this.t + ms;
    for (;;) {
      let due: [number, { at: number; fn: () => void }] | undefined;
      for (const e of this.pending) if (e[1].at <= end && (!due || e[1].at < due[1].at)) due = e;
      if (!due) break;
      this.pending.delete(due[0]);
      this.t = due[1].at;
      due[1].fn();
    }
    this.t = end;
  }
}

class FakeConn implements Conn {
  frames: any[] = [];
  closed: { code: number; reason: string } | null = null;
  send(frame: object): void {
    this.frames.push(JSON.parse(JSON.stringify(frame)));
  }
  close(code: number, reason: string): void {
    this.closed = { code, reason };
  }
  last(t: string): any {
    return [...this.frames].reverse().find((f) => f.t === t);
  }
  all(t: string): any[] {
    return this.frames.filter((f) => f.t === t);
  }
}

const hello = (token: string, extra: Partial<Hello> = {}): Hello => ({
  t: 'hello',
  pv: PROTOCOL_VERSION,
  g: 'c8x',
  rv: 1,
  token,
  ...extra,
});

/** A room with `n` members connected, host first. */
function setup(n: number) {
  const timers = new FakeTimers();
  const room = new Room('room-0123456789abcdef', 'c8x', timers);
  const conns: FakeConn[] = [];
  const members = [];
  for (let i = 0; i < n; i++) {
    const c = new FakeConn();
    conns.push(c);
    members.push(room.hello(c, hello(`p${i}`, { name: `P${i}` }))!);
  }
  return { timers, room, conns, members };
}

/** Starts a game and returns, per seat, the member and connection. */
function started(n: number) {
  const s = setup(n);
  s.room.handle(s.members[0]!, { t: 'start' });
  const game = s.conns[0]!.last('game');
  const bySeat = (game.seats as string[]).map((tok) => {
    const i = s.members.findIndex((m) => m.token === tok);
    return { member: s.members[i]!, conn: s.conns[i]! };
  });
  return { ...s, game, bySeat };
}

// MARK: membership

test('hello adds members in join order and the first present member hosts', () => {
  const { conns } = setup(2);
  const room = conns[1]!.last('room');
  assert.deepEqual(room.members.map((m: any) => m.token), ['p0', 'p1']);
  assert.equal(room.host, 'p0');
});

test('host passes to the earliest-joined present member and back', () => {
  const { room, conns } = setup(3);
  room.disconnect(conns[0]!);
  assert.equal(conns[1]!.last('room').host, 'p1');
  const back = new FakeConn();
  room.hello(back, hello('p0'));
  assert.equal(back.last('room').host, 'p0');
});

test('a full room sends a one-shot status and closes', () => {
  const { room } = setup(6);
  const c = new FakeConn();
  assert.equal(room.hello(c, hello('p6')), null);
  const full = c.last('full');
  assert.equal(full.cap, 6);
  assert.equal(full.members.length, 6);
  assert.equal(full.inGame, false);
  assert.equal(c.closed?.code, CloseCode.full);
  assert.equal(room.members.size, 6);
});

test('a returning member gets in even when the room is full', () => {
  const { room, conns } = setup(6);
  room.disconnect(conns[3]!);
  const c = new FakeConn();
  assert.notEqual(room.hello(c, hello('p3')), null);
  assert.equal(c.closed, null);
});

test('a new socket for the same token replaces the old one', () => {
  const { room, conns } = setup(2);
  const c = new FakeConn();
  room.hello(c, hello('p1'));
  assert.equal(conns[1]!.closed?.code, CloseCode.replaced);
  room.disconnect(conns[1]!); // the old socket's close must not mark p1 away
  assert.equal(c.last('room').members[1].present, true);
});

test('an unknown protocol version gets the upgrade error', () => {
  const room = new Room('room-0123456789abcdef', 'c8x', new FakeTimers());
  const c = new FakeConn();
  assert.equal(room.hello(c, hello('p0', { pv: PROTOCOL_VERSION + 1 })), null);
  assert.equal(c.last('error').code, 'upgrade');
  assert.equal(c.closed?.code, CloseCode.upgrade);
});

// MARK: start

test('only the host starts, with at least 2 present', () => {
  const s = setup(2);
  s.room.handle(s.members[1]!, { t: 'start' });
  assert.equal(s.room.hasGame, false);
  s.room.disconnect(s.conns[1]!);
  s.room.handle(s.members[0]!, { t: 'start' });
  assert.equal(s.room.hasGame, false);
});

test('start deals every present player with a 64-bit seed and a 40 s turn for seat 0', () => {
  const { game, conns } = started(3);
  assert.equal(game.gameId, 1);
  assert.deepEqual([...game.seats].sort(), ['p0', 'p1', 'p2']);
  assert.match(game.seed, /^\d+$/);
  assert.ok(BigInt(game.seed) <= 2n ** 64n - 1n);
  assert.deepEqual(game.turn, { seat: 0, inMs: TURN_MS });
  assert.deepEqual(game.moves, []);
  for (const c of conns) assert.equal(c.last('game').gameId, 1);
});

test('a player on an older rules version is left out of the deal with the upgrade error', () => {
  const timers = new FakeTimers();
  const room = new Room('room-0123456789abcdef', 'c8x', timers);
  const conns = [new FakeConn(), new FakeConn(), new FakeConn()];
  const ms = [
    room.hello(conns[0]!, hello('p0', { rv: 2 }))!,
    room.hello(conns[1]!, hello('p1', { rv: 2 })),
    room.hello(conns[2]!, hello('p2', { rv: 1 })),
  ];
  room.handle(ms[0]!, { t: 'start' });
  const game = conns[0]!.last('game');
  assert.deepEqual([...game.seats].sort(), ['p0', 'p1']);
  assert.equal(game.rv, 2);
  assert.equal(conns[2]!.last('error').code, 'upgrade');
});

// MARK: moves

test('a legal move is broadcast with the next turn', () => {
  const { room, bySeat, conns } = started(3);
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 1, move: 'p:QS', next: 1 });
  for (const c of conns) {
    assert.deepEqual(c.last('moved'), { t: 'moved', gameId: 1, seq: 1, by: 0, move: 'p:QS', turn: { seat: 1, inMs: TURN_MS } });
  }
});

test('a move out of turn, with a stale seq or for another game is a conflict', () => {
  const { room, bySeat } = started(2);
  room.handle(bySeat[1]!.member, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 0 });
  assert.equal(bySeat[1]!.conn.last('conflict').seq, 0);
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 1 });
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 9, expectSeq: 1, move: 'd', next: 1 });
  assert.equal(bySeat[0]!.conn.all('conflict').length, 2);
  assert.equal(bySeat[0]!.conn.all('moved').length, 0);
});

test('a next or winner outside the seats is rejected', () => {
  const { room, bySeat } = started(2);
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 2 });
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 1, winner: 5 });
  assert.equal(bySeat[0]!.conn.all('error').length, 2);
  assert.equal(bySeat[0]!.conn.all('moved').length, 0);
});

test('a winning move ends the game and adds a crown', () => {
  const { room, bySeat, conns } = started(2);
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 1, move: 'p:QS', next: 1, winner: 0 });
  assert.deepEqual(conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'won', winner: 0 });
  assert.equal(room.hasGame, false);
  const winner = conns[0]!.last('room').members.find((m: any) => m.token === bySeat[0]!.member.token);
  assert.equal(winner.wins, 1);
  room.handle(room.members.get(room.host!)!, { t: 'start' });
  assert.equal(conns[0]!.last('game').gameId, 2);
});

// MARK: timer, skip and acks

test('the turn timer writes !skip, and the first ack sets the next turn', () => {
  const { room, timers, bySeat, conns } = started(3);
  timers.advance(TURN_MS);
  assert.deepEqual(conns[0]!.last('moved'), { t: 'moved', gameId: 1, seq: 1, by: null, move: '!skip', turn: null });
  // No player moves while the server waits for an ack.
  room.handle(bySeat[1]!.member, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 2 });
  assert.equal(bySeat[1]!.conn.all('conflict').length, 1);
  room.handle(bySeat[2]!.member, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  assert.deepEqual(conns[0]!.last('turn'), { t: 'turn', gameId: 1, seat: 1, inMs: TURN_MS });
  room.handle(bySeat[1]!.member, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 2 });
  assert.equal(conns[0]!.last('moved').seq, 2);
});

test('a later ack that disagrees ends the game as a desync, with no crown', () => {
  const { room, timers, bySeat, conns } = started(3);
  timers.advance(TURN_MS);
  room.handle(bySeat[1]!.member, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  room.handle(bySeat[2]!.member, { t: 'ack', gameId: 1, seq: 1, next: 1 }); // agrees
  assert.equal(room.hasGame, true);
  room.handle(bySeat[0]!.member, { t: 'ack', gameId: 1, seq: 1, next: 2 }); // disagrees
  assert.equal(conns[0]!.last('ended').reason, 'desync');
  assert.ok(conns[0]!.last('room').members.every((m: any) => m.wins === 0));
});

test('no ack within the timeout ends the game as abandoned', () => {
  const { timers, conns } = started(2);
  timers.advance(TURN_MS);
  timers.advance(ACK_TIMEOUT_MS);
  assert.equal(conns[0]!.last('ended').reason, 'abandoned');
});

test('an ack that names a winner ends the game with a crown', () => {
  const { room, timers, bySeat, conns } = started(2);
  timers.advance(TURN_MS);
  room.handle(bySeat[1]!.member, { t: 'ack', gameId: 1, seq: 1, next: 1, winner: 1 });
  assert.deepEqual(conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'won', winner: 1 });
});

test('spectators and stale acks are ignored', () => {
  const s = setup(2);
  s.room.handle(s.members[0]!, { t: 'start' });
  const spectator = new FakeConn();
  const spec = s.room.hello(spectator, hello('p9'))!;
  s.timers.advance(TURN_MS);
  s.room.handle(spec, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  s.room.handle(s.members[0]!, { t: 'ack', gameId: 1, seq: 7, next: 1 });
  assert.equal(s.conns[0]!.all('turn').length, 0);
  assert.equal(spectator.last('game').gameId, 1); // a spectator still gets the game
});

test('a desync report from a player ends the game', () => {
  const { room, bySeat, conns } = started(2);
  room.handle(bySeat[1]!.member, { t: 'desync', gameId: 1, seq: 0 });
  assert.equal(conns[0]!.last('ended').reason, 'desync');
});

// MARK: reconnect and abandonment

test('reconnecting to the same game gets only the missed moves; another game gets all of it', () => {
  const { room, bySeat } = started(2);
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 1, move: 'a', next: 1 });
  room.handle(bySeat[1]!.member, { t: 'move', gameId: 1, expectSeq: 2, move: 'b', next: 0 });
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 3, move: 'c', next: 1 });
  room.disconnect(bySeat[1]!.conn);

  const same = new FakeConn();
  room.hello(same, hello(bySeat[1]!.member.token, { gameId: 1, gameSeq: 1 }));
  assert.deepEqual(same.last('game').moves, ['b', 'c']);
  assert.equal(same.last('game').from, 1);

  const other = new FakeConn();
  room.hello(other, hello(bySeat[1]!.member.token, { gameId: 0, gameSeq: 3 }));
  assert.deepEqual(other.last('game').moves, ['a', 'b', 'c']);
  assert.equal(other.last('game').from, 0);
});

test('a game with no seated player connected is discarded after 2 minutes, unless one returns', () => {
  const first = started(2);
  first.room.disconnect(first.conns[0]!);
  first.room.disconnect(first.conns[1]!);
  first.timers.advance(ABANDON_MS - 1); // the turn ran out meanwhile; nobody was there to ack
  assert.equal(first.room.hasGame, true);
  const back = new FakeConn();
  const p0 = first.room.hello(back, hello('p0'))!;
  assert.equal(back.last('game').awaitingAck, 1);
  first.room.handle(p0, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  first.timers.advance(10_000); // past ABANDON_MS since the disconnect
  assert.equal(first.room.hasGame, true);

  const second = started(2);
  second.room.disconnect(second.conns[0]!);
  second.room.disconnect(second.conns[1]!);
  second.timers.advance(ABANDON_MS);
  assert.equal(second.room.hasGame, false);
});

// MARK: restart

test('a snapshot restores members, crowns, the game and the time left on the turn', () => {
  const { room, timers, bySeat } = started(2);
  room.handle(bySeat[0]!.member, { t: 'move', gameId: 1, expectSeq: 1, move: 'a', next: 1 });
  timers.advance(15_000);
  const snap = JSON.parse(JSON.stringify(room.snapshot()));

  const t2 = new FakeTimers();
  const restored = Room.restore(snap, t2);
  const c = new FakeConn();
  restored.hello(c, hello(bySeat[1]!.member.token, { gameId: 1, gameSeq: 0 }));
  const game = c.last('game');
  assert.deepEqual(game.moves, ['a']);
  assert.deepEqual(game.turn, { seat: 1, inMs: TURN_MS - 15_000 });
  assert.equal(game.seed, snap.current.seed);

  t2.advance(TURN_MS - 15_000);
  assert.equal(c.last('moved').move, '!skip');
});
