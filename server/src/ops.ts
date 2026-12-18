// Operations: JSON event logs, global limits and the deal counter for /health.
// Kept out of server.ts, which starts listening when imported, so it can be tested.

/** Rooms held in memory at once; a hello that would open one more is refused. */
export const MAX_ROOMS = 50_000;
/** Open WebSockets at once; one more is closed right after its upgrade. */
export const MAX_SOCKETS = 20_000;
/** First hellos per client IP per minute (an IP's window starts at its first hello). */
export const HELLOS_PER_IP_PER_MIN = 120;
const WINDOW_MS = 60_000;

/**
 * One JSON line to stdout, which journald keeps. Callers never pass tokens or
 * names; rooms go through `roomTag`.
 */
export function logEvent(event: string, fields: Record<string, unknown> = {}): void {
  console.log(JSON.stringify({ event, ...fields }));
}

/**
 * Enough of a room id to follow one room through the log. The whole id is the
 * invite itself: anyone holding it can join the room.
 */
export function roomTag(id: string): string {
  return id.slice(0, 8);
}

const limitLogged = new Map<string, number>();
/**
 * `{event: "limit", kind}`, at most once a minute per kind: at a cap, every
 * retry is refused, and a line each would push journald into dropping the
 * events that matter then.
 */
export function logLimit(kind: 'rooms' | 'sockets' | 'hellos', now: number): void {
  const last = limitLogged.get(kind);
  if (last !== undefined && now - last < WINDOW_MS) return;
  limitLogged.set(kind, now);
  logEvent('limit', { kind });
}

export function socketsFull(open: number): boolean {
  return open >= MAX_SOCKETS;
}

const LOOPBACK = new Set(['127.0.0.1', '::ffff:127.0.0.1', '::1']);

/**
 * The client's IP. Caddy, on the same box, sets `X-Forwarded-For`; anyone else
 * could forge it, so it's trusted only from loopback. Its last entry is the one
 * the nearest proxy (Caddy) wrote.
 */
export function clientIp(remoteAddress: string | undefined, xff: string | string[] | undefined): string {
  const peer = remoteAddress ?? 'unknown';
  if (!LOOPBACK.has(peer) || xff === undefined) return peer;
  const header = Array.isArray(xff) ? xff.join(',') : xff;
  const last = header.split(',').pop()?.trim();
  return last ? last : peer;
}

/** `LIMIT_EXEMPT_IPS`: comma-separated IPs the hello limit skips (load tests). */
export function parseExempt(value: string | undefined): Set<string> {
  return new Set((value ?? '').split(',').map((s) => s.trim()).filter((s) => s.length > 0));
}

/** First hellos per IP, in fixed one-minute windows. */
export class HelloLimiter {
  private readonly windows = new Map<string, { start: number; count: number }>();

  constructor(
    private readonly now: () => number = Date.now,
    private readonly exempt: Set<string> = new Set(),
  ) {}

  /** False past the limit; refusals are logged without the IP. */
  allow(ip: string): boolean {
    if (this.exempt.has(ip)) return true;
    const now = this.now();
    let w = this.windows.get(ip);
    if (!w || now - w.start >= WINDOW_MS) {
      w = { start: now, count: 0 };
      this.windows.set(ip, w);
    }
    w.count++;
    if (w.count <= HELLOS_PER_IP_PER_MIN) return true;
    logLimit('hellos', now);
    return false;
  }

  /** Drops finished windows, so the map holds only the last minute's IPs. */
  prune(): void {
    const now = this.now();
    for (const [ip, w] of this.windows) if (now - w.start >= WINDOW_MS) this.windows.delete(ip);
  }

  get size(): number {
    return this.windows.size;
  }
}

/** Deals in the last hour, in one-minute buckets, so memory stays fixed. */
export class DealCounter {
  private readonly buckets = new Array<{ minute: number; count: number }>(60).fill({ minute: -1, count: 0 });

  record(now: number): void {
    const minute = Math.floor(now / 60_000);
    const i = minute % 60;
    const b = this.buckets[i]!;
    this.buckets[i] = b.minute === minute ? { minute, count: b.count + 1 } : { minute, count: 1 };
  }

  /** Deals in the current minute and the 59 before it. */
  lastHour(now: number): number {
    const minute = Math.floor(now / 60_000);
    let n = 0;
    for (const b of this.buckets) if (b.minute > minute - 60 && b.minute <= minute) n += b.count;
    return n;
  }
}

/** Every room's deals, for /health. */
export const deals = new DealCounter();
