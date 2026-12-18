// Wire protocol v1 for PlayText live rooms (docs/LIVE_GAMES_PLAN.md, "Protocol").
// The server never parses a game move. It only checks shapes and sizes here.

export const PROTOCOL_VERSION = 1;

/** Client → server frames are capped; server → client frames are not. */
export const MAX_INBOUND_BYTES = 1024;
/** The one exception: a `log` the server asked for after a crash (a 16 KB log plus fields). */
export const MAX_LOG_BYTES = 20_480;
/** A parse bound on a log's length only: the room enforces each game's own cap. */
const MAX_LOG_MOVES = 2_048;
/** A parse bound only: the room enforces each game's own `maxMoveLength`. */
export const MAX_MOVE_LENGTH = 64;
export const NAME_MAX = 24;

export const TURN_MS = 40_000;
/** How long the server waits for the first ack after a server-written move. */
export const ACK_TIMEOUT_MS = 5_000;
/** A game with no seated player connected is discarded after this long. */
export const ABANDON_MS = 120_000;
export const MIN_PLAYERS = 2;
/** The waiting room's countdown, once every present member is ready. */
export const COUNTDOWN_MS = 3_000;
/** A member disconnected this long outside a game is removed from the room. */
export const IDLE_MEMBER_MS = 600_000;
/** House rules: a `GameConfig` string the server stores and relays but never parses. */
export const RULES_MAX = 64;
const RULES = new RegExp(`^[a-z0-9=;]{1,${RULES_MAX}}$`);

/** After this many `!skip`s in a row, the seat's turns skip at once until its player is back. */
export const INSTANT_AFTER_SKIPS = 2;
/** After this many `!skip`s in a row, the seat's next deadline writes `!leave:<seat>`. */
export const LEAVE_AFTER_SKIPS = 5;

/** Emote and quick-chat sets on the phone: ids 0 to 7. The server only checks the range. */
export const CHAT_IDS = 8;
/** One emote or quick phrase per member per this long; faster ones are dropped silently. */
export const CHAT_COOLDOWN_MS = 2_000;

/** A room record idle this long is deleted; its bubble then opens a fresh room. */
export const ROOM_TTL_MS = 30 * 24 * 60 * 60_000;
/** How long the server waits for a `log` after `needLog` before asking the next player. */
export const LOG_WAIT_MS = 10_000;
/** Daily backups of the room database kept on disk. */
export const BACKUPS_KEPT = 7;

export interface GameInfo {
  /** Room size, counting every member (spectators too). */
  seatLimit: number;
  /** The engine's longest move, reserved `!leave:<seat>` included. */
  maxMoveLength: number;
  /**
   * The rules versions this server accepts. A new `rv` needs a deploy with a
   * higher `maxRv` before the app that sends it; `minRv` retires old engines.
   */
  minRv: number;
  maxRv: number;
}

/**
 * Per-game tables. A `Map`, so only own keys match: a plain object would hand
 * `g: "__proto__"` its prototype and leave the room with no member limit.
 */
const GAMES = new Map<string, GameInfo>([['e8s', { seatLimit: 6, maxMoveLength: 8, minRv: 1, maxRv: 1 }]]);

export function gameInfo(game: string): GameInfo | undefined {
  return GAMES.get(game);
}

/** A game's log budget: 16 KB less 1 KB for the seed, seats and other fields. */
export const LOG_BUDGET = 15_360;
/** The move cap: each move plus its separator fits the budget (`e8s`: 1,706). */
export function maxMoves(info: GameInfo): number {
  return Math.floor(LOG_BUDGET / (info.maxMoveLength + 1));
}

export type Hello = {
  t: 'hello';
  pv: number;
  g: string;
  rv: number;
  token: string;
  /** Trimmed, 1–24 characters; omitted means "Player N". */
  name?: string;
  gameId?: number;
  gameSeq?: number;
};

export type Inbound =
  | Hello
  | { t: 'ready'; on: boolean }
  | { t: 'start' }
  | { t: 'rules'; c: string | null }
  | { t: 'leaveRoom' }
  | { t: 'leaveGame' }
  | { t: 'here' }
  | { t: 'vote'; end: boolean }
  | { t: 'move'; gameId: number; expectSeq: number; move: string; next: number; winner?: number }
  | { t: 'ack'; gameId: number; seq: number; next: number; winner?: number }
  | { t: 'desync'; gameId: number; seq: number }
  | { t: 'emote' | 'quick'; id: number }
  | Log;

/** A phone's copy of a game the server lost in a crash (`needLog`). */
export type Log = {
  t: 'log';
  gameId: number;
  /** A UInt64 as a decimal string, as in `game`. */
  seed: string;
  seats: number[];
  rv: number;
  c: string | null;
  moves: string[];
  next: number;
  winner?: number;
};

const UINT64_MAX = 0xffff_ffff_ffff_ffffn;
const isSeed = (v: unknown): v is string => typeof v === 'string' && /^\d{1,20}$/.test(v) && BigInt(v) <= UINT64_MAX;

const isInt = (v: unknown): v is number => typeof v === 'number' && Number.isInteger(v);
const isStr = (v: unknown, max: number): v is string =>
  typeof v === 'string' && v.length > 0 && v.length <= max;
const optInt = (v: unknown): boolean => v === undefined || isInt(v);

