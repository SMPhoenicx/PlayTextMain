import { mock, test } from 'node:test';
import assert from 'node:assert/strict';
import {
  DealCounter,
  HELLOS_PER_IP_PER_MIN,
  HelloLimiter,
  MAX_SOCKETS,
  clientIp,
  logEvent,
  logLimit,
  parseExempt,
  roomTag,
  socketsFull,
} from '../src/ops.js';

test('X-Forwarded-For is trusted only from loopback, and its last entry is the client', () => {
  assert.equal(clientIp('127.0.0.1', '203.0.113.7'), '203.0.113.7');
  assert.equal(clientIp('::ffff:127.0.0.1', '203.0.113.7'), '203.0.113.7');
  assert.equal(clientIp('::1', '203.0.113.7'), '203.0.113.7');
  assert.equal(clientIp('127.0.0.1', '10.0.0.1, 203.0.113.7'), '203.0.113.7'); // a forged first entry is ignored
  assert.equal(clientIp('127.0.0.1', ['10.0.0.1', '203.0.113.7']), '203.0.113.7');
  assert.equal(clientIp('198.51.100.2', '203.0.113.7'), '198.51.100.2'); // not through Caddy: the peer
  assert.equal(clientIp('127.0.0.1', undefined), '127.0.0.1'); // a local client
  assert.equal(clientIp('127.0.0.1', ' '), '127.0.0.1');
  assert.equal(clientIp(undefined, '203.0.113.7'), 'unknown');
});

test(`${HELLOS_PER_IP_PER_MIN} hellos per IP per minute pass, the next is refused, and a new minute starts afresh`, () => {
  let now = 0;
  const log = mock.method(console, 'log', () => {});
  try {
    const limiter = new HelloLimiter(() => now);
    for (let i = 0; i < HELLOS_PER_IP_PER_MIN; i++) assert.equal(limiter.allow('a'), true);
    assert.equal(limiter.allow('a'), false);
    assert.equal(limiter.allow('a'), false);
    assert.equal(limiter.allow('b'), true); // per IP
    // One line per IP and window, without the IP.
    assert.deepEqual(log.mock.calls.map((c) => c.arguments[0]), [JSON.stringify({ event: 'limit', kind: 'hellos' })]);
    now = 59_999;
    assert.equal(limiter.allow('a'), false);
    now = 60_000;
    assert.equal(limiter.allow('a'), true);
  } finally {
    log.mock.restore();
  }
});

test('exempt IPs are never limited, and prune drops finished windows', () => {
  let now = 0;
  const limiter = new HelloLimiter(() => now, parseExempt(' 127.0.0.1 ,203.0.113.7,'));
  for (let i = 0; i < HELLOS_PER_IP_PER_MIN * 3; i++) assert.equal(limiter.allow('127.0.0.1'), true);
  assert.equal(limiter.size, 0);
  limiter.allow('a');
  now = 30_000;
  limiter.allow('b');
  now = 60_000;
  limiter.prune();
  assert.equal(limiter.size, 1); // b's window runs to 90 s
  assert.deepEqual([...parseExempt(undefined)], []);
});

test(`the socket cap is ${MAX_SOCKETS.toLocaleString('en')}`, () => {
  assert.equal(socketsFull(MAX_SOCKETS - 1), false);
  assert.equal(socketsFull(MAX_SOCKETS), true);
});

test('deals count over the last hour only', () => {
  const d = new DealCounter();
  const min = 60_000;
  d.record(0);
  d.record(30 * min);
  d.record(30 * min + 5);
  assert.equal(d.lastHour(59 * min), 3);
  assert.equal(d.lastHour(60 * min), 2); // minute 0 has dropped out
  d.record(90 * min); // reuses minute 30's bucket
  assert.equal(d.lastHour(90 * min), 1);
  assert.equal(d.lastHour(200 * min), 0);
});

test('a log line is one JSON object, and a room shows only its first 8 characters', () => {
  const log = mock.method(console, 'log', () => {});
  try {
    logEvent('deal', { room: roomTag('AbCdEfGh12345678ijkl'), gameId: 2 });
    assert.deepEqual(JSON.parse(String(log.mock.calls[0]!.arguments[0])), { event: 'deal', room: 'AbCdEfGh', gameId: 2 });
  } finally {
    log.mock.restore();
  }
});

test('limit hits log at most once a minute per kind', () => {
  const log = mock.method(console, 'log', () => {});
  try {
    logLimit('sockets', 1_000_000);
    logLimit('sockets', 1_000_000 + 59_999);
    logLimit('rooms', 1_000_000 + 59_999); // its own minute
    logLimit('sockets', 1_000_000 + 60_000);
    assert.deepEqual(log.mock.calls.map((c) => JSON.parse(String(c.arguments[0])).kind), ['sockets', 'rooms', 'sockets']);
  } finally {
    log.mock.restore();
  }
});
