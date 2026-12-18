import { mock, test } from 'node:test';
import assert from 'node:assert/strict';
import { Room, CloseCode, admit, type Member, type RoomRecord, type RoomStore } from '../src/room.js';
import { Store } from '../src/store.js';
import {
  ABANDON_MS,
  ACK_TIMEOUT_MS,
  CHAT_COOLDOWN_MS,
  COUNTDOWN_MS,
  IDLE_MEMBER_MS,
  PROTOCOL_VERSION,
  TURN_MS,
  gameInfo,
  maxMoves,
  LOG_WAIT_MS,
  ROOM_TTL_MS,
  type Hello,
  type Inbound,
  type Log,
} from '../src/protocol.js';
import { FakeConn, FakeTimers, sentFrames, tempStore } from './fakes.js';
import { MAX_ROOMS } from '../src/ops.js';
import { OUTBOUND, RELAYED, fixture, matchesValid } from './fixtures.js';

// MARK: helpers

/** Every token starts with this, so the last test can scan all frames for leaks. */
const tok = (s: string) => `tkn_${s}`;

const hello = (token: string, extra: Partial<Hello> = {}): Hello => ({
  t: 'hello',
  pv: PROTOCOL_VERSION,
  g: 'e8s',
  rv: 1,
  token,
  ...extra,
});

const ROOM_ID = 'room-0123456789abcdef';
const newRoom = (timers = new FakeTimers(), store: Store | null = null) => new Room(ROOM_ID, 'e8s', timers, store);

/**
 * A graceful restart, as server.ts does it: the live game goes through the
 * games table, and the room comes back from its record on fresh timers.
 */
function restart(room: Room, store: Store, timers = new FakeTimers()): Room {
  const game = room.gameSnapshot();
  store.saveGames(game ? [{ roomId: room.id, game }] : []);
  const { games } = store.takeGames();
  return Room.load(store.loadRoom(room.id, timers.now())!, games[0]?.game ?? null, timers, store);
}

/**
 * Runs `fn` with e8s accepting rv 1 to `maxRv`, as a server deployed ahead of
 * an app update would, so the deal's own rv check has two versions to sort.
 */
function withMaxRv(maxRv: number, fn: () => void): void {
  const info = gameInfo('e8s')!;
  const saved = info.maxRv;
  info.maxRv = maxRv;
  try {
    fn();
  } finally {
    info.maxRv = saved;
  }
}

/** A room with `n` members connected, host first. Member i has token tkn_p<i> and id i + 1. */
function setup(n: number, store: Store | null = null) {
  const timers = new FakeTimers();
  const room = newRoom(timers, store);
  const conns: FakeConn[] = [];
  const members: Member[] = [];
  for (let i = 0; i < n; i++) {
    const c = new FakeConn();
    conns.push(c);
    members.push(room.hello(c, hello(tok(`p${i}`), { name: `P${i}` }))!);
  }
  return { timers, room, conns, members };
}

/** Everyone readies, the countdown deals, and per seat we get the member and connection. */
function started(n: number, store: Store | null = null) {
  const s = setup(n, store);
  for (const m of s.members) s.room.handle(m, m.conn!, { t: 'ready', on: true });
  s.timers.advance(COUNTDOWN_MS);
  const game = s.conns[0]!.last('game');
  const bySeat = (game.seats as number[]).map((id) => {
    const i = s.members.findIndex((m) => m.id === id);
    return { member: s.members[i]!, conn: s.conns[i]! };
  });
  return { ...s, game, bySeat };
}

const roomOf = (c: FakeConn) => c.last('room');

/** A frame from the player in `seat`, on their current socket. */
const act = (s: ReturnType<typeof started>, seat: number, f: Inbound) => {
  const m = s.bySeat[seat]!.member;
  s.room.handle(m, m.conn!, f);
};

const winsOf = (c: FakeConn) => roomOf(c).members.map((m: any) => m.wins);

// MARK: identity

test('members get ids 1, 2, 3 in join order, and each room frame names the receiver', () => {
  const { conns } = setup(3);
  const room = roomOf(conns[2]!);
  assert.deepEqual(room.members.map((m: any) => m.id), [1, 2, 3]);
  assert.equal(room.you, 3);
  assert.equal(roomOf(conns[0]!).you, 1);
  assert.equal(room.host, 1);
  assert.deepEqual(room.members[0], { id: 1, name: 'P0', wins: 0, ready: false, present: true });
});

test('a member id is stable across a reconnect and never reused after a removal', () => {
  const { room, conns, members } = setup(3);
  room.disconnect(conns[1]!);
  const back = new FakeConn();
  assert.equal(room.hello(back, hello(tok('p1')))!.id, 2);

  room.handle(members[2]!, members[2]!.conn!, { t: 'leaveRoom' });
  const again = new FakeConn();
  assert.equal(room.hello(again, hello(tok('p2')))!.id, 4); // a new member, not 3
  const fresh = new FakeConn();
  assert.equal(room.hello(fresh, hello(tok('p9')))!.id, 5);
});

test('a member with no name shows as Player N, and a cleared name brings it back', () => {
  const room = newRoom();
  const a = new FakeConn();
  room.hello(a, hello(tok('a'), { name: 'Sam' }));
  const b = new FakeConn();
  room.hello(b, hello(tok('b')));
  assert.deepEqual(roomOf(b).members.map((m: any) => m.name), ['Sam', 'Player 2']);

  const a2 = new FakeConn();
  room.hello(a2, hello(tok('a'))); // the phone cleared its name
  assert.deepEqual(roomOf(b).members.map((m: any) => m.name), ['Player 1', 'Player 2']);
  const a3 = new FakeConn();
  room.hello(a3, hello(tok('a'), { name: 'Sam' }));
  assert.equal(roomOf(b).members[0].name, 'Sam');
});

// MARK: host

test('host passes to the earliest-joined present member and back', () => {
  const { room, conns } = setup(3);
  room.disconnect(conns[0]!);
  assert.equal(roomOf(conns[1]!).host, 2);
  room.disconnect(conns[1]!);
  assert.equal(roomOf(conns[2]!).host, 3);
  const back = new FakeConn();
  room.hello(back, hello(tok('p0')));
  assert.equal(roomOf(back).host, 1);
  assert.equal(roomOf(conns[2]!).host, 1);
});

test('when the first member leaves the room, the next earliest present member hosts for good', () => {
  const { room, conns, members } = setup(3);
  room.handle(members[0]!, members[0]!.conn!, { t: 'leaveRoom' });
  assert.equal(roomOf(conns[1]!).host, 2);
  assert.deepEqual(roomOf(conns[1]!).members.map((m: any) => m.id), [2, 3]);
});

// MARK: joining and leaving

test('a full room sends a one-shot status with display names and closes', () => {
  const s = setup(5);
  const sixth = new FakeConn();
  s.room.hello(sixth, hello(tok('p5')));
  const c = new FakeConn();
  assert.equal(s.room.hello(c, hello(tok('p6'))), null);
  const full = c.last('full');
  assert.equal(full.cap, 6);
  assert.deepEqual(full.members.map((m: any) => m.name), ['P0', 'P1', 'P2', 'P3', 'P4', 'Player 6']);
  assert.equal(full.inGame, false);
  assert.equal(c.closed?.code, CloseCode.full);
  assert.equal(s.room.members.size, 6);
});

test('a returning member gets in even when the room is full', () => {
  const { room, conns } = setup(6);
  room.disconnect(conns[3]!);
  const c = new FakeConn();
  assert.notEqual(room.hello(c, hello(tok('p3'))), null);
  assert.equal(c.closed, null);
});

test('a new socket for the same token replaces the old one', () => {
  const { room, conns } = setup(2);
  const c = new FakeConn();
  room.hello(c, hello(tok('p1')));
  assert.equal(conns[1]!.closed?.code, CloseCode.replaced);
  room.disconnect(conns[1]!); // the old socket's close must not mark p1 away
  assert.equal(roomOf(c).members[1].present, true);
});

test('an unknown protocol version gets the upgrade error', () => {
  const room = newRoom();
  const c = new FakeConn();
  assert.equal(room.hello(c, hello(tok('p0'), { pv: PROTOCOL_VERSION + 1 })), null);
  assert.equal(c.last('error').code, 'upgrade');
  assert.equal(c.closed?.code, CloseCode.upgrade);
});

test('leaveRoom removes the member at once, closes their socket and ignores their later frames', () => {
  const { room, conns, members } = setup(3);
  room.handle(members[1]!, members[1]!.conn!, { t: 'leaveRoom' });
  assert.equal(room.members.size, 2);
  assert.equal(conns[1]!.closed?.code, CloseCode.left);
  assert.deepEqual(roomOf(conns[0]!).members.map((m: any) => m.id), [1, 3]);
  const before = conns[0]!.frames.length;
  room.handle(members[1]!, conns[1]!, { t: 'ready', on: true }); // raced the close
  assert.equal(conns[0]!.frames.length, before);
  room.disconnect(conns[1]!); // its socket closing changes nothing
  assert.equal(conns[0]!.frames.length, before);
});