const graphemes = new Intl.Segmenter('en', { granularity: 'grapheme' });
/**
 * Characters as the phone counts them (Swift's `Character` is a grapheme
 * cluster), so a name the phone allows is never refused for its UTF-16 length.
 */
export function characterCount(s: string): number {
  let n = 0;
  for (const _ of graphemes.segment(s)) n++;
  return n;
}

/** Swift's `.whitespacesAndNewlines` also trims U+0085, which JS `trim()` keeps. */
const EDGE_SPACE = /^[\s\u0085]+|[\s\u0085]+$/g;

/**
 * Undefined for no name, null for a malformed one. Blank or over the limit
 * shows "Player N" rather than refusing the hello: the phone enforces the
 * limit, and a disagreement over a character count mustn't lock it out.
 */
function parseName(v: unknown): string | undefined | null {
  if (v === undefined) return undefined;
  if (typeof v !== 'string') return null;
  const name = v.replace(EDGE_SPACE, '');
  if (name.length === 0 || characterCount(name) > NAME_MAX) return undefined;
  return name;
}

/**
 * Parses and shape-checks one client frame. Anything malformed is null, and so
 * is anything over 1 KB, except a `log` when `logAllowed` (the server asked
 * this socket's member for one), up to 20 KB.
 */
export function parseInbound(raw: string, logAllowed = false): Inbound | null {
  const bytes = Buffer.byteLength(raw, 'utf8');
  if (bytes > MAX_LOG_BYTES || (bytes > MAX_INBOUND_BYTES && !logAllowed)) return null;
  const f = parseFrame(raw);
  if (f && bytes > MAX_INBOUND_BYTES && f.t !== 'log') return null;
  return f;
}

function parseFrame(raw: string): Inbound | null {
  let o: unknown;
  try {
    o = JSON.parse(raw);
  } catch {
    return null;
  }
  if (typeof o !== 'object' || o === null || Array.isArray(o)) return null;
  const f = o as Record<string, unknown>;
  switch (f.t) {
    case 'hello': {
      if (!isInt(f.pv) || !isStr(f.g, 16) || !isInt(f.rv) || !isStr(f.token, 64)) return null;
      const name = parseName(f.name);
      if (name === null) return null;
      if (!optInt(f.gameId) || !optInt(f.gameSeq)) return null;
      const h: Hello = { t: 'hello', pv: f.pv, g: f.g, rv: f.rv, token: f.token };
      if (name !== undefined) h.name = name;
      if (f.gameId !== undefined) h.gameId = f.gameId as number;
      if (f.gameSeq !== undefined) h.gameSeq = f.gameSeq as number;
      return h;
    }
    case 'ready':
      if (typeof f.on !== 'boolean') return null;
      return { t: 'ready', on: f.on };
    case 'start':
      return { t: 'start' };
    case 'rules':
      if (f.c !== null && !(typeof f.c === 'string' && RULES.test(f.c))) return null;
      return { t: 'rules', c: f.c };
    case 'leaveRoom':
      return { t: 'leaveRoom' };
    case 'leaveGame':
      return { t: 'leaveGame' };
    case 'here':
      return { t: 'here' };
    case 'vote':
      if (typeof f.end !== 'boolean') return null;
      return { t: 'vote', end: f.end };
    case 'move': {
      if (!isInt(f.gameId) || !isInt(f.expectSeq) || !isStr(f.move, MAX_MOVE_LENGTH) || !isInt(f.next)) return null;
      if (f.move.startsWith('!')) return null; // reserved for server-written moves
      if (!optInt(f.winner)) return null;
      const m: Inbound = { t: 'move', gameId: f.gameId, expectSeq: f.expectSeq, move: f.move, next: f.next };
      if (f.winner !== undefined) m.winner = f.winner as number;
      return m;
    }
    case 'ack': {
      if (!isInt(f.gameId) || !isInt(f.seq) || !isInt(f.next) || !optInt(f.winner)) return null;
      const a: Inbound = { t: 'ack', gameId: f.gameId, seq: f.seq, next: f.next };
      if (f.winner !== undefined) a.winner = f.winner as number;
      return a;
    }
    case 'desync':
      if (!isInt(f.gameId) || !isInt(f.seq)) return null;
      return { t: 'desync', gameId: f.gameId, seq: f.seq };
    case 'emote':
    case 'quick':
      if (!isInt(f.id) || f.id < 0 || f.id >= CHAT_IDS) return null;
      return { t: f.t, id: f.id };
    case 'log': {
      if (!isInt(f.gameId) || !isSeed(f.seed) || !isInt(f.rv) || !isInt(f.next) || !optInt(f.winner)) return null;
      if (!Array.isArray(f.seats) || f.seats.length > 16 || !f.seats.every(isInt)) return null;
      if (f.c !== null && !(typeof f.c === 'string' && RULES.test(f.c))) return null;
      if (!Array.isArray(f.moves) || f.moves.length > MAX_LOG_MOVES) return null;
      if (!f.moves.every((x) => isStr(x, MAX_MOVE_LENGTH))) return null;
      const l: Log = {
        t: 'log',
        gameId: f.gameId,
        seed: f.seed,
        seats: f.seats as number[],
        rv: f.rv,
        c: f.c,
        moves: f.moves as string[],
        next: f.next,
      };
      if (f.winner !== undefined) l.winner = f.winner as number;
      return l;
    }
    default:
      return null;
  }
}
