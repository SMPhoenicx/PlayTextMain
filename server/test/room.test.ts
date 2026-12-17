import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Room, CloseCode, type Member } from '../src/room.js';
import {
  ABANDON_MS,
  ACK_TIMEOUT_MS,
  COUNTDOWN_MS,
  IDLE_MEMBER_MS,
  PROTOCOL_VERSION,
  TURN_MS,
  type Hello,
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

test('a member leaving the room mid-game keeps their seat, whose turns time out', () => {
  const { room, timers, bySeat, conns } = started(3);
  room.handle(bySeat[0]!.member, bySeat[0]!.member.conn!, { t: 'leaveRoom' });
  assert.equal(room.hasGame, true);
  timers.advance(TURN_MS);
  const other = conns.find((c) => c !== bySeat[0]!.conn)!;
  assert.equal(other.last('moved').move, '!skip');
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
  assert.deepEqual(conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'won', winner: 0 });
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
  assert.deepEqual(conns[0]!.last('ended'), { t: 'ended', gameId: 1, reason: 'won', winner: 1 });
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