test('a player leaving the room mid-game leaves the game first', () => {
  const s = started(3);
  act(s, 0, { t: 'leaveRoom' });
  assert.equal(s.room.members.size, 2);
  const other = s.bySeat[1]!.conn;
  assert.deepEqual(other.last('moved'), { t: 'moved', gameId: 1, seq: 1, by: null, move: '!leave:0', turn: null });
  assert.deepEqual(other.last('player'), { t: 'player', id: s.bySeat[0]!.member.id, state: 'left' });
  act(s, 1, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  assert.deepEqual(other.last('turn'), { t: 'turn', gameId: 1, seat: 1, inMs: TURN_MS });
});

test('a late joiner with space left spectates the game in progress', () => {
  const { room, game } = started(2);
  const c = new FakeConn();
  const m = room.hello(c, hello(tok('late')))!;
  assert.equal(c.last('game').gameId, game.gameId);
  assert.equal(c.last('game').seats.includes(m.id), false);
});

// MARK: ready and countdown

test('the countdown starts when every present member is ready, and deals at zero', () => {
  const { room, timers, conns, members } = setup(3);
  room.handle(members[0]!, members[0]!.conn!, { t: 'ready', on: true });
  room.handle(members[1]!, members[1]!.conn!, { t: 'ready', on: true });
  assert.equal(conns[0]!.all('countdown').length, 0);
  assert.equal(roomOf(conns[2]!).members[1].ready, true);
  room.handle(members[2]!, members[2]!.conn!, { t: 'ready', on: true });
  for (const c of conns) assert.deepEqual(c.last('countdown'), { t: 'countdown', inMs: COUNTDOWN_MS });
  timers.advance(COUNTDOWN_MS - 1);
  assert.equal(room.hasGame, false);
  timers.advance(1);
  assert.equal(room.hasGame, true);
  const game = conns[0]!.last('game');
  assert.deepEqual([...game.seats].sort(), [1, 2, 3]);
  assert.equal(conns[0]!.all('countdown').length, 1); // the game frame ends it; no null
  assert.ok(roomOf(conns[0]!).members.every((m: any) => !m.ready));
});

test('away members do not hold up the countdown, and one alone never starts it', () => {
  const { room, conns, members } = setup(3);
  room.disconnect(conns[2]!);
  room.handle(members[0]!, members[0]!.conn!, { t: 'ready', on: true });
  assert.equal(conns[0]!.all('countdown').length, 0);
  room.handle(members[1]!, members[1]!.conn!, { t: 'ready', on: true });
  assert.equal(conns[0]!.last('countdown').inMs, COUNTDOWN_MS);
});

for (const [what, cancel] of [
  ['an un-ready', (s: ReturnType<typeof setup>) => s.room.handle(s.members[1]!, s.members[1]!.conn!, { t: 'ready', on: false })],
  ['a leave', (s: ReturnType<typeof setup>) => s.room.handle(s.members[1]!, s.members[1]!.conn!, { t: 'leaveRoom' })],
  ['a disconnect', (s: ReturnType<typeof setup>) => s.room.disconnect(s.conns[1]!)],
  ['a newcomer joining', (s: ReturnType<typeof setup>) => s.room.hello(new FakeConn(), hello(tok('new')))],
] as const) {
  test(`${what} cancels the countdown`, () => {
    const s = setup(3);
    for (const m of s.members) s.room.handle(m, m.conn!, { t: 'ready', on: true });
    s.timers.advance(1_000);
    const before = s.conns[0]!.all('countdown').length;
    cancel(s);
    const after = s.conns[0]!.all('countdown').slice(before).map((f) => f.inMs);
    assert.deepEqual(after, [null]); // cancelled, not restarted, even if everyone left is ready
    s.timers.advance(COUNTDOWN_MS * 2);
    assert.equal(s.room.hasGame, false);
  });
}

test('after a cancel, a ready toggle starts a fresh countdown', () => {
  const s = setup(3);
  for (const m of s.members) s.room.handle(m, m.conn!, { t: 'ready', on: true });
  s.room.disconnect(s.conns[2]!);
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'ready', on: false });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'ready', on: true });
  assert.equal(s.conns[0]!.last('countdown').inMs, COUNTDOWN_MS);
  s.timers.advance(COUNTDOWN_MS);
  assert.deepEqual([...s.conns[0]!.last('game').seats].sort(), [1, 2]);
});

test('a reconnect never starts a countdown by itself', () => {
  const s = setup(2);
  for (const m of s.members) s.room.handle(m, m.conn!, { t: 'ready', on: true });
  s.room.disconnect(s.conns[1]!); // cancels
  const c = new FakeConn();
  s.room.hello(c, hello(tok('p1'))); // back, still ready: everyone present is ready again
  assert.equal(c.all('countdown').length, 0);
  s.timers.advance(COUNTDOWN_MS * 2);
  assert.equal(s.room.hasGame, false);
});

test(`a ready member's new socket during the countdown gets the time left`, () => {
  const { room, timers, members } = setup(2);
  for (const m of members) room.handle(m, m.conn!, { t: 'ready', on: true });
  timers.advance(1_200);
  const c = new FakeConn();
  room.hello(c, hello(tok('p1'))); // replaces p1's socket; everyone present is still ready
  assert.deepEqual(c.last('countdown'), { t: 'countdown', inMs: COUNTDOWN_MS - 1_200 });
});

test('a ready member back from away during the countdown gets the time left', () => {
  const { room, timers, conns, members } = setup(3);
  room.handle(members[2]!, members[2]!.conn!, { t: 'ready', on: true });
  room.disconnect(conns[2]!); // away, still ready
  room.handle(members[0]!, members[0]!.conn!, { t: 'ready', on: true });
  room.handle(members[1]!, members[1]!.conn!, { t: 'ready', on: true }); // starts it
  timers.advance(1_000);
  const c = new FakeConn();
  room.hello(c, hello(tok('p2'))); // still ready, so everyone present is
  assert.deepEqual(c.last('countdown'), { t: 'countdown', inMs: COUNTDOWN_MS - 1_000 });
  timers.advance(COUNTDOWN_MS - 1_000);
  assert.deepEqual([...c.last('game').seats].sort(), [1, 2, 3]);
});

test('a countdown that reaches zero but fails the rules-version check is called off', () => withMaxRv(2, () => {
  const timers = new FakeTimers();
  const room = newRoom(timers);
  const conns = [new FakeConn(), new FakeConn(), new FakeConn()];
  const ms = [
    room.hello(conns[0]!, hello(tok('p0'), { rv: 2 }))!,
    room.hello(conns[1]!, hello(tok('p1'), { rv: 1 }))!,
    room.hello(conns[2]!, hello(tok('p2'), { rv: 1 }))!,
  ];
  for (const m of ms) room.handle(m, m.conn!, { t: 'ready', on: true });
  timers.advance(COUNTDOWN_MS);
  assert.equal(room.hasGame, false);
  assert.deepEqual(conns[0]!.all('countdown').map((f) => f.inMs), [COUNTDOWN_MS, null]);
  assert.equal(conns[1]!.last('error').code, 'upgrade');
}));

test('the host starting during the countdown deals once', () => {
  const { room, timers, conns, members } = setup(2);
  for (const m of members) room.handle(m, m.conn!, { t: 'ready', on: true });
  room.handle(members[0]!, members[0]!.conn!, { t: 'start' });
  timers.advance(COUNTDOWN_MS * 2);
  assert.equal(conns[0]!.all('game').length, 1);
  assert.equal(conns[0]!.all('error').length, 0);
});

test('frames still arriving on a replaced socket are ignored', () => {
  const { room, conns, members } = setup(2);
  const fresh = new FakeConn();
  room.hello(fresh, hello(tok('p1')));
  room.handle(members[1]!, conns[1]!, { t: 'leaveRoom' }); // in flight on the old socket
  room.handle(members[1]!, conns[1]!, { t: 'ready', on: true });
  assert.equal(fresh.closed, null);
  assert.equal(room.members.size, 2);
  assert.equal(roomOf(fresh).members[1].ready, false);
});

test('ready during a game is refused', () => {
  const { room, bySeat } = started(2);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'ready', on: true });
  assert.equal(bySeat[0]!.conn.last('error').code, 'bad');
});

// MARK: start and the deal

test('the host deals early once 2 are ready; a non-host or fewer than 2 ready is refused', () => {
  const { room, conns, members } = setup(3);
  room.handle(members[0]!, members[0]!.conn!, { t: 'start' });
  assert.equal(conns[0]!.last('error').code, 'bad');
  room.handle(members[1]!, members[1]!.conn!, { t: 'ready', on: true });
  room.handle(members[0]!, members[0]!.conn!, { t: 'start' });
  assert.equal(conns[0]!.all('error').length, 2);
  room.handle(members[2]!, members[2]!.conn!, { t: 'ready', on: true });
  room.handle(members[1]!, members[1]!.conn!, { t: 'start' });
  assert.equal(conns[1]!.last('error').code, 'bad');
  assert.equal(room.hasGame, false);

  room.handle(members[0]!, members[0]!.conn!, { t: 'start' }); // the host needn't be ready
  assert.equal(room.hasGame, true);
  assert.deepEqual([...conns[0]!.last('game').seats].sort(), [2, 3]);
});

test('spectators are exactly the members who were not ready, or ready but away', () => {
  const { room, conns, members } = setup(5);
  room.handle(members[1]!, members[1]!.conn!, { t: 'ready', on: true });
  room.handle(members[3]!, members[3]!.conn!, { t: 'ready', on: true });
  room.handle(members[4]!, members[4]!.conn!, { t: 'ready', on: true });
  room.handle(members[2]!, members[2]!.conn!, { t: 'ready', on: true });
  room.disconnect(conns[2]!); // ready but away: spectates
  room.handle(members[0]!, members[0]!.conn!, { t: 'start' });
  const game = conns[3]!.last('game');
  assert.deepEqual([...game.seats].sort(), [2, 4, 5]);
  assert.equal(conns[0]!.last('game').gameId, 1); // spectators get the game too
});

test('the deal sends a 64-bit seed and a 40 s turn for seat 0', () => {
  const { game, conns } = started(3);
  assert.equal(game.gameId, 1);
  assert.match(game.seed, /^\d+$/);
  assert.ok(BigInt(game.seed) <= 2n ** 64n - 1n);
  assert.deepEqual(game.turn, { seat: 0, inMs: TURN_MS });
  assert.deepEqual(game.moves, []);
  assert.equal(game.c, null);
  for (const c of conns) assert.equal(c.last('game').gameId, 1);
});

test('a ready player on an older rules version is un-readied with the upgrade error and left out', () => withMaxRv(2, () => {
  const room = newRoom(new FakeTimers());
  const conns = [new FakeConn(), new FakeConn(), new FakeConn()];
  const ms = [
    room.hello(conns[0]!, hello(tok('p0'), { rv: 2 }))!,
    room.hello(conns[1]!, hello(tok('p1'), { rv: 2 }))!,
    room.hello(conns[2]!, hello(tok('p2'), { rv: 1 }))!,
  ];
  room.handle(ms[1]!, ms[1]!.conn!, { t: 'ready', on: true });
  room.handle(ms[2]!, ms[2]!.conn!, { t: 'ready', on: true });
  room.handle(ms[0]!, ms[0]!.conn!, { t: 'start' }); // p1 at rv 2 alone can't play
  assert.equal(room.hasGame, false);
  assert.equal(conns[2]!.last('error').code, 'upgrade');
  assert.equal(roomOf(conns[0]!).members[2].ready, false);

  room.handle(ms[0]!, ms[0]!.conn!, { t: 'ready', on: true });
  room.handle(ms[2]!, ms[2]!.conn!, { t: 'ready', on: true });
  room.handle(ms[0]!, ms[0]!.conn!, { t: 'start' });
  const game = conns[0]!.last('game');
  assert.deepEqual([...game.seats].sort(), [1, 2]);
  assert.equal(game.rv, 2);
}));

// MARK: house rules

test('the host sets the rules before the deal, and the game carries them', () => {
  const { room, timers, conns, members } = setup(2);
  room.handle(members[0]!, members[0]!.conn!, { t: 'rules', c: 'd=1' });
  assert.equal(roomOf(conns[1]!).rules, 'd=1');
  room.handle(members[1]!, members[1]!.conn!, { t: 'rules', c: null }); // not host
  assert.equal(conns[1]!.last('error').code, 'bad');
  assert.equal(roomOf(conns[1]!).rules, 'd=1');

  for (const m of members) room.handle(m, m.conn!, { t: 'ready', on: true });
  timers.advance(COUNTDOWN_MS);
  assert.equal(conns[1]!.last('game').c, 'd=1');
  room.handle(members[0]!, members[0]!.conn!, { t: 'rules', c: null }); // mid-game
  assert.equal(conns[0]!.last('error').code, 'bad');
  assert.equal(roomOf(conns[0]!).rules, 'd=1');
});

