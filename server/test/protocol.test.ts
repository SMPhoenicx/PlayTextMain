import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseInbound, MAX_MOVE_LENGTH } from '../src/protocol.js';

const j = (o: unknown) => JSON.stringify(o);

test('a well-formed hello parses, keeping only known fields', () => {
  const f = parseInbound(j({ t: 'hello', pv: 1, g: 'c8x', rv: 1, token: 'abc', name: 'Sam', gameId: 2, gameSeq: 5, extra: 1 }));
  assert.deepEqual(f, { t: 'hello', pv: 1, g: 'c8x', rv: 1, token: 'abc', name: 'Sam', gameId: 2, gameSeq: 5 });
});

test('malformed frames are rejected', () => {
  for (const raw of [
    'not json',
    '[]',
    'null',
    j({ t: 'nope' }),
    j({ t: 'hello', pv: '1', g: 'c8x', rv: 1, token: 'a' }),
    j({ t: 'hello', pv: 1, g: 'c8x', rv: 1, token: '' }),
    j({ t: 'hello', pv: 1, g: 'c8x', rv: 1, token: 'a', name: 'x'.repeat(25) }),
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
