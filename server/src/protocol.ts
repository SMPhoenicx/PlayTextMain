// Wire protocol v1 for PlayText live rooms (docs/LIVE_GAMES_PLAN.md, "Protocol").
// The server never parses a game move. It only checks shapes and sizes here.

export const PROTOCOL_VERSION = 1;

/** Client → server frames are capped; server → client frames are not. */
export const MAX_INBOUND_BYTES = 1024;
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

/** Room size = the game's seat limit, counting every member (spectators too). */
const SEAT_LIMITS: Record<string, number> = { c8x: 6 };
export const DEFAULT_SEAT_LIMIT = 6;
export function seatLimit(game: string): number {
  return SEAT_LIMITS[game] ?? DEFAULT_SEAT_LIMIT;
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
  | { t: 'move'; gameId: number; expectSeq: number; move: string; next: number; winner?: number }
  | { t: 'ack'; gameId: number; seq: number; next: number; winner?: number }
  | { t: 'desync'; gameId: number; seq: number };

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

/** Parses and shape-checks one client frame. Anything malformed is null. */
export function parseInbound(raw: string): Inbound | null {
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
    default:
      return null;
  }
}