test('the rules a game was dealt with stay with it, and a reconnect sees them', () => {
  const { room, bySeat } = started(2);
  room.disconnect(bySeat[1]!.conn);
  const c = new FakeConn();
  room.hello(c, hello(bySeat[1]!.member.token));
  assert.equal(c.last('game').c, null);
  assert.equal(roomOf(c).rules, null);
});

// MARK: idle removal

test('a member away for 10 minutes outside a game is removed; one who returns in time stays', () => {
  const { room, timers, conns } = setup(3);
  room.disconnect(conns[1]!);
  room.disconnect(conns[2]!);
  timers.advance(IDLE_MEMBER_MS - 1);
  room.hello(new FakeConn(), hello(tok('p2')));
  timers.advance(1);
  assert.deepEqual(roomOf(conns[0]!).members.map((m: any) => m.id), [1, 3]);
  timers.advance(IDLE_MEMBER_MS * 2);
  assert.equal(room.members.size, 2);
});

test('a seated member away during a game is kept until 10 minutes after it ends', () => {
  const { room, timers, bySeat } = started(3);
  const away = bySeat[2]!;
  room.disconnect(away.conn);
  // Seats 0 and 1 keep playing (passing the turn between them) for 20 minutes.
  for (let seq = 1; seq <= (IDLE_MEMBER_MS * 2) / 1_000; seq++) {
    timers.advance(1_000);
    const seat = (seq - 1) % 2;
    room.handle(bySeat[seat]!.member, bySeat[seat]!.member.conn!, { t: 'move', gameId: 1, expectSeq: seq, move: 'd', next: 1 - seat });
  }
  assert.equal(room.hasGame, true);
  assert.equal(room.members.has(away.member.token), true);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'desync', gameId: 1, seq: 0 }); // any ending
  timers.advance(IDLE_MEMBER_MS - 1);
  assert.equal(room.members.has(away.member.token), true);
  timers.advance(1);
  assert.equal(room.members.has(away.member.token), false);
});

test('a disconnected spectator is not protected by the game', () => {
  const s = setup(3);
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[1]!, s.members[1]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'start' });
  s.room.disconnect(s.conns[2]!); // a spectator
  s.timers.advance(IDLE_MEMBER_MS);
  assert.equal(s.room.members.has(tok('p2')), false);
});

// MARK: moves

test('a legal move is broadcast with the next turn', () => {
  const { room, bySeat, conns } = started(3);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'p:R7', next: 1 });
  for (const c of conns) {
    assert.deepEqual(c.last('moved'), { t: 'moved', gameId: 1, seq: 1, by: 0, move: 'p:R7', turn: { seat: 1, inMs: TURN_MS } });
  }
});

test('a move out of turn, with a stale seq or for another game is a conflict', () => {
  const { room, bySeat } = started(2);
  room.handle(bySeat[1]!.member, bySeat[1]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 0 });
  assert.equal(bySeat[1]!.conn.last('conflict').seq, 0);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 1 });
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 9, expectSeq: 1, move: 'd', next: 1 });
  assert.equal(bySeat[0]!.conn.all('conflict').length, 2);
  assert.equal(bySeat[0]!.conn.all('moved').length, 0);
});

test('a spectator cannot move', () => {
  const s = setup(3);
  s.room.handle(s.members[1]!, s.members[1]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[2]!, s.members[2]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'start' });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 0 });
  assert.equal(s.conns[0]!.all('conflict').length, 1);
  assert.equal(s.conns[0]!.all('moved').length, 0);
});

test('a next or winner outside the seats is rejected', () => {
  const { room, bySeat } = started(2);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 2 });
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 1, winner: 5 });
  assert.equal(bySeat[0]!.conn.all('error').length, 2);
  assert.equal(bySeat[0]!.conn.all('moved').length, 0);
});

test('a winning move ends the game, adds a crown, and the room readies again for the next', () => {
  const { room, timers, bySeat, conns, members } = started(2);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'p:R7', next: 1, winner: 0 });
  assert.deepEqual(conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'won', winner: bySeat[0]!.member.id });
  assert.equal(room.hasGame, false);
  const winner = roomOf(conns[0]!).members.find((m: any) => m.id === bySeat[0]!.member.id);
  assert.equal(winner.wins, 1);
  assert.ok(roomOf(conns[0]!).members.every((m: any) => !m.ready));
  for (const m of members) room.handle(m, m.conn!, { t: 'ready', on: true });
  timers.advance(COUNTDOWN_MS);
  assert.equal(conns[0]!.last('game').gameId, 2);
});

// MARK: timer, skip and acks

test('the turn timer writes !skip, and the first ack sets the next turn', () => {
  const { room, timers, bySeat, conns } = started(3);
  timers.advance(TURN_MS);
  assert.deepEqual(conns[0]!.last('moved'), { t: 'moved', gameId: 1, seq: 1, by: null, move: '!skip', turn: null });
  // No player moves while the server waits for an ack.
  room.handle(bySeat[1]!.member, bySeat[1]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 2 });
  assert.equal(bySeat[1]!.conn.all('conflict').length, 1);
  room.handle(bySeat[2]!.member, bySeat[2]!.member.conn!, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  assert.deepEqual(conns[0]!.last('turn'), { t: 'turn', gameId: 1, seat: 1, inMs: TURN_MS });
  room.handle(bySeat[1]!.member, bySeat[1]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 2 });
  assert.equal(conns[0]!.last('moved').seq, 2);
});

test('a later ack that disagrees ends the game as a desync, with no crown', () => {
  const { room, timers, bySeat, conns } = started(3);
  timers.advance(TURN_MS);
  room.handle(bySeat[1]!.member, bySeat[1]!.member.conn!, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  room.handle(bySeat[2]!.member, bySeat[2]!.member.conn!, { t: 'ack', gameId: 1, seq: 1, next: 1 }); // agrees
  assert.equal(room.hasGame, true);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'ack', gameId: 1, seq: 1, next: 2 }); // disagrees
  assert.equal(conns[0]!.last('ended').reason, 'desync');
  assert.ok(roomOf(conns[0]!).members.every((m: any) => m.wins === 0));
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
  room.handle(bySeat[1]!.member, bySeat[1]!.member.conn!, { t: 'ack', gameId: 1, seq: 1, next: 1, winner: 1 });
  assert.deepEqual(conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'won', winner: bySeat[1]!.member.id });
});

test('spectators and stale acks are ignored', () => {
  const s = started(2);
  const spectator = new FakeConn();
  const spec = s.room.hello(spectator, hello(tok('p9')))!;
  s.timers.advance(TURN_MS);
  s.room.handle(spec, spec.conn!, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'ack', gameId: 1, seq: 7, next: 1 });
  assert.equal(s.conns[0]!.all('turn').length, 0);
  assert.equal(spectator.last('game').gameId, 1);
});

test('a desync report from a player ends the game', () => {
  const { room, bySeat, conns } = started(2);
  room.handle(bySeat[1]!.member, bySeat[1]!.member.conn!, { t: 'desync', gameId: 1, seq: 0 });
  assert.equal(conns[0]!.last('ended').reason, 'desync');
});

// MARK: reconnect and abandonment

test('reconnecting to the same game gets only the missed moves; another game gets all of it', () => {
  const { room, bySeat } = started(2);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'a', next: 1 });
  room.handle(bySeat[1]!.member, bySeat[1]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 2, move: 'b', next: 0 });
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'move', gameId: 1, expectSeq: 3, move: 'c', next: 1 });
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
  const p0 = first.room.hello(back, hello(tok('p0')))!;
  assert.equal(back.last('game').awaitingAck, 1);
  first.room.handle(p0, p0.conn!, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  first.timers.advance(10_000); // past ABANDON_MS since the disconnect
  assert.equal(first.room.hasGame, true);

  const second = started(2);
  second.room.disconnect(second.conns[0]!);
  second.room.disconnect(second.conns[1]!);
  second.timers.advance(ABANDON_MS);
  assert.equal(second.room.hasGame, false);
});

// MARK: restart

test('a restart restores members, ids, rules, the game and the time left on the turn', () => {
  const store = tempStore();
  const s = setup(2, store);
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'rules', c: 'd=1' });
  for (const m of s.members) s.room.handle(m, m.conn!, { t: 'ready', on: true });
  s.timers.advance(COUNTDOWN_MS);
  const seats = s.conns[0]!.last('game').seats as number[];
  const mover = s.members.find((m) => m.id === seats[0])!;
  const waiter = s.members.find((m) => m.id === seats[1])!;
  s.room.handle(mover, mover.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'a', next: 1 });
  s.timers.advance(15_000);
  const seed = s.conns[0]!.last('game').seed;

  const t2 = new FakeTimers();
  const restored = restart(s.room, store, t2);
  const c = new FakeConn();
  const back = restored.hello(c, hello(waiter.token, { gameId: 1, gameSeq: 0 }))!;
  assert.equal(back.id, waiter.id);
  const game = c.last('game');
  assert.deepEqual(game.moves, ['a']);
  assert.deepEqual(game.seats, seats);
  assert.equal(game.c, 'd=1');
  assert.deepEqual(game.turn, { seat: 1, inMs: TURN_MS - 15_000 });
  assert.equal(game.seed, seed);
  assert.equal(roomOf(c).rules, 'd=1');

  const late = restored.hello(new FakeConn(), hello(tok('late')))!;
  assert.equal(late.id, 3);

  t2.advance(TURN_MS - 15_000);
  assert.equal(c.last('moved').move, '!skip');
});

test('a restored room keeps the seats as members, and everyone else returns as a former member', () => {
  const store = tempStore();
  const s = setup(3, store);
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[1]!, s.members[1]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'start' }); // p2 spectates
  const restored = restart(s.room, store);
  assert.deepEqual([...restored.members.keys()].sort(), [tok('p0'), tok('p1')]);
  const back = restored.hello(new FakeConn(), hello(tok('p2')))!;
  assert.equal(back.id, 3);
});

// MARK: game tables

for (const g of ['__proto__', 'constructor', 'toString', 'hasOwnProperty', 'c8x']) {
  test(`a hello for the game "${g}" is refused and opens no room`, () => {
    const rooms = new Map<string, Room>();
    const c = new FakeConn();
    assert.equal(admit(rooms, 'room-0123456789abcdef', c, hello(tok('p0'), { g }), new FakeTimers()), null);
    assert.deepEqual(c.last('error'), { t: 'error', code: 'badGame' });
    assert.equal(c.closed?.code, CloseCode.badGame);
    assert.equal(rooms.size, 0);
  });
}

