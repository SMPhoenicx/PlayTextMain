import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseInbound } from '../src/protocol.js';
import { INBOUND, OUTBOUND, RELAYED, fixture, matchesValid } from './fixtures.js';

for (const t of INBOUND) {
  test(`${t} fixtures: valid frames parse, invalid ones are rejected`, () => {
    const fx = fixture(t);
    assert.ok(fx.valid.length > 0);
    for (const f of fx.valid) {
      const parsed = parseInbound(JSON.stringify(f));
      assert.notEqual(parsed, null, JSON.stringify(f));
      assert.equal(parsed!.t, t);
    }
    for (const f of fx.invalid) assert.equal(parseInbound(JSON.stringify(f)), null, JSON.stringify(f));
  });
}

for (const t of OUTBOUND) {
  test(`${t} fixtures: invalid frames never have a valid frame's shape`, () => {
    const fx = fixture(t);
    assert.ok(fx.valid.length > 0 && fx.invalid.length > 0);
    for (const f of fx.valid) assert.equal(f.t, t);
    for (const f of fx.invalid) assert.equal(matchesValid(f, fx), false, JSON.stringify(f));
  });
}

for (const t of RELAYED) {
  test(`${t} relay fixtures: invalid frames never have a valid frame's shape, and none parses as a client frame's shape`, () => {
    const fx = fixture(t);
    const relay = fx.relay!;
    assert.ok(relay.valid.length > 0 && relay.invalid.length > 0);
    for (const f of relay.valid) assert.equal(f.t, t);
    for (const f of relay.invalid) assert.equal(matchesValid(f, relay), false, JSON.stringify(f));
    // The two forms differ by `from`, so a phone can't mistake one for the other.
    for (const f of fx.valid) assert.equal(matchesValid(f, relay), false, JSON.stringify(f));
  });
}
