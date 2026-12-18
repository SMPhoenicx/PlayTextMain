import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { BACKUPS_KEPT, ROOM_TTL_MS } from '../src/protocol.js';
import type { GameSnapshot, RoomRecord } from '../src/room.js';
import { GAME_ROW_VERSION, Store } from '../src/store.js';
import { tempDir } from './fakes.js';

const DAY = 24 * 60 * 60_000;
/** 2026-12-17 00:00 UTC. */
const T0 = Date.UTC(2026, 11, 17);

const record = (over: Partial<RoomRecord> = {}): RoomRecord => ({
  id: 'room-a',
  game: 'e8s',
  hostMember: 1,
  nextMemberId: 4,
  rules: 'd=1',
  lastGameId: 2,
  lastGameEnded: true,
  lastActive: T0,
  members: [
    { token: 'tkn_a', id: 1, name: 'Sam', wins: 3, joinedAt: T0 - 5_000 },
    { token: 'tkn_c', id: 3, name: null, wins: 0, joinedAt: T0 - 1_000 },
  ],
  ...over,
});

const game: GameSnapshot = {
  id: 2,
  seed: '18446744073709551615',
  seats: [3, 1],
  rv: 1,
  c: null,
  moves: ['d', '!skip'],
  turn: { seat: 1, inMs: 12_000 },
  pendingAck: null,
  players: [
    { skips: 0, instant: false, left: false },
    { skips: 1, instant: false, left: false },
  ],
  votes: [3],
};

test('a room record and its crowns survive reopening the database', () => {
  const dir = tempDir();
  const a = new Store(dir);
  a.saveRoom(record());
  a.close();
  const b = new Store(dir);
  assert.deepEqual(b.loadRoom('room-a', T0), record());
  assert.equal(b.loadRoom('room-b', T0), null);
  b.close();
});

test('a save rewrites the members: a removed one is gone, a changed one is updated', () => {
  const s = new Store(tempDir());
  s.saveRoom(record());
  const next = record({
    members: [{ token: 'tkn_a', id: 1, name: 'Sammy', wins: 4, joinedAt: T0 - 5_000 }],
    lastGameEnded: false,
    lastGameId: 3,
    rules: null,
    hostMember: null,
  });
  s.saveRoom(next);
  assert.deepEqual(s.loadRoom('room-a', T0), next);
});

test('a room idle for 30 days is expired on load, and by the daily sweep', () => {
  const s = new Store(tempDir());
  s.saveRoom(record());
  assert.notEqual(s.loadRoom('room-a', T0 + ROOM_TTL_MS), null); // exactly 30 days: kept
  assert.equal(s.loadRoom('room-a', T0 + ROOM_TTL_MS + 1), null);
  assert.equal(s.loadRoom('room-a', T0), null); // deleted, not just hidden

  s.saveRoom(record({ id: 'old' }));
  s.saveRoom(record({ id: 'new', lastActive: T0 + DAY }));
  s.saveGames([{ roomId: 'old', game }]);
  assert.equal(s.expire(T0 + ROOM_TTL_MS + 1), 1);
  assert.equal(s.loadRoom('old', T0), null);
  assert.notEqual(s.loadRoom('new', T0 + DAY), null);
  assert.deepEqual(s.takeGames().games, []); // its saved game went with it
});

test('saved games are read back once, and rows from another version are skipped', () => {
  const dir = tempDir();
  const s = new Store(dir);
  s.saveGames([{ roomId: 'room-a', game }]);
  const raw = new DatabaseSync(join(dir, 'rooms.db'));
  raw.prepare('INSERT INTO games (room_id, v, data) VALUES (?, ?, ?)').run('room-b', GAME_ROW_VERSION + 1, '{}');
  raw.prepare('INSERT INTO games (room_id, v, data) VALUES (?, ?, ?)').run('room-c', GAME_ROW_VERSION, 'not json');
  raw.close();
  assert.deepEqual(s.takeGames(), { games: [{ roomId: 'room-a', game }], skipped: 2 });
  assert.deepEqual(s.takeGames(), { games: [], skipped: 0 });
});

test('the backup runs once per UTC day and keeps the newest 7', () => {
  const dir = tempDir();
  const s = new Store(dir);
  s.saveRoom(record());
  const first = s.backup(T0 + 3_600_000);
  assert.equal(first, join(dir, 'backup', 'rooms-20261217.db'));
  assert.equal(s.backup(T0 + 20 * 3_600_000), null); // same day
  for (let d = 1; d <= 9; d++) s.backup(T0 + d * DAY);
  const files = readdirSync(join(dir, 'backup')).sort();
  assert.equal(files.length, BACKUPS_KEPT);
  assert.equal(files[0], 'rooms-20261220.db'); // Dec 17–26 made, the oldest 3 gone
  assert.equal(files.at(-1), 'rooms-20261226.db');
  assert.equal(existsSync(join(dir, 'backup', 'rooms-20261226.db.tmp')), false);

  // A backup is a working copy of the database.
  const db = new DatabaseSync(join(dir, 'backup', 'rooms-20261226.db'));
  assert.equal(db.prepare('SELECT wins FROM members WHERE member_id = 1').get()?.wins, 3);
  db.close();
});