test('admit opens a room on its first good hello, and a refused hello opens none', () => {
  const rooms = new Map<string, Room>();
  const timers = new FakeTimers();
  assert.equal(admit(rooms, 'room-a', new FakeConn(), hello(tok('p0'), { pv: PROTOCOL_VERSION + 1 }), timers), null);
  assert.equal(rooms.size, 0);
  const first = admit(rooms, 'room-a', new FakeConn(), hello(tok('p0')), timers)!;
  assert.equal(first.member.id, 1);
  const second = admit(rooms, 'room-a', new FakeConn(), hello(tok('p1')), timers)!;
  assert.equal(second.room, first.room);
  assert.equal(second.member.id, 2);
  assert.equal(rooms.size, 1);
});

test('a hello for another game than the room plays is refused as badGame', () => {
  const rooms = new Map<string, Room>();
  admit(rooms, 'room-a', new FakeConn(), hello(tok('p0')), new FakeTimers());
  const c = new FakeConn();
  assert.equal(rooms.get('room-a')!.hello(c, hello(tok('p1'), { g: 'zzz' })), null);
  assert.equal(c.last('error').code, 'badGame');
  assert.equal(c.closed?.code, CloseCode.badGame);
});

// MARK: player states

test('a seated player going away and coming back is broadcast to everyone; spectators are not', () => {
  const s = setup(3);
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[1]!, s.members[1]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'start' }); // p2 spectates
  assert.deepEqual(s.conns[0]!.last('game').players.map((p: any) => p.state), ['here', 'here']);

  s.room.disconnect(s.conns[1]!);
  for (const c of [s.conns[0]!, s.conns[2]!]) assert.deepEqual(c.last('player'), { t: 'player', id: 2, state: 'away' });
  const back = new FakeConn();
  s.room.hello(back, hello(tok('p1')));
  assert.deepEqual(s.conns[0]!.last('player'), { t: 'player', id: 2, state: 'here' });
  assert.deepEqual(back.last('game').players.find((p: any) => p.id === 2), { id: 2, state: 'here' });

  const before = back.all('player').length;
  s.room.hello(new FakeConn(), hello(tok('p0'))); // a replaced socket is no change
  s.room.disconnect(s.conns[2]!); // a spectator
  s.room.hello(new FakeConn(), hello(tok('p2')));
  assert.equal(back.all('player').length, before);
});

test(`a reconnecting phone's game frame shows who's away`, () => {
  const s = started(3);
  s.room.disconnect(s.bySeat[2]!.conn);
  s.room.disconnect(s.bySeat[1]!.conn);
  const c = new FakeConn();
  s.room.hello(c, hello(s.bySeat[1]!.member.token));
  assert.deepEqual(
    c.last('game').players,
    s.bySeat.map((p, i) => ({ id: p.member.id, state: i === 2 ? 'away' : 'here' })),
  );
});

// MARK: leaving a game

test('leaveGame off turn writes !leave, and after the ack the mover keeps the time they had', () => {
  const s = started(3);
  s.timers.advance(10_000);
  act(s, 2, { t: 'leaveGame' });
  for (const { conn } of s.bySeat) {
    assert.deepEqual(conn.last('moved'), { t: 'moved', gameId: 1, seq: 1, by: null, move: '!leave:2', turn: null });
    assert.deepEqual(conn.last('player'), { t: 'player', id: s.bySeat[2]!.member.id, state: 'left' });
  }
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 1 }); // no moves until the ack
  assert.equal(s.bySeat[0]!.conn.all('conflict').length, 1);
  s.timers.advance(2_000); // the ack's round trip doesn't come off the mover's clock
  act(s, 1, { t: 'ack', gameId: 1, seq: 1, next: 0 });
  assert.deepEqual(s.bySeat[0]!.conn.last('turn'), { t: 'turn', gameId: 1, seat: 0, inMs: TURN_MS - 10_000 });
  s.timers.advance(TURN_MS - 10_000);
  assert.equal(s.bySeat[0]!.conn.last('moved').move, '!skip');
});

test('leaveGame on turn gives the next seat a fresh 40 s, and the leaver can no longer act', () => {
  const s = started(3);
  s.timers.advance(10_000);
  act(s, 0, { t: 'leaveGame' });
  assert.equal(s.bySeat[1]!.conn.last('moved').move, '!leave:0');
  act(s, 0, { t: 'ack', gameId: 1, seq: 1, next: 1 }); // a leaver's ack doesn't decide
  assert.equal(s.bySeat[1]!.conn.all('turn').length, 0);
  act(s, 1, { t: 'ack', gameId: 1, seq: 1, next: 1 });
  assert.deepEqual(s.bySeat[1]!.conn.last('turn'), { t: 'turn', gameId: 1, seat: 1, inMs: TURN_MS });

  act(s, 0, { t: 'vote', end: true });
  act(s, 0, { t: 'leaveGame' });
  assert.equal(s.bySeat[0]!.conn.all('error').length, 2);
  assert.equal(s.bySeat[0]!.conn.all('votes').length, 0);

  // Back from away, the leaver spectates: no "here", and the game shows them left.
  s.room.disconnect(s.bySeat[0]!.conn);
  const c = new FakeConn();
  const before = s.bySeat[1]!.conn.all('player').length;
  s.room.hello(c, hello(s.bySeat[0]!.member.token));
  assert.equal(s.bySeat[1]!.conn.all('player').length, before);
  assert.equal(c.last('game').players[0].state, 'left');
});

test('a leave while a !skip waits for its ack supersedes it', () => {
  const s = started(3);
  s.timers.advance(TURN_MS);
  assert.equal(s.bySeat[0]!.conn.last('moved').move, '!skip');
  act(s, 2, { t: 'leaveGame' });
  assert.deepEqual(s.bySeat[0]!.conn.last('moved'), { t: 'moved', gameId: 1, seq: 2, by: null, move: '!leave:2', turn: null });
  act(s, 1, { t: 'ack', gameId: 1, seq: 1, next: 1 }); // stale now
  assert.equal(s.bySeat[0]!.conn.all('turn').length, 0);
  act(s, 1, { t: 'ack', gameId: 1, seq: 2, next: 1 });
  assert.deepEqual(s.bySeat[0]!.conn.last('turn'), { t: 'turn', gameId: 1, seat: 1, inMs: TURN_MS });
});

test('two leaves in a row keep the mover the time they had', () => {
  const s = started(4);
  s.timers.advance(5_000);
  act(s, 2, { t: 'leaveGame' });
  act(s, 3, { t: 'leaveGame' });
  act(s, 1, { t: 'ack', gameId: 1, seq: 2, next: 0 });
  assert.deepEqual(s.bySeat[0]!.conn.last('turn'), { t: 'turn', gameId: 1, seat: 0, inMs: TURN_MS - 5_000 });
});

// MARK: auto-skip escalation

/** Play passes to seat `idle` (1 or 2), its turn runs out, and seat 0's phone acks the server's move. */
function idleRound(s: ReturnType<typeof started>, seq: number, idle: number): { inMs: number; written: string; seq: number } {
  const passer = idle === 1 ? 0 : 1;
  if (idle === 2) {
    act(s, 0, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 1 });
  }
  act(s, passer, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: idle });
  const inMs = s.bySeat[0]!.conn.last('moved').turn.inMs as number;
  s.timers.advance(inMs);
  const w = s.bySeat[0]!.conn.last('moved');
  act(s, 0, { t: 'ack', gameId: 1, seq: w.seq, next: 0 });
  return { inMs, written: w.move, seq: w.seq };
}

test('auto-skips escalate: two 40 s timeouts, then instant skips, then !leave at the sixth deadline', () => {
  const s = started(3);
  s.room.disconnect(s.bySeat[2]!.conn);
  let seq = 0;
  const rounds = [];
  for (let i = 0; i < 6; i++) {
    const r = idleRound(s, seq, 2);
    seq = r.seq;
    rounds.push(r);
  }
  assert.deepEqual(rounds.map((r) => r.inMs), [TURN_MS, TURN_MS, 0, 0, 0, 0]);
  assert.deepEqual(rounds.map((r) => r.written), ['!skip', '!skip', '!skip', '!skip', '!skip', '!leave:2']);
  assert.deepEqual(s.bySeat[0]!.conn.last('player'), { t: 'player', id: s.bySeat[2]!.member.id, state: 'left' });
  assert.equal(s.room.hasGame, true); // two seats are still in
  assert.deepEqual(s.bySeat[0]!.conn.last('turn'), { t: 'turn', gameId: 1, seat: 0, inMs: TURN_MS });
});

test(`a phone's automatic acks don't end instant skips; here does, but keeps the count`, () => {
  const s = started(2);
  let seq = 0;
  const idle = () => {
    act(s, 0, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 1 });
    const inMs = s.bySeat[0]!.conn.last('moved').turn.inMs as number;
    s.timers.advance(inMs);
    seq = s.bySeat[0]!.conn.last('moved').seq;
    act(s, 1, { t: 'ack', gameId: 1, seq, next: 0 }); // seat 1's phone is open but nobody taps
    return inMs;
  };
  assert.deepEqual([idle(), idle(), idle()], [TURN_MS, TURN_MS, 0]);
  act(s, 1, { t: 'here' });
  assert.equal(idle(), TURN_MS); // back: a full turn
  assert.equal(idle(), 0); // four in a row: instant again
});

test('here after the fifth skip gives a full turn, which then ends in !leave', () => {
  const s = started(3);
  let seq = 0;
  const rounds: string[] = [];
  for (let i = 0; i < 5; i++) {
    const r = idleRound(s, seq, 2);
    seq = r.seq;
    rounds.push(r.written);
  }
  act(s, 2, { t: 'here' });
  const r = idleRound(s, seq, 2);
  assert.deepEqual([r.inMs, r.written], [TURN_MS, '!leave:2']);
});

test('a vote ends instant skips', () => {
  const s = started(3);
  let seq = 0;
  for (let i = 0; i < 2; i++) seq = idleRound(s, seq, 2).seq;
  act(s, 2, { t: 'vote', end: true });
  assert.equal(idleRound(s, seq, 2).inMs, TURN_MS);
});

test('a move resets the skip count', () => {
  const s = started(2);
  let seq = 0;
  for (let i = 0; i < 2; i++) {
    act(s, 0, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 1 });
    s.timers.advance(TURN_MS);
    seq++;
    act(s, 0, { t: 'ack', gameId: 1, seq, next: 0 });
  }
  act(s, 0, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 1 });
  assert.equal(s.bySeat[0]!.conn.last('moved').turn.inMs, 0);
  act(s, 1, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 0 }); // in before the instant skip
  act(s, 0, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 1 });
  assert.equal(s.bySeat[0]!.conn.last('moved').turn.inMs, TURN_MS);
  s.timers.advance(TURN_MS);
  seq++;
  act(s, 0, { t: 'ack', gameId: 1, seq, next: 0 });
  act(s, 0, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 1 });
  assert.equal(s.bySeat[0]!.conn.last('moved').turn.inMs, TURN_MS); // one skip since the move
});

