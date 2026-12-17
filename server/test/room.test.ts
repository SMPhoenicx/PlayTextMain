import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Room, CloseCode, admit, type Member } from '../src/room.js';
import {
  ABANDON_MS,
  ACK_TIMEOUT_MS,
  COUNTDOWN_MS,
  IDLE_MEMBER_MS,
  PROTOCOL_VERSION,
  TURN_MS,
  gameInfo,
  maxMoves,
  type Hello,
  type Inbound,
} from '../src/protocol.js';
import { FakeConn, FakeTimers, sentFrames } from './fakes.js';
import { OUTBOUND, fixture, matchesValid } from './fixtures.js';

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

const newRoom = (timers = new FakeTimers()) => new Room('room-0123456789abcdef', 'e8s', timers);

/** A room with `n` members connected, host first. Member i has token tkn_p<i> and id i + 1. */
function setup(n: number) {
  const timers = new FakeTimers();
  const room = newRoom(timers);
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
function started(n: number) {
  const s = setup(n);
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

test('a countdown that reaches zero but fails the rules-version check is called off', () => {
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
});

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

test('a ready player on an older rules version is un-readied with the upgrade error and left out', () => {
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
});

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

test('a snapshot restores members, ids, crowns, rules, the game and the time left on the turn', () => {
  const s = setup(2);
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'rules', c: 'd=1' });
  for (const m of s.members) s.room.handle(m, m.conn!, { t: 'ready', on: true });
  s.timers.advance(COUNTDOWN_MS);
  const seats = s.conns[0]!.last('game').seats as number[];
  const mover = s.members.find((m) => m.id === seats[0])!;
  const waiter = s.members.find((m) => m.id === seats[1])!;
  s.room.handle(mover, mover.conn!, { t: 'move', gameId: 1, expectSeq: 1, move: 'a', next: 1 });
  s.timers.advance(15_000);
  const snap = JSON.parse(JSON.stringify(s.room.snapshot()));

  const t2 = new FakeTimers();
  const restored = Room.restore(snap, t2);
  const c = new FakeConn();
  const back = restored.hello(c, hello(waiter.token, { gameId: 1, gameSeq: 0 }))!;
  assert.equal(back.id, waiter.id);
  const game = c.last('game');
  assert.deepEqual(game.moves, ['a']);
  assert.deepEqual(game.seats, seats);
  assert.equal(game.c, 'd=1');
  assert.deepEqual(game.turn, { seat: 1, inMs: TURN_MS - 15_000 });
  assert.equal(game.seed, snap.current.seed);
  assert.equal(roomOf(c).rules, 'd=1');

  const late = restored.hello(new FakeConn(), hello(tok('late')))!;
  assert.equal(late.id, 3);

  t2.advance(TURN_MS - 15_000);
  assert.equal(c.last('moved').move, '!skip');
});

test('a restored room removes members who stay away, but keeps the seated ones', () => {
  const s = setup(3);
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[1]!, s.members[1]!.conn!, { t: 'ready', on: true });
  s.room.handle(s.members[0]!, s.members[0]!.conn!, { t: 'start' }); // p2 spectates
  const [first, second] = s.conns[0]!.last('game').seats as number[];
  const t2 = new FakeTimers();
  const restored = Room.restore(JSON.parse(JSON.stringify(s.room.snapshot())), t2);
  const c = new FakeConn();
  const mover = restored.hello(c, hello(tok(`p${first! - 1}`)))!;
  // Keep the game going with only seat 0 back, passing the turn to itself.
  for (let seq = 1; seq <= IDLE_MEMBER_MS / 1_000; seq++) {
    t2.advance(1_000);
    restored.handle(mover, c, { t: 'move', gameId: 1, expectSeq: seq, move: 'd', next: 0 });
  }
  assert.equal(restored.hasGame, true);
  assert.equal(restored.members.has(tok('p2')), false); // the spectator's 10 minutes ran out
  assert.equal(restored.members.has(tok(`p${second! - 1}`)), true); // seated: kept until the game ends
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

test('a snapshot keeps who left, the skip counts and the votes', () => {
  const s = started(4);
  act(s, 3, { t: 'leaveGame' });
  act(s, 0, { t: 'ack', gameId: 1, seq: 1, next: 0 });
  act(s, 1, { t: 'vote', end: true });
  const t2 = new FakeTimers();
  const restored = Room.restore(JSON.parse(JSON.stringify(s.room.snapshot())), t2);
  const conns = s.bySeat.slice(0, 3).map((p) => {
    const c = new FakeConn();
    restored.hello(c, hello(p.member.token));
    return c;
  });
  const game = conns[2]!.last('game');
  assert.deepEqual(game.players.map((p: any) => p.state), ['here', 'here', 'here', 'left']);
  assert.deepEqual(game.votes, { yes: [s.bySeat[1]!.member.id], needed: 3 });
});

test('a snapshot keeps instant skips and a turn a leave paused', () => {
  const s = started(3);
  s.room.disconnect(s.bySeat[1]!.conn);
  let seq = 0;
  for (let i = 0; i < 2; i++) seq = idleRound(s, seq, 1).seq; // seat 1 is in instant mode
  s.timers.advance(10_000);
  act(s, 2, { t: 'leaveGame' }); // pauses seat 0's turn, 30 s left
  const restored = Room.restore(JSON.parse(JSON.stringify(s.room.snapshot())), new FakeTimers());
  const c0 = new FakeConn();
  const p0 = restored.hello(c0, hello(s.bySeat[0]!.member.token))!;
  restored.handle(p0, c0, { t: 'ack', gameId: 1, seq: seq + 1, next: 0 });
  assert.deepEqual(c0.last('turn'), { t: 'turn', gameId: 1, seat: 0, inMs: TURN_MS - 10_000 });
  restored.handle(p0, c0, { t: 'move', gameId: 1, expectSeq: seq + 2, move: 'd', next: 1 });
  assert.equal(c0.last('moved').turn.inMs, 0);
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
});
