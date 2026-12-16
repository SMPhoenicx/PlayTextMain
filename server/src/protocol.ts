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
  name?: string;
  color?: string;
  gameId?: number;
  gameSeq?: number;
};

export type Inbound =
  | Hello
  | { t: 'start' }
  | { t: 'move'; gameId: number; expectSeq: number; move: string; next: number; winner?: number }
  | { t: 'ack'; gameId: number; seq: number; next: number; winner?: number }
  | { t: 'desync'; gameId: number; seq: number };

const isInt = (v: unknown): v is number => typeof v === 'number' && Number.isInteger(v);
const isStr = (v: unknown, max: number): v is string =>
  typeof v === 'string' && v.length > 0 && v.length <= max;
const optInt = (v: unknown): boolean => v === undefined || isInt(v);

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
      if (f.name !== undefined && !isStr(f.name, NAME_MAX)) return null;
      if (f.color !== undefined && !isStr(f.color, 16)) return null;
      if (!optInt(f.gameId) || !optInt(f.gameSeq)) return null;
      const h: Hello = { t: 'hello', pv: f.pv, g: f.g, rv: f.rv, token: f.token };
      if (f.name !== undefined) h.name = f.name as string;
      if (f.color !== undefined) h.color = f.color as string;
      if (f.gameId !== undefined) h.gameId = f.gameId as number;
      if (f.gameSeq !== undefined) h.gameSeq = f.gameSeq as number;
      return h;
    }
    case 'start':
      return { t: 'start' };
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