test('a reconnect ends instant skips', () => {
  const s = started(3);
  s.room.disconnect(s.bySeat[1]!.conn);
  let seq = 0;
  for (let i = 0; i < 2; i++) seq = idleRound(s, seq, 1).seq;
  const back = new FakeConn();
  s.room.hello(back, hello(s.bySeat[1]!.member.token));
  act(s, 0, { t: 'move', gameId: 1, expectSeq: ++seq, move: 'd', next: 1 });
  assert.equal(back.last('moved').turn.inMs, TURN_MS);
});

// MARK: end vote

for (const [n, needed] of [
  [2, 2],
  [3, 3],
  [4, 3],
  [6, 4],
] as const) {
  test(`an end vote among ${n} players needs ${needed}, and ends with no crown`, () => {
    const s = started(n);
    const ids: number[] = [];
    for (let i = 0; i < needed - 1; i++) {
      act(s, i, { t: 'vote', end: true });
      ids.push(s.bySeat[i]!.member.id);
      assert.deepEqual(s.bySeat[n - 1]!.conn.last('votes'), { t: 'votes', yes: ids, needed });
    }
    assert.equal(s.room.hasGame, true);
    act(s, needed - 1, { t: 'vote', end: true });
    assert.deepEqual(s.conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'vote' });
    assert.ok(winsOf(s.conns[0]!).every((w: number) => w === 0));
  });
}

test('a vote can be withdrawn, a repeat changes nothing, and spectators cannot vote', () => {
  const s = started(3);
  const spectator = new FakeConn();
  const spec = s.room.hello(spectator, hello(tok('watch')))!;
  act(s, 0, { t: 'vote', end: true });
  act(s, 0, { t: 'vote', end: true });
  assert.equal(s.bySeat[1]!.conn.all('votes').length, 1);
  act(s, 0, { t: 'vote', end: false });
  assert.deepEqual(s.bySeat[1]!.conn.last('votes'), { t: 'votes', yes: [], needed: 3 });
  s.room.handle(spec, spectator, { t: 'vote', end: true });
  assert.equal(spectator.last('error').code, 'bad');
  assert.equal(spectator.last('game').votes.yes.length, 0);
});

test('an away player never blocks the vote: a disconnect recounts it', () => {
  const s = started(3);
  act(s, 0, { t: 'vote', end: true });
  act(s, 1, { t: 'vote', end: true });
  s.room.disconnect(s.bySeat[2]!.conn);
  assert.equal(s.bySeat[0]!.conn.last('ended').reason, 'vote');
});

test('a leave recounts the vote', () => {
  const s = started(3);
  act(s, 0, { t: 'vote', end: true });
  act(s, 1, { t: 'vote', end: true });
  act(s, 2, { t: 'leaveGame' });
  assert.equal(s.bySeat[0]!.conn.last('ended').reason, 'vote');
});

test(`an away voter's vote is set aside, and counts again when they're back`, () => {
  const s = started(5);
  act(s, 0, { t: 'vote', end: true });
  act(s, 1, { t: 'vote', end: true });
  s.room.disconnect(s.bySeat[0]!.conn);
  // 4 present, a majority is 3, and only seat 1's vote is present.
  assert.deepEqual(s.bySeat[1]!.conn.last('votes'), { t: 'votes', yes: [s.bySeat[1]!.member.id], needed: 3 });
  act(s, 2, { t: 'vote', end: true });
  assert.equal(s.room.hasGame, true);
  s.room.hello(new FakeConn(), hello(s.bySeat[0]!.member.token)); // 5 present, 3 yes
  assert.equal(s.bySeat[1]!.conn.last('ended').reason, 'vote');
});

test('votes clear when the game ends', () => {
  const s = started(3);
  act(s, 0, { t: 'vote', end: true });
  act(s, 0, { t: 'desync', gameId: 1, seq: 0 });
  for (const m of s.members) s.room.handle(m, m.conn!, { t: 'ready', on: true });
  s.timers.advance(COUNTDOWN_MS);
  assert.deepEqual(s.conns[0]!.last('game').votes, { yes: [], needed: 3 });
});

// MARK: endings and the cap

test('a leave that leaves one seat ends the game as short at once, after its echo, with no crown', () => {
  const s = started(2);
  act(s, 1, { t: 'leaveGame' });
  const tail = s.conns[0]!.frames.slice(-4).map((f) => f.t);
  assert.deepEqual(tail, ['moved', 'player', 'ended', 'room']);
  assert.deepEqual(s.conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'short' });
  assert.ok(winsOf(s.conns[0]!).every((w: number) => w === 0));
});

test('leaving the room and the 5-skip leave end a 2-seat game as short too', () => {
  const a = started(2);
  act(a, 0, { t: 'leaveRoom' });
  assert.equal(a.bySeat[1]!.conn.last('ended').reason, 'short');

  const b = started(2);
  b.room.disconnect(b.bySeat[1]!.conn);
  let seq = 0;
  for (let i = 0; i < 6 && b.room.hasGame; i++) seq = idleRound(b, seq, 1).seq;
  assert.equal(b.bySeat[0]!.conn.last('moved').move, '!leave:1');
  assert.equal(b.bySeat[0]!.conn.last('ended').reason, 'short');
});

test('a standing vote does not turn a short ending into a vote', () => {
  const s = started(2);
  act(s, 0, { t: 'vote', end: true });
  act(s, 1, { t: 'leaveGame' });
  assert.equal(s.conns[0]!.last('ended').reason, 'short');
});

test('a seat that left can never move, be given the turn, or end the game', () => {
  const s = started(3);
  act(s, 2, { t: 'leaveGame' });
  act(s, 1, { t: 'ack', gameId: 1, seq: 1, next: 2 }); // names the seat that left: ignored
  assert.equal(s.bySeat[0]!.conn.all('turn').length, 0);
  act(s, 1, { t: 'ack', gameId: 1, seq: 1, next: 0 });
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 2 });
  assert.equal(s.bySeat[0]!.conn.last('error').code, 'bad');
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 2, move: 'd', next: 1 });
  act(s, 2, { t: 'move', gameId: 1, expectSeq: 3, move: 'd', next: 0 }); // not their turn, and out
  assert.equal(s.bySeat[2]!.conn.all('conflict').length, 1);
  act(s, 2, { t: 'desync', gameId: 1, seq: 2 });
  assert.equal(s.room.hasGame, true);
  assert.equal(s.bySeat[0]!.conn.last('moved').seq, 2);
});

test('when the only voter leaves, the tally clears on every phone', () => {
  const s = started(4);
  act(s, 3, { t: 'vote', end: true });
  act(s, 3, { t: 'leaveGame' });
  assert.deepEqual(s.bySeat[0]!.conn.last('votes'), { t: 'votes', yes: [], needed: 3 });
});

test('a leave that reaches the cap ends the game as full', () => {
  const cap = maxMoves(gameInfo('e8s')!);
  const s = started(3);
  for (let seq = 1; seq < cap; seq++) act(s, (seq - 1) % 2, { t: 'move', gameId: 1, expectSeq: seq, move: 'd', next: seq % 2 });
  act(s, 2, { t: 'leaveGame' });
  assert.equal(s.conns[0]!.last('moved').move, '!leave:2');
  assert.deepEqual(s.conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'full' });
});

test('the e8s cap is 1,706 moves: the move that reaches it is accepted, then the game ends as full', () => {
  const cap = maxMoves(gameInfo('e8s')!);
  assert.equal(cap, 1706);
  const s = started(2);
  for (let seq = 1; seq < cap; seq++) act(s, (seq - 1) % 2, { t: 'move', gameId: 1, expectSeq: seq, move: 'dp:F:G', next: seq % 2 });
  assert.equal(s.room.hasGame, true);
  act(s, (cap - 1) % 2, { t: 'move', gameId: 1, expectSeq: cap, move: 'd', next: cap % 2 });
  assert.deepEqual(s.conns[0]!.last('moved'), { t: 'moved', gameId: 1, seq: cap, by: (cap - 1) % 2, move: 'd', turn: null });
  assert.deepEqual(s.conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'full' });
  assert.ok(winsOf(s.conns[0]!).every((w: number) => w === 0));
});

test('a winning move at the cap still wins', () => {
  const cap = maxMoves(gameInfo('e8s')!);
  const s = started(2);
  for (let seq = 1; seq < cap; seq++) act(s, (seq - 1) % 2, { t: 'move', gameId: 1, expectSeq: seq, move: 'd', next: seq % 2 });
  act(s, (cap - 1) % 2, { t: 'move', gameId: 1, expectSeq: cap, move: 'd', next: 0, winner: (cap - 1) % 2 });
  assert.equal(s.conns[0]!.last('ended').reason, 'won');
});

test('a server-written move that reaches the cap ends the game at once', () => {
  const cap = maxMoves(gameInfo('e8s')!);
  const s = started(2);
  for (let seq = 1; seq < cap; seq++) act(s, (seq - 1) % 2, { t: 'move', gameId: 1, expectSeq: seq, move: 'd', next: seq % 2 });
  s.timers.advance(TURN_MS);
  assert.equal(s.conns[0]!.last('moved').seq, cap);
  assert.deepEqual(s.conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'full' });
});

test(`a move longer than the game's longest is refused`, () => {
  const s = started(2);
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 1, move: 'x'.repeat(9), next: 1 });
  assert.equal(s.bySeat[0]!.conn.last('error').code, 'bad');
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 1, move: 'x'.repeat(8), next: 1 });
  assert.equal(s.bySeat[0]!.conn.last('moved').seq, 1);
});

test('a restart keeps who left and the votes', () => {
  const store = tempStore();
  const s = started(4, store);
  act(s, 3, { t: 'leaveGame' });
  act(s, 0, { t: 'ack', gameId: 1, seq: 1, next: 0 });
  act(s, 1, { t: 'vote', end: true });
  const restored = restart(s.room, store);
  const conns = s.bySeat.slice(0, 3).map((p) => {
    const c = new FakeConn();
    restored.hello(c, hello(p.member.token));
    return c;
  });
  const game = conns[2]!.last('game');
  assert.deepEqual(game.players.map((p: any) => p.state), ['here', 'here', 'here', 'left']);
  assert.deepEqual(game.votes, { yes: [s.bySeat[1]!.member.id], needed: 3 });
});

test('a restart keeps instant skips and a turn a leave paused', () => {
  const store = tempStore();
  const s = started(3, store);
  s.room.disconnect(s.bySeat[1]!.conn);
  let seq = 0;
  for (let i = 0; i < 2; i++) seq = idleRound(s, seq, 1).seq; // seat 1 is in instant mode
  s.timers.advance(10_000);
  act(s, 2, { t: 'leaveGame' }); // pauses seat 0's turn, 30 s left
  const restored = restart(s.room, store);
  const c0 = new FakeConn();
  const p0 = restored.hello(c0, hello(s.bySeat[0]!.member.token))!;
  restored.handle(p0, c0, { t: 'ack', gameId: 1, seq: seq + 1, next: 0 });
  assert.deepEqual(c0.last('turn'), { t: 'turn', gameId: 1, seat: 0, inMs: TURN_MS - 10_000 });
  restored.handle(p0, c0, { t: 'move', gameId: 1, expectSeq: seq + 2, move: 'd', next: 1 });
  assert.equal(c0.last('moved').turn.inMs, 0);
});

