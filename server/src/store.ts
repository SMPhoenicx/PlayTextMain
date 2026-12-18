// Room records in SQLite (`node:sqlite`, one file, WAL mode): members, crowns,
// house rules and each room's game counter, kept 30 days idle. Live games stay
// in memory and are written here only on a graceful shutdown (the `games`
// table), then read back and deleted at start.
//
// Tokens are stored (they identify returning members) but never logged.

import { DatabaseSync, type StatementSync } from 'node:sqlite';
import { existsSync, mkdirSync, readdirSync, renameSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { BACKUPS_KEPT, ROOM_TTL_MS } from './protocol.js';
import type { GameSnapshot, RoomRecord, RoomStore } from './room.js';

/** Bumped when `GameSnapshot` changes shape: a deploy skips older rows. */
export const GAME_ROW_VERSION = 1;

const BACKUP_FILE = /^rooms-\d{8}\.db$/;

export class Store implements RoomStore {
  private readonly db: DatabaseSync;
  private readonly backupDir: string;
  /** Set by `close`: the shutdown's saved games are the last word. */
  private closed = false;
  private readonly q: Record<
    | 'upsertRoom'
    | 'deleteMembers'
    | 'insertMember'
    | 'selectRoom'
    | 'selectMembers'
    | 'deleteRoom'
    | 'deleteRoomGame'
    | 'insertGame'
    | 'selectGames'
    | 'deleteGames'
    | 'expireMembers'
    | 'expireGames'
    | 'expireRooms',
    StatementSync
  >;

  /** Opens (or creates) `<dataDir>/rooms.db`; backups go to `<dataDir>/backup`. */
  constructor(dataDir: string) {
    mkdirSync(dataDir, { recursive: true });
    this.backupDir = join(dataDir, 'backup');
    this.db = new DatabaseSync(join(dataDir, 'rooms.db'));
    // WAL with NORMAL sync stays consistent after a crash and doesn't fsync each
    // commit, so a write per hello stays cheap. A power cut can lose the last
    // moments of writes, which only ever hold names and crowns.
    this.db.exec('PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL;');
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS rooms (
        id TEXT PRIMARY KEY,
        game TEXT NOT NULL,
        host_member INTEGER,
        next_member_id INTEGER NOT NULL,
        rules TEXT,
        last_game_id INTEGER NOT NULL,
        last_game_ended INTEGER NOT NULL,
        last_active INTEGER NOT NULL
      ) STRICT;
      CREATE INDEX IF NOT EXISTS rooms_last_active ON rooms (last_active);
      CREATE TABLE IF NOT EXISTS members (
        room_id TEXT NOT NULL,
        member_id INTEGER NOT NULL,
        token TEXT NOT NULL,
        name TEXT,
        wins INTEGER NOT NULL,
        joined_at INTEGER NOT NULL,
        PRIMARY KEY (room_id, member_id)
      ) STRICT;
      CREATE TABLE IF NOT EXISTS games (
        room_id TEXT PRIMARY KEY,
        v INTEGER NOT NULL,
        data TEXT NOT NULL
      ) STRICT;
    `);
    const p = (sql: string) => this.db.prepare(sql);
    this.q = {
      upsertRoom: p(`INSERT INTO rooms (id, game, host_member, next_member_id, rules, last_game_id, last_game_ended, last_active)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT (id) DO UPDATE SET game = excluded.game, host_member = excluded.host_member,
          next_member_id = excluded.next_member_id, rules = excluded.rules, last_game_id = excluded.last_game_id,
          last_game_ended = excluded.last_game_ended, last_active = excluded.last_active`),
      deleteMembers: p('DELETE FROM members WHERE room_id = ?'),
      insertMember: p('INSERT INTO members (room_id, member_id, token, name, wins, joined_at) VALUES (?, ?, ?, ?, ?, ?)'),
      selectRoom: p('SELECT * FROM rooms WHERE id = ?'),
      selectMembers: p('SELECT * FROM members WHERE room_id = ? ORDER BY member_id'),
      deleteRoom: p('DELETE FROM rooms WHERE id = ?'),
      deleteRoomGame: p('DELETE FROM games WHERE room_id = ?'),
      insertGame: p('INSERT OR REPLACE INTO games (room_id, v, data) VALUES (?, ?, ?)'),
      selectGames: p('SELECT * FROM games'),
      deleteGames: p('DELETE FROM games'),
      expireMembers: p('DELETE FROM members WHERE room_id IN (SELECT id FROM rooms WHERE last_active < ?)'),
      expireGames: p('DELETE FROM games WHERE room_id IN (SELECT id FROM rooms WHERE last_active < ?)'),
      expireRooms: p('DELETE FROM rooms WHERE last_active < ?'),
    };
  }

  /** Rewrites the room row and all its member rows: one path for every kind of change. */
  saveRoom(r: RoomRecord): void {
    // Room timers keep running in the moments between shutdown and exit; what
    // they change isn't kept, as the games were already written.
    if (this.closed) return;
    this.transaction(() => {
      this.q.upsertRoom.run(
        r.id,
        r.game,
        r.hostMember,
        r.nextMemberId,
        r.rules,
        r.lastGameId,
        r.lastGameEnded ? 1 : 0,
        r.lastActive,
      );
      this.q.deleteMembers.run(r.id);
      for (const m of r.members) this.q.insertMember.run(r.id, m.id, m.token, m.name, m.wins, m.joinedAt);
    });
  }

  /**
   * The stored room, or null when there's none or it's been idle past 30 days.
   * An expired room is deleted here, so its bubble opens fresh even before the
   * daily sweep reaches it.
   */
  loadRoom(id: string, now: number): RoomRecord | null {
    const row = this.q.selectRoom.get(id);
    if (!row) return null;
    if (Number(row.last_active) < now - ROOM_TTL_MS) {
      this.transaction(() => {
        this.q.deleteMembers.run(id);
        this.q.deleteRoomGame.run(id);
        this.q.deleteRoom.run(id);
      });
      return null;
    }
    return {
      id,
      game: String(row.game),
      hostMember: row.host_member === null ? null : Number(row.host_member),
      nextMemberId: Number(row.next_member_id),
      rules: row.rules === null ? null : String(row.rules),
      lastGameId: Number(row.last_game_id),
      lastGameEnded: row.last_game_ended === 1,
      lastActive: Number(row.last_active),
      members: this.q.selectMembers.all(id).map((m) => ({
        token: String(m.token),
        id: Number(m.member_id),
        name: m.name === null ? null : String(m.name),
        wins: Number(m.wins),
        joinedAt: Number(m.joined_at),
      })),
    };
  }

  /** On a graceful shutdown: every live game, to restore at the next start. */
  saveGames(games: { roomId: string; game: GameSnapshot }[]): void {
    this.transaction(() => {
      for (const g of games) this.q.insertGame.run(g.roomId, GAME_ROW_VERSION, JSON.stringify(g.game));
    });
  }

  /**
   * Reads and deletes every saved game. Rows from another version, or that
   * don't parse, are skipped and counted: their rooms' records say the game
   * never ended, so the phones' logs can still recover them.
   */
  takeGames(): { games: { roomId: string; game: GameSnapshot }[]; skipped: number } {
    const games: { roomId: string; game: GameSnapshot }[] = [];
    let skipped = 0;
    this.transaction(() => {
      for (const row of this.q.selectGames.all()) {
        if (row.v !== GAME_ROW_VERSION) {
          skipped++;
          continue;
        }
        try {
          games.push({ roomId: String(row.room_id), game: JSON.parse(String(row.data)) as GameSnapshot });
        } catch {
          skipped++; // counted and reported by the caller
        }
      }
      this.q.deleteGames.run();
    });
    return { games, skipped };
  }

  /** The daily sweep: deletes rooms idle past 30 days. Returns how many. */
  expire(now: number): number {
    const before = now - ROOM_TTL_MS;
    let n = 0;
    this.transaction(() => {
      this.q.expireMembers.run(before);
      this.q.expireGames.run(before);
      n = Number(this.q.expireRooms.run(before).changes);
    });
    return n;
  }

  /**
   * Copies the database to `backup/rooms-YYYYMMDD.db` (UTC) unless today's
   * copy exists, then keeps only the newest 7. Called hourly, so a deploy
   * restarting the process never skips a day. Returns the new file, or null.
   */
  backup(now: number): string | null {
    mkdirSync(this.backupDir, { recursive: true });
    const day = new Date(now).toISOString().slice(0, 10).replaceAll('-', '');
    const file = join(this.backupDir, `rooms-${day}.db`);
    if (existsSync(file)) return null;
    // Into a temp name first: VACUUM INTO refuses an existing file, so a copy
    // cut short by a crash must not block the day's backup.
    const tmp = `${file}.tmp`;
    for (const f of readdirSync(this.backupDir)) if (f.endsWith('.db.tmp')) rmSync(join(this.backupDir, f));
    this.db.prepare('VACUUM INTO ?').run(tmp);
    renameSync(tmp, file);
    const old = readdirSync(this.backupDir)
      .filter((f) => BACKUP_FILE.test(f))
      .sort()
      .slice(0, -BACKUPS_KEPT);
    for (const f of old) rmSync(join(this.backupDir, f));
    return file;
  }

  close(): void {
    this.closed = true;
    this.db.close();
  }

  private transaction(fn: () => void): void {
    this.db.exec('BEGIN');
    try {
      fn();
      this.db.exec('COMMIT');
    } catch (e) {
      this.db.exec('ROLLBACK');
      throw e;
    }
  }
}
