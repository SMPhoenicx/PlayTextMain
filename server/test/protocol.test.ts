import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseInbound, characterCount, gameInfo, maxMoves, LOG_BUDGET, MAX_MOVE_LENGTH } from '../src/protocol.js';

const j = (o: unknown) => JSON.stringify(o);

test('a well-formed hello parses, keeping only known fields (color is gone)', () => {
  const f = parseInbound(j({ t: 'hello', pv: 1, g: 'e8s', rv: 1, token: 'abc', name: 'Sam', color: 'red', gameId: 2, gameSeq: 5, extra: 1 }));
  assert.deepEqual(f, { t: 'hello', pv: 1, g: 'e8s', rv: 1, token: 'abc', name: 'Sam', gameId: 2, gameSeq: 5 });
});

test('a hello name is trimmed, and blank or over 24 characters means none', () => {
  const name = (n: unknown) => (parseInbound(j({ t: 'hello', pv: 1, g: 'e8s', rv: 1, token: 'abc', name: n })) as any)?.name;
  const ok = (n: unknown) => parseInbound(j({ t: 'hello', pv: 1, g: 'e8s', rv: 1, token: 'abc', name: n })) !== null;
  assert.equal(name('  Sam \n'), 'Sam');
  assert.equal(name(''), undefined);
  assert.equal(name(' \t '), undefined);
  assert.equal(ok(''), true);
  assert.equal(name('x'.repeat(24)), 'x'.repeat(24));
  assert.equal(name(`  ${'x'.repeat(24)}  `), 'x'.repeat(24));
  assert.equal(ok('x'.repeat(25)), true); // the phone keeps its place, as "Player N"
  assert.equal(name('x'.repeat(25)), undefined);
  assert.equal(name('\u0085Sam\u0085'), 'Sam'); // trimmed as Swift trims
  assert.equal(ok(5), false);
});

test('a name counts characters as the phone does, not UTF-16 units', () => {
  const family = '👨‍👩‍👧‍👦'; // one character, 11 UTF-16 units
  assert.equal(characterCount(family), 1);
  assert.equal(characterCount('é'), 1); // e + combining accent
  const name = (n: string) => (parseInbound(j({ t: 'hello', pv: 1, g: 'e8s', rv: 1, token: 'abc', name: n })) as any)?.name;
  assert.equal(name(family.repeat(24)), family.repeat(24));
  assert.equal(name(family.repeat(25)), undefined);
});

test('ready, rules and leaveRoom parse', () => {
  assert.deepEqual(parseInbound(j({ t: 'ready', on: true })), { t: 'ready', on: true });
  assert.deepEqual(parseInbound(j({ t: 'rules', c: 'd=1' })), { t: 'rules', c: 'd=1' });
  assert.deepEqual(parseInbound(j({ t: 'rules', c: null })), { t: 'rules', c: null });
  assert.equal(parseInbound(j({ t: 'rules', c: 'a'.repeat(64) }))?.t, 'rules');
  assert.equal(parseInbound(j({ t: 'rules', c: 'a'.repeat(65) })), null);
  assert.equal(parseInbound(j({ t: 'rules' })), null);
  assert.deepEqual(parseInbound(j({ t: 'leaveRoom', extra: 1 })), { t: 'leaveRoom' });
});

test('malformed frames are rejected', () => {
  for (const raw of [
    'not json',
    '[]',
    'null',
    j({ t: 'nope' }),
    j({ t: 'hello', pv: '1', g: 'e8s', rv: 1, token: 'a' }),
    j({ t: 'hello', pv: 1, g: 'e8s', rv: 1, token: '' }),
    j({ t: 'hello', pv: 1, g: 'e8s', rv: 1, token: 'a', name: 25 }),
    j({ t: 'move', gameId: 1, expectSeq: 1.5, move: 'd', next: 0 }),
    j({ t: 'move', gameId: 1, expectSeq: 1, move: '', next: 0 }),
    j({ t: 'move', gameId: 1, expectSeq: 1, move: 'x'.repeat(MAX_MOVE_LENGTH + 1), next: 0 }),
    j({ t: 'ack', gameId: 1, seq: 1 }),
    j({ t: 'desync', gameId: 1 }),
  ]) {
    assert.equal(parseInbound(raw), null, raw);
  }
});

test('a client can never send a reserved server move', () => {
  assert.equal(parseInbound(j({ t: 'move', gameId: 1, expectSeq: 1, move: '!skip', next: 0 })), null);
  assert.equal(parseInbound(j({ t: 'move', gameId: 1, expectSeq: 1, move: '!leave:0', next: 0 })), null);
});

test('optional winner is kept on moves and acks', () => {
  assert.deepEqual(parseInbound(j({ t: 'move', gameId: 1, expectSeq: 1, move: 'p:QS', next: 1, winner: 0 })), {
    t: 'move', gameId: 1, expectSeq: 1, move: 'p:QS', next: 1, winner: 0,
  });
  assert.deepEqual(parseInbound(j({ t: 'ack', gameId: 1, seq: 3, next: 0 })), { t: 'ack', gameId: 1, seq: 3, next: 0 });
});

test('leaveGame, here and vote parse', () => {
  assert.deepEqual(parseInbound(j({ t: 'leaveGame' })), { t: 'leaveGame' });
  assert.deepEqual(parseInbound(j({ t: 'here', extra: 1 })), { t: 'here' });
  assert.deepEqual(parseInbound(j({ t: 'vote', end: false })), { t: 'vote', end: false });
  assert.equal(parseInbound(j({ t: 'vote' })), null);
  assert.equal(parseInbound(j({ t: 'vote', end: 'yes' })), null);
});

test('game tables match own keys only, and the e8s cap is 1,706 moves', () => {
  assert.deepEqual(gameInfo('e8s'), { seatLimit: 6, maxMoveLength: 8 });
  for (const g of ['__proto__', 'constructor', 'toString', 'valueOf', 'c8x']) assert.equal(gameInfo(g), undefined, g);
  const info = gameInfo('e8s')!;
  assert.equal(maxMoves(info), 1706);
  // The cap's worst-case log, longest moves joined by separators, fits the budget.
  assert.ok(maxMoves(info) * (info.maxMoveLength + 1) - 1 <= LOG_BUDGET);
});