// MARK: storage

/** A member's socket through admit, as server.ts opens one. */
function join(rooms: Map<string, Room>, store: Store, timers: FakeTimers, token: string, extra: Partial<Hello> = {}) {
  const conn = new FakeConn();
  const joined = admit(rooms, ROOM_ID, conn, hello(token, extra), timers, store);
  return { conn, member: joined?.member ?? null, room: joined?.room ?? null };
}

test('members, ids and crowns outlive the room leaving memory', () => {
  const store = tempStore();
  const s = started(2, store);
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 1, move: 'w', next: 1, winner: 0 });
  const winner = s.bySeat[0]!.member;

  const rooms = new Map<string, Room>(); // a fresh process, or the sweep unloaded it
  const timers = new FakeTimers();
  const a = join(rooms, store, timers, tok('p1'));
  assert.equal(a.member!.id, 2);
  assert.deepEqual(roomOf(a.conn).members.map((m: any) => m.id), [2]); // p0 hasn't come back yet
  const b = join(rooms, store, timers, tok('p0'));
  assert.equal(b.member!.id, 1);
  assert.equal(roomOf(b.conn).host, 1);
  assert.deepEqual(winsOf(b.conn), [winner.id === 1 ? 1 : 0, winner.id === 2 ? 1 : 0]);
  const c = join(rooms, store, timers, tok('new'));
  assert.equal(c.member!.id, 3);
});

test('an expired room opens fresh with the same id and zero crowns', () => {
  const store = tempStore();
  const s = started(2, store);
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 1, move: 'w', next: 1, winner: 0 });
  const timers = new FakeTimers();
  timers.advance(s.timers.now() + ROOM_TTL_MS + 1); // just past 30 days from its last save
  const rooms = new Map<string, Room>();
  const back = join(rooms, store, timers, s.bySeat[0]!.member.token);
  assert.equal(back.member!.id, 1);
  assert.deepEqual(winsOf(back.conn), [0]);
  assert.equal(back.room!.id, ROOM_ID);
});

test('a stored room of another game refuses the hello as badGame', () => {
  const store = tempStore();
  const rec: RoomRecord = {
    id: ROOM_ID, game: 'old', hostMember: null, nextMemberId: 1, rules: null,
    lastGameId: 0, lastGameEnded: true, lastActive: 0, members: [],
  };
  store.saveRoom(rec);
  const r = join(new Map(), store, new FakeTimers(), tok('p0'));
  assert.equal(r.member, null);
  assert.equal(r.conn.closed?.code, CloseCode.badGame);
});

test('a store that cannot load refuses the socket rather than open the room fresh', () => {
  const broken: RoomStore = {
    loadRoom: () => { throw new Error('disk I/O error'); },
    saveRoom: () => {},
  };
  const conn = new FakeConn();
  const rooms = new Map<string, Room>();
  assert.equal(admit(rooms, ROOM_ID, conn, hello(tok('p0')), new FakeTimers(), broken as Store), null);
  assert.equal(conn.closed?.code, CloseCode.storage);
  assert.equal(rooms.size, 0);
});

test('a store that cannot save leaves the room playing in memory', () => {
  const failing: RoomStore = { loadRoom: () => null, saveRoom: () => { throw new Error('database or disk is full'); } };
  const timers = new FakeTimers();
  const room = new Room(ROOM_ID, 'e8s', timers, failing);
  const ms = [0, 1].map((i) => room.hello(new FakeConn(), hello(tok(`p${i}`)))!);
  for (const m of ms) room.handle(m, m.conn!, { t: 'ready', on: true });
  timers.advance(COUNTDOWN_MS);
  assert.equal(room.hasGame, true);
});

/** A store that keeps every record it's given, newest last. */
function recordingStore(): RoomStore & { saves: RoomRecord[] } {
  const saves: RoomRecord[] = [];
  return { saves, loadRoom: () => null, saveRoom: (r) => void saves.push(structuredClone(r)) };
}

test('the record is written on join, rename, rules, deal and game end, never per move', () => {
  const store = recordingStore();
  const timers = new FakeTimers();
  const room = new Room(ROOM_ID, 'e8s', timers, store);
  const c0 = new FakeConn();
  const p0 = room.hello(c0, hello(tok('p0')))!;
  const p1 = room.hello(new FakeConn(), hello(tok('p1')))!;
  assert.equal(store.saves.length, 2);
  room.hello(new FakeConn(), hello(tok('p1'), { name: 'Robin' })); // a rename (and a new socket)
  assert.equal(store.saves.at(-1)!.members[1]!.name, 'Robin');
  room.handle(p0, c0, { t: 'rules', c: 'd=1' });
  assert.equal(store.saves.at(-1)!.rules, 'd=1');
  const before = store.saves.length;
  room.handle(p0, p0.conn!, { t: 'ready', on: true });
  room.handle(p1, p1.conn!, { t: 'ready', on: true });
  assert.equal(store.saves.length, before); // ready isn't stored
  timers.advance(COUNTDOWN_MS);
  assert.deepEqual(
    { id: store.saves.at(-1)!.lastGameId, ended: store.saves.at(-1)!.lastGameEnded },
    { id: 1, ended: false },
  );
  const seats = c0.last('game').seats as number[];
  const mover = seats[0] === p0.id ? p0 : p1;
  const dealt = store.saves.length;
  room.handle(mover, mover.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 1 });
  timers.advance(TURN_MS); // a server-written !skip
  assert.equal(store.saves.length, dealt);
  room.handle(mover, mover.conn!, { t: 'ack', gameId: 1, seq: 2, next: 0, winner: 0 });
  const end = store.saves.at(-1)!;
  assert.equal(end.lastGameEnded, true);
  assert.equal(end.members.find((m) => m.id === seats[0])!.wins, 1);
  assert.equal(end.hostMember, 1);
});

// MARK: former members

test('a member removed for being away comes back with their id, crowns and host', () => {
  const store = recordingStore();
  const timers = new FakeTimers();
  const room = new Room(ROOM_ID, 'e8s', timers, store);
  const c0 = new FakeConn();
  const host = room.hello(c0, hello(tok('p0')))!;
  const c1 = new FakeConn();
  const other = room.hello(c1, hello(tok('p1')))!;
  for (const m of [host, other]) room.handle(m, m.conn!, { t: 'ready', on: true });
  timers.advance(COUNTDOWN_MS);
  const seats = c0.last('game').seats as number[];
  const first = seats[0] === host.id ? host : other;
  room.handle(first, first.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'w', next: 1, winner: 0 });

  room.disconnect(c0);
  timers.advance(IDLE_MEMBER_MS);
  assert.deepEqual(roomOf(c1).members.map((m: any) => m.id), [2]);
  assert.equal(roomOf(c1).host, 2);
  assert.deepEqual(store.saves.at(-1)!.members.map((m) => m.id), [1, 2]); // still on record

  const back = new FakeConn();
  assert.equal(room.hello(back, hello(tok('p0')))!.id, 1);
  assert.equal(roomOf(back).host, 1);
  assert.deepEqual(winsOf(back), [first === host ? 1 : 0, first === host ? 0 : 1]);
});

test('former members free their place: a full room refuses them until one opens', () => {
  const { room, timers, conns } = setup(6);
  room.disconnect(conns[0]!);
  timers.advance(IDLE_MEMBER_MS);
  const late = room.hello(new FakeConn(), hello(tok('late')))!;
  assert.equal(late.id, 7);
  const refused = new FakeConn();
  assert.equal(room.hello(refused, hello(tok('p0'))), null);
  assert.equal(refused.closed?.code, CloseCode.full);
  room.handle(late, late.conn!, { t: 'leaveRoom' });
  assert.equal(room.hello(new FakeConn(), hello(tok('p0')))!.id, 1);
});

// MARK: crash recovery

/**
 * A 2-player game that the server loses: one move in, then the process dies
 * (no games row; the record says game 1 never ended). `back` reconnects a
 * seat's phone to the new process.
 */
function crashed(n = 2) {
  const store = tempStore();
  const s = started(n, store);
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 1, move: 'd', next: 1 });
  const rooms = new Map<string, Room>();
  const timers = new FakeTimers();
  const back = (seat: number, extra: Partial<Hello> = { gameId: 1, gameSeq: 1 }) => {
    const r = join(rooms, store, timers, s.bySeat[seat]!.member.token, extra);
    return { conn: r.conn, member: r.member!, room: r.room! };
  };
  const seats = s.game.seats as number[];
  const log = (over: Partial<Log> = {}): Log => ({
    t: 'log', gameId: 1, seed: s.game.seed, seats, rv: 1, c: null, moves: ['d'], next: 1, ...over,
  });
  return { s, store, rooms, timers, back, seats, log };
}

test('the last dealt game with no recorded end is asked for, from the first phone back only', () => {
  const k = crashed();
  const a = k.back(0);
  assert.deepEqual(a.conn.last('needLog'), { t: 'needLog', gameId: 1 });
  assert.equal(a.room.awaitingLogFrom(a.member), true);
  const b = k.back(1);
  assert.equal(b.conn.last('needLog'), undefined); // one request at a time
  assert.equal(a.room.awaitingLogFrom(b.member), false);
});

test('a valid log restores the game for everyone and starts the turn for next', () => {
  const k = crashed();
  const a = k.back(0);
  const b = k.back(1);
  a.room.handle(a.member, a.conn, k.log());
  for (const c of [a.conn, b.conn]) {
    const g = c.last('game');
    assert.equal(g.gameId, 1);
    assert.deepEqual(g.seats, k.seats);
    assert.deepEqual(g.moves, ['d']);
    assert.deepEqual(g.turn, { seat: 1, inMs: TURN_MS });
  }
  assert.equal(a.room.awaitingLogFrom(a.member), false);
  k.timers.advance(TURN_MS);
  assert.equal(a.conn.last('moved').move, '!skip');
  assert.equal(a.conn.last('moved').seq, 2);
});

test('a log can name a seat whose phone is not back yet: they return as an away player', () => {
  const k = crashed();
  const a = k.back(0);
  a.room.handle(a.member, a.conn, k.log());
  const g = a.conn.last('game');
  assert.deepEqual(g.players.map((p: any) => p.state), ['here', 'away']);
  const b = k.back(1);
  assert.equal(b.member.id, k.seats[1]);
  assert.equal(b.conn.last('game').moves.length, 0); // it named seq 1, the restored log's end
  assert.equal(b.conn.last('needLog'), undefined);
});

test('a hello naming a game newer than any the room has is asked for too', () => {
  const store = tempStore();
  const rooms = new Map<string, Room>();
  const timers = new FakeTimers();
  join(rooms, store, timers, tok('p0'));
  const b = join(rooms, store, timers, tok('p1'), { gameId: 5, gameSeq: 3 });
  assert.deepEqual(b.conn.last('needLog'), { t: 'needLog', gameId: 5 });
  b.room!.handle(b.member!, b.conn, {
    t: 'log', gameId: 5, seed: '9', seats: [2, 1], rv: 1, c: null, moves: ['a', 'b', 'c'], next: 1,
  });
  assert.equal(b.conn.last('game').gameId, 5);
  b.room!.handle(b.member!, b.conn, { t: 'desync', gameId: 5, seq: 3 });
  assert.equal(b.conn.last('ended').reason, 'desync');
  // The counter moved past the recovered game, so the next deal is game 6.
  const p0 = b.room!.members.get(tok('p0'))!;
  b.room!.handle(p0, p0.conn!, { t: 'ready', on: true });
  b.room!.handle(b.member!, b.conn, { t: 'ready', on: true });
  timers.advance(COUNTDOWN_MS);
  assert.equal(b.conn.last('game').gameId, 6);
});

test('a hello naming a finished game, or an older one, asks for nothing', () => {
  const store = tempStore();
  const s = started(2, store);
  act(s, 0, { t: 'move', gameId: 1, expectSeq: 1, move: 'w', next: 1, winner: 0 });
  const rooms = new Map<string, Room>();
  const timers = new FakeTimers();
  assert.equal(join(rooms, store, timers, tok('p0'), { gameId: 1, gameSeq: 1 }).conn.last('needLog'), undefined);
  assert.equal(join(rooms, store, timers, tok('p1'), { gameId: 0 }).conn.last('needLog'), undefined);
});

for (const [what, over] of [
  ['a seat that is no member of the room', { seats: [1, 9] }],
  ['a repeated seat', { seats: [1, 1] }],
  ['one seat', { seats: [1], next: 0 }],
  ['an rv out of range', { rv: 2 }],
  ['more moves than the cap', { moves: Array(maxMoves(gameInfo('e8s')!) + 1).fill('d') }],
  ['a move longer than the game allows', { moves: ['p:R5:xyzw'] }],
  ['a reserved move in the wrong form', { moves: ['!leave:01'] }],
  ['a leave of a seat out of range', { moves: ['!leave:3'] }],
  ['leaves down to one seat', { moves: ['!leave:1', '!leave:2'], next: 0 }],
  ['a next that left', { moves: ['!leave:1', 'd'], next: 1, seats: [1, 2, 3] }],
  ['a winner out of range', { winner: 3 }],
] as [string, Partial<Log>][]) {
  test(`a log with ${what} is refused, and the next phone is asked`, () => {
    const k = crashed(3);
    const a = k.back(0);
    const b = k.back(1);
    a.room.handle(a.member, a.conn, k.log(over));
    assert.equal(a.conn.last('error').code, 'bad');
    assert.equal(a.room.hasGame, false);
    assert.deepEqual(b.conn.last('needLog'), { t: 'needLog', gameId: 1 });
  });
}

test('a log from a phone that was not asked, or for another game, changes nothing', () => {
  const k = crashed();
  const a = k.back(0);
  const b = k.back(1);
  b.room.handle(b.member, b.conn, k.log());
  assert.equal(b.conn.last('error').code, 'bad');
  a.room.handle(a.member, a.conn, k.log({ gameId: 2 }));
  assert.equal(a.room.hasGame, false);
  assert.equal(a.room.awaitingLogFrom(a.member), true); // still waiting on the first phone
  a.room.handle(a.member, a.conn, k.log());
  assert.equal(a.room.hasGame, true);
});

test('with no log in 10 s the next phone is asked, then the game is given up as abandoned', () => {
  const k = crashed(3);
  const a = k.back(0);
  const b = k.back(1);
  const c = k.back(2);
  c.room.disconnect(c.conn); // gone before its turn comes: skipped
  k.timers.advance(LOG_WAIT_MS - 1);
  assert.equal(b.conn.last('needLog'), undefined);
  k.timers.advance(1);
  assert.deepEqual(b.conn.last('needLog'), { t: 'needLog', gameId: 1 });
  k.timers.advance(LOG_WAIT_MS);
  assert.deepEqual(a.conn.last('ended'), { t: 'ended', gameId: 1, reason: 'abandoned' });
  assert.equal(c.conn.last('needLog'), undefined);
  // Given up for good: a phone naming it again asks for nothing, and the next deal is game 2.
  const again = k.back(2);
  assert.equal(again.conn.last('needLog'), undefined);
  a.room.handle(a.member, a.conn, { t: 'ready', on: true });
  b.room.handle(b.member, b.conn, { t: 'ready', on: true });
  again.room.handle(again.member, again.conn, { t: 'ready', on: true });
  k.timers.advance(COUNTDOWN_MS);
  assert.equal(a.conn.last('game').gameId, 2);
});

test('the asked phone reconnecting is asked again on its new socket', () => {
  const k = crashed();
  k.back(0);
  const again = k.back(0);
  assert.deepEqual(again.conn.last('needLog'), { t: 'needLog', gameId: 1 });
  again.room.handle(again.member, again.conn, k.log());
  assert.equal(again.room.hasGame, true);
});

test('no deal while a lost game is being asked for', () => {
  const k = crashed();
  const a = k.back(0);
  const b = k.back(1);
  for (const p of [a, b]) p.room.handle(p.member, p.conn, { t: 'ready', on: true });
  assert.equal(a.conn.last('countdown'), undefined);
  a.room.handle(a.member, a.conn, { t: 'start' });
  assert.equal(a.room.hasGame, false);
  assert.equal(a.conn.last('error').code, 'bad');
});

test('leaves in a log keep those seats out', () => {
  const k = crashed(3);
  const a = k.back(0);
  a.room.handle(a.member, a.conn, k.log({ moves: ['d', '!leave:2'], next: 0 }));
  const g = a.conn.last('game');
  assert.deepEqual(g.players.map((p: any) => p.state), ['here', 'away', 'left']);
  a.room.handle(a.member, a.conn, { t: 'move', gameId: 1, expectSeq: 3, move: 'd', next: 2 });
  assert.equal(a.conn.last('error').code, 'bad');
});

test('a log that names a winner ends the game with the crown', () => {
  const k = crashed();
  const a = k.back(0);
  a.room.handle(a.member, a.conn, k.log({ moves: ['d', 'w'], next: 0, winner: 1 }));
  assert.deepEqual(a.conn.last('ended'), { t: 'ended', gameId: 1, reason: 'won', winner: k.seats[1] });
  const b = k.back(1);
  assert.equal(roomOf(b.conn).members.find((m: any) => m.id === k.seats[1]).wins, 1);
});

test('a desync after a recovery ends the game with no crown', () => {
  const k = crashed();
  const a = k.back(0);
  const b = k.back(1);
  a.room.handle(a.member, a.conn, k.log());
  b.room.handle(b.member, b.conn, { t: 'desync', gameId: 1, seq: 1 });
  assert.equal(a.conn.last('ended').reason, 'desync');
  assert.deepEqual(winsOf(a.conn), [0, 0]);
});

test('a game where a player left the room can still be recovered; their seat stays out', () => {
  const k = crashed(3);
  const leaver = k.s.bySeat[2]!;
  k.s.room.handle(leaver.member, leaver.conn, { t: 'leaveRoom' }); // writes !leave:2, then no record
  const a = k.back(0);
  a.room.handle(a.member, a.conn, k.log({ moves: ['d', '!leave:2'], next: 0 }));
  assert.equal(a.room.hasGame, true);
  assert.deepEqual(a.conn.last('game').players.map((p: any) => p.state), ['here', 'away', 'left']);
  assert.equal(a.room.members.has(leaver.member.token), false);
  // An id the room never issued is refused even for a seat that left.
  const k2 = crashed(3);
  const a2 = k2.back(0);
  a2.room.handle(a2.member, a2.conn, k2.log({ seats: [k2.seats[0]!, k2.seats[1]!, 99], moves: ['!leave:2'], next: 0 }));
  assert.equal(a2.room.hasGame, false);
});

test('reviving former seats must fit the room', () => {
  const k = crashed();
  const a = k.back(0);
  for (let i = 0; i < 5; i++) join(k.rooms, k.store, k.timers, tok(`new${i}`)); // the room is full
  a.room.handle(a.member, a.conn, k.log());
  assert.equal(a.conn.last('error').code, 'bad');
  assert.equal(a.room.hasGame, false);
});

test('a seated player away since before the recovery is not removed from the room mid-game', () => {
  const k = crashed();
  const a = k.back(0);
  const b = k.back(1);
  b.room.disconnect(b.conn); // their idle clock starts: there's no game yet
  a.room.handle(a.member, a.conn, k.log());
  k.timers.advance(IDLE_MEMBER_MS);
  assert.equal(a.room.members.has(b.member.token), true);
  assert.deepEqual(roomOf(a.conn).members.map((m: any) => m.id).sort(), [...k.seats].sort());
});

test('members who readied while a lost game was asked for get the countdown once it is given up', () => {
  const k = crashed();
  const a = k.back(0);
  const b = k.back(1);
  for (const p of [a, b]) p.room.handle(p.member, p.conn, { t: 'ready', on: true });
  k.timers.advance(2 * LOG_WAIT_MS);
  assert.equal(a.conn.last('ended').reason, 'abandoned');
  assert.equal(a.conn.last('countdown').inMs, COUNTDOWN_MS);
  k.timers.advance(COUNTDOWN_MS);
  assert.equal(a.conn.last('game').gameId, 2);
});

test('when the asked phone drops and another is waiting, the other is asked at once, and the first never again', () => {
  const k = crashed();
  const a = k.back(0);
  const b = k.back(1);
  a.room.disconnect(a.conn);
  assert.deepEqual(b.conn.last('needLog'), { t: 'needLog', gameId: 1 });
  const again = k.back(0);
  assert.equal(again.conn.last('needLog'), undefined);
  k.timers.advance(LOG_WAIT_MS);
  assert.equal(again.conn.last('ended').reason, 'abandoned'); // b never answered, and a isn't asked twice
});

test('a game id too large to count past asks for nothing', () => {
  const store = tempStore();
  const r = join(new Map(), store, new FakeTimers(), tok('p0'), { gameId: 2 ** 53 });
  assert.equal(r.conn.last('needLog'), undefined);
});

test('a restored game nobody returns to is discarded after 2 minutes', () => {
  const store = tempStore();
  const s = started(2, store);
  const t2 = new FakeTimers();
  const restored = restart(s.room, store, t2);
  t2.advance(ABANDON_MS);
  assert.equal(restored.hasGame, false);
  assert.equal(store.loadRoom(ROOM_ID, t2.now())!.lastGameEnded, true);
});

test(`a restored game's id is never dealt again, even if its deal wasn't saved`, () => {
  const s = started(2); // no store: the record below never heard of game 1
  const rec: RoomRecord = {
    id: ROOM_ID, game: 'e8s', hostMember: 1, nextMemberId: 3, rules: null, lastGameId: 0, lastGameEnded: true,
    lastActive: 0, members: s.members.map((m) => ({ token: m.token, id: m.id, name: m.name, wins: 0, joinedAt: 0 })),
  };
  const t2 = new FakeTimers();
  const restored = Room.load(rec, s.room.gameSnapshot(), t2);
  const ms = s.members.map((m) => restored.hello(new FakeConn(), hello(m.token))!);
  const mover = ms.find((m) => m.id === s.game.seats[0])!;
  restored.handle(mover, mover.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'w', next: 1, winner: 0 });
  for (const m of ms) restored.handle(m, m.conn!, { t: 'ready', on: true });
  t2.advance(COUNTDOWN_MS);
  assert.equal((ms[0]!.conn as FakeConn).last('game').gameId, 2);
});

test('a room stays in memory while any of its timers runs', () => {
  const { room, timers, conns, members } = setup(2);
  assert.equal(room.busy, false);
  for (const m of members) room.handle(m, m.conn!, { t: 'ready', on: true });
  assert.equal(room.busy, true); // the countdown
  room.handle(members[0]!, members[0]!.conn!, { t: 'ready', on: false });
  room.disconnect(conns[0]!);
  room.disconnect(conns[1]!);
  assert.equal(room.busy, true); // idle clocks
  timers.advance(IDLE_MEMBER_MS);
  assert.equal(room.busy, false);
  const k = crashed();
  const a = k.back(0);
  a.room.disconnect(a.conn);
  assert.equal(a.room.busy, true); // a recovery waits for its log
});

// MARK: rules versions

for (const rv of [0, 2, 999]) {
  test(`a hello with rv ${rv} is refused against the 1-to-1 range, and makes no member`, () => {
    const room = newRoom();
    const c = new FakeConn();
    assert.equal(room.hello(c, hello(tok('p0'), { rv })), null);
    assert.deepEqual(c.last('error'), { t: 'error', code: rv < 1 ? 'upgrade' : 'bad' });
    assert.equal(c.closed?.code, rv < 1 ? CloseCode.upgrade : CloseCode.badRv);
    assert.equal(room.members.size, 0);
  });
}

test('a room where one hello was refused for its rv still deals at rv 1', () => {
  const { room, timers, conns, members } = setup(2);
  assert.equal(room.hello(new FakeConn(), hello(tok('cheat'), { rv: 999 })), null);
  for (const m of members) room.handle(m, m.conn!, { t: 'ready', on: true });
  timers.advance(COUNTDOWN_MS);
  assert.equal(conns[0]!.last('game').rv, 1);
  assert.equal(conns[0]!.last('game').seats.length, 2);
});

// MARK: chat

test('an emote and a quick phrase are relayed to everyone, the sender too, from their member id', () => {
  const s = setup(3);
  s.room.handle(s.members[1]!, s.conns[1]!, { t: 'emote', id: 4 });
  for (const c of s.conns) assert.deepEqual(c.last('emote'), { t: 'emote', from: 2, id: 4 });
  s.room.handle(s.members[2]!, s.conns[2]!, { t: 'quick', id: 7 });
  for (const c of s.conns) assert.deepEqual(c.last('quick'), { t: 'quick', from: 3, id: 7 });
});

test('within 2 s a member is dropped silently, emote and quick alike; others are not held up', () => {
  const s = setup(2);
  const [a, b] = s.members as [Member, Member];
  const watcher = s.conns[1]!;
  const relayed = () => watcher.all('emote').length + watcher.all('quick').length;
  const errors = () => s.conns[0]!.all('error').length;
  s.room.handle(a, a.conn!, { t: 'emote', id: 0 });
  s.timers.advance(CHAT_COOLDOWN_MS - 1);
  s.room.handle(a, a.conn!, { t: 'emote', id: 1 });
  s.room.handle(a, a.conn!, { t: 'quick', id: 1 }); // one cooldown for both
  assert.equal(relayed(), 1);
  assert.equal(errors(), 0);
  s.room.handle(b, b.conn!, { t: 'quick', id: 2 }); // per member
  assert.equal(relayed(), 2);
  s.timers.advance(1); // 2 s after the last relayed one, not the dropped ones
  s.room.handle(a, a.conn!, { t: 'quick', id: 3 });
  assert.equal(relayed(), 3);
});

test('spectators chat during a game, and the cooldown outlives a reconnect', () => {
  const s = setup(3);
  for (const m of s.members.slice(0, 2)) s.room.handle(m, m.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[0]!, s.conns[0]!, { t: 'start' });
  assert.equal(s.room.hasGame, true);
  assert.equal(s.room.spectatorCount, 1);
  const spec = s.members[2]!;
  s.room.handle(spec, spec.conn!, { t: 'emote', id: 5 });
  assert.deepEqual(s.conns[0]!.last('emote'), { t: 'emote', from: 3, id: 5 });
  const c = new FakeConn();
  s.room.hello(c, hello(tok('p2')));
  s.room.handle(spec, c, { t: 'emote', id: 6 });
  assert.equal(c.last('emote'), undefined);
});

test('an emote ends instant skips, even one the cooldown drops', () => {
  const s = started(3);
  let seq = 0;
  act(s, 2, { t: 'emote', id: 0 }); // starts the cooldown
  for (let i = 0; i < 2; i++) seq = idleRound(s, seq, 2).seq;
  act(s, 2, { t: 'quick', id: 1 }); // dropped (no time passed), but the player is here
  assert.equal(idleRound(s, seq, 2).inMs, TURN_MS);
});

// MARK: limits and logs

test(`at ${MAX_ROOMS.toLocaleString('en')} rooms in memory a new room is refused with 1013; rooms already open still admit`, () => {
  const timers = new FakeTimers();
  const rooms = new Map<string, Room>();
  const open = newRoom(timers);
  for (let i = 0; i < MAX_ROOMS; i++) rooms.set(`room-${i}`, open);
  const c = new FakeConn();
  const log = mock.method(console, 'log', () => {});
  try {
    assert.equal(admit(rooms, 'room-new-0123456789', c, hello(tok('p0')), timers), null);
    assert.deepEqual(JSON.parse(String(log.mock.calls[0]!.arguments[0])), { event: 'limit', kind: 'rooms' });
  } finally {
    log.mock.restore();
  }
  assert.equal(c.closed?.code, CloseCode.busy);
  assert.equal(c.closed?.code, 1013);
  assert.equal(rooms.size, MAX_ROOMS);
  assert.ok(admit(rooms, 'room-7', new FakeConn(), hello(tok('p0')), timers));
});

test('at the rooms cap, a room stored in SQLite but not in memory is refused too, and its record is kept', () => {
  const store = tempStore();
  const timers = new FakeTimers();
  const stored = new Map<string, Room>();
  admit(stored, ROOM_ID, new FakeConn(), hello(tok('p0')), timers, store);
  const rooms = new Map<string, Room>();
  const open = newRoom(timers);
  for (let i = 0; i < MAX_ROOMS; i++) rooms.set(`room-${i}`, open);
  const c = new FakeConn();
  const log = mock.method(console, 'log', () => {});
  try {
    assert.equal(admit(rooms, ROOM_ID, c, hello(tok('p0')), timers, store), null);
  } finally {
    log.mock.restore();
  }
  assert.equal(c.closed?.code, CloseCode.busy);
  assert.equal(store.loadRoom(ROOM_ID, timers.now())?.members.length, 1);
});

test('a room, a deal, a game end and a recovery are logged as JSON lines with no token, name or whole room id', () => {
  const log = mock.method(console, 'log', () => {});
  const lines = () => log.mock.calls.map((c) => String(c.arguments[0]));
  try {
    const rooms = new Map<string, Room>();
    const timers = new FakeTimers();
    const a = admit(rooms, ROOM_ID, new FakeConn(), hello(tok('p0'), { name: 'Secretname' }), timers)!;
    const b = admit(rooms, ROOM_ID, new FakeConn(), hello(tok('p1'), { name: 'Othername' }), timers)!;
    const spec = admit(rooms, ROOM_ID, new FakeConn(), hello(tok('p2')), timers)!;
    assert.ok(spec);
    for (const j of [a, b]) a.room.handle(j.member, j.member.conn!, { t: 'ready', on: true });
    a.room.handle(a.member, a.member.conn!, { t: 'start' }); // the spectator isn't ready, so no countdown
    a.room.handle(a.member, a.member.conn!, { t: 'vote', end: true });
    a.room.handle(b.member, b.member.conn!, { t: 'vote', end: true });
    const k = crashed();
    const back = k.back(0);
    back.room.handle(back.member, back.conn, k.log());

    const events = lines().map((l) => JSON.parse(l));
    const tag = ROOM_ID.slice(0, 8);
    assert.deepEqual(events.slice(0, 3), [
      { event: 'roomCreated', room: tag, game: 'e8s' },
      { event: 'deal', room: tag, gameId: 1, players: 2, spectators: 1, rv: 1 },
      { event: 'gameEnded', room: tag, gameId: 1, reason: 'vote', moves: 0 },
    ]);
    const recovery = events.filter((e) => e.event === 'recovery').map((e) => e.outcome);
    assert.deepEqual(recovery, ['asked', 'restored']);
    for (const l of lines()) {
      for (const secret of ['tkn_', 'Secretname', 'Othername', ROOM_ID]) assert.equal(l.includes(secret), false, l);
    }
  } finally {
    log.mock.restore();
  }
});

test('a refused log and a given-up recovery are logged', () => {
  const log = mock.method(console, 'log', () => {});
  try {
    const k = crashed();
    const a = k.back(0);
    a.room.handle(a.member, a.conn, k.log({ next: 9 }));
    const outcomes = log.mock.calls
      .map((c) => JSON.parse(String(c.arguments[0])))
      .filter((e) => e.event === 'recovery')
      .map((e) => e.outcome);
    assert.deepEqual(outcomes, ['asked', 'refused', 'abandoned']);
  } finally {
    log.mock.restore();
  }
});

// MARK: whole suite (keep last)

test('no frame sent in this suite contains a token, and every frame matches the shared fixtures', () => {
  assert.ok(sentFrames.length > 100);
  for (const f of sentFrames) assert.equal(JSON.stringify(f).includes('tkn_'), false, JSON.stringify(f));
  for (const t of OUTBOUND) {
    const fx = fixture(t);
    const frames = sentFrames.filter((f) => f.t === t);
    assert.ok(frames.length > 0, `no ${t} frame was sent`);
    for (const f of frames) assert.ok(matchesValid(f, fx), `${t} doesn't match docs/live-fixtures/${t}.json: ${JSON.stringify(f)}`);
  }
  for (const t of RELAYED) {
    const relay = fixture(t).relay!;
    const frames = sentFrames.filter((f) => f.t === t);
    assert.ok(frames.length > 0, `no ${t} frame was sent`);
    for (const f of frames) assert.ok(matchesValid(f, relay), `${t} doesn't match the relay in docs/live-fixtures/${t}.json: ${JSON.stringify(f)}`);
  }
});
