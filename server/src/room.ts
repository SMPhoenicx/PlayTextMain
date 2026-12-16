// One live room: members, host, crowns and the current (ephemeral) game.
// The room orders and relays moves and runs the turn timer. It knows no game
// rules: the mover's phone says whose turn is next, and after a move the
// server writes itself (`!skip`), the first ack from a player's phone does.

import { randomBytes, randomInt } from 'node:crypto';
import {
  ABANDON_MS,
  ACK_TIMEOUT_MS,
  MIN_PLAYERS,
  PROTOCOL_VERSION,
  TURN_MS,
  seatLimit,
  type Hello,
  type Inbound,
} from './protocol.js';

export interface Conn {
  send(frame: object): void;
  close(code: number, reason: string): void;
}

export interface Timers {
  set(fn: () => void, ms: number): unknown;
  clear(handle: unknown): void;
  now(): number;
}

export const realTimers: Timers = {
  set: (fn, ms) => setTimeout(fn, ms),
  clear: (h) => clearTimeout(h as ReturnType<typeof setTimeout>),
  now: () => Date.now(),
};

/** WebSocket close codes the app can tell apart. */
export const CloseCode = {
  upgrade: 4001,
  badGame: 4002,
  full: 4003,
  replaced: 4004,
} as const;

export interface Member {
  token: string;
  name: string | null;
  color: string | null;
  rv: number;
  joinOrder: number;
  wins: number;
  conn: Conn | null;
}

type Result = { next: number; winner?: number };

interface Game {
  id: number;
  /** A UInt64 as a decimal string: JSON numbers can't hold 64 bits. */
  seed: string;
  seats: string[];
  rv: number;
  /** `by` is the mover's seat, or null for a server-written move. */
  moves: { by: number | null; move: string }[];
  turn: { seat: number; deadline: number } | null;
  /** Set after a server-written move until the next player move. */
  pendingAck: { seq: number; result: Result | null } | null;
}

export type EndReason = 'won' | 'vote' | 'short' | 'abandoned' | 'desync' | 'full';

export interface RoomSnapshot {
  id: string;
  game: string;
  nextJoin: number;
  gameCounter: number;
  members: Omit<Member, 'conn'>[];
  current:
    | (Omit<Game, 'turn'> & { turn: { seat: number; inMs: number } | null })
    | null;
}

export class Room {
  readonly members = new Map<string, Member>();
  lastActive: number;
  private nextJoin = 0;
  private gameCounter = 0;
  private current: Game | null = null;
  private turnTimer: unknown = null;
  private abandonTimer: unknown = null;

  constructor(
    readonly id: string,
    readonly game: string,
    private readonly timers: Timers = realTimers,
  ) {
    this.lastActive = timers.now();
  }

  get hasGame(): boolean {
    return this.current !== null;
  }

  get connectedCount(): number {
    let n = 0;
    for (const m of this.members.values()) if (m.conn) n++;
    return n;
  }

  /** Host: the earliest-joined member who's present. */
  get host(): string | null {
    let best: Member | null = null;
    for (const m of this.members.values()) {
      if (m.conn && (!best || m.joinOrder < best.joinOrder)) best = m;
    }
    return best?.token ?? null;
  }

  // MARK: connections

  /** Returns the member, or null when the connection was refused (and closed). */
  hello(conn: Conn, f: Hello): Member | null {
    this.lastActive = this.timers.now();
    if (f.pv !== PROTOCOL_VERSION) {
      conn.send({ t: 'error', code: 'upgrade' });
      conn.close(CloseCode.upgrade, 'upgrade');
      return null;
    }
    if (f.g !== this.game) {
      conn.send({ t: 'error', code: 'bad' });
      conn.close(CloseCode.badGame, 'game');
      return null;
    }
    let m = this.members.get(f.token);
    if (!m) {
      const cap = seatLimit(this.game);
      if (this.members.size >= cap) {
        // A full room gets a one-shot status and no lasting connection.
        conn.send({
          t: 'full',
          inGame: this.current !== null,
          cap,
          members: this.sortedMembers().map((x) => ({ name: x.name, wins: x.wins })),
        });
        conn.close(CloseCode.full, 'full');
        return null;
      }
      m = { token: f.token, name: null, color: null, rv: f.rv, joinOrder: this.nextJoin++, wins: 0, conn: null };
      this.members.set(f.token, m);
    } else if (m.conn && m.conn !== conn) {
      m.conn.close(CloseCode.replaced, 'replaced');
    }
    m.conn = conn;
    m.rv = f.rv;
    if (f.name !== undefined) m.name = f.name;
    if (f.color !== undefined) m.color = f.color;

    const g = this.current;
    if (g && g.seats.includes(m.token)) {
      this.cancelAbandon();
      if (this.awaitingAck() !== null && this.turnTimer === null) this.armAckTimeout();
    }
    this.broadcastRoom();
    if (g) {
      const from = f.gameId === g.id ? Math.min(Math.max(f.gameSeq ?? 0, 0), g.moves.length) : 0;
      conn.send(this.gameFrame(from));
    }
    return m;
  }

  disconnect(conn: Conn): void {
    this.lastActive = this.timers.now();
    for (const m of this.members.values()) {
      if (m.conn === conn) {
        m.conn = null;
        this.broadcastRoom();
        this.maybeAbandon();
        return;
      }
    }
  }

  handle(m: Member, f: Inbound): void {
    this.lastActive = this.timers.now();
    switch (f.t) {
      case 'hello':
        return; // only the first hello counts
      case 'start':
        return this.start(m);
      case 'move':
        return this.move(m, f);
      case 'ack':
        return this.ack(m, f);
      case 'desync':
        return this.desync(m, f);
    }
  }

  // MARK: game flow

  private start(m: Member): void {
    if (this.current) return this.sendTo(m, { t: 'error', code: 'bad' });
    if (this.host !== m.token) return this.sendTo(m, { t: 'error', code: 'bad' });
    const present = this.sortedMembers().filter((x) => x.conn);
    const rv = Math.max(...present.map((x) => x.rv));
    // An older engine would replay differently: it waits out this game.
    for (const x of present) if (x.rv < rv) this.sendTo(x, { t: 'error', code: 'upgrade' });
    const players = present.filter((x) => x.rv === rv).map((x) => x.token);
    if (players.length < MIN_PLAYERS) return this.sendTo(m, { t: 'error', code: 'bad' });

    this.current = {
      id: ++this.gameCounter,
      seed: randomBytes(8).readBigUInt64BE().toString(),
      seats: shuffled(players),
      rv,
      moves: [],
      turn: null,
      pendingAck: null,
    };
    this.setTurn(0, TURN_MS);
    this.broadcast(this.gameFrame(0));
    this.broadcastRoom();
  }

  private move(m: Member, f: Extract<Inbound, { t: 'move' }>): void {
    const g = this.current;
    if (!g) return this.sendTo(m, { t: 'error', code: 'bad' });
    const seat = g.seats.indexOf(m.token);
    const n = g.seats.length;
    if (
      f.gameId !== g.id ||
      seat < 0 ||
      !g.turn ||
      g.turn.seat !== seat ||
      g.pendingAck?.result === null ||
      f.expectSeq !== g.moves.length + 1
    ) {
      return this.sendTo(m, { t: 'conflict', gameId: g.id, seq: g.moves.length });
    }
    if (!inRange(f.next, n) || (f.winner !== undefined && !inRange(f.winner, n))) {
      return this.sendTo(m, { t: 'error', code: 'bad' });
    }
    g.moves.push({ by: seat, move: f.move });
    g.pendingAck = null;
    const seq = g.moves.length;
    if (f.winner !== undefined) {
      this.clearTurn();
      this.broadcast({ t: 'moved', gameId: g.id, seq, by: seat, move: f.move, turn: null });
      return this.finish('won', f.winner);
    }
    this.setTurn(f.next, TURN_MS);
    this.broadcast({ t: 'moved', gameId: g.id, seq, by: seat, move: f.move, turn: this.turnOut() });
  }

  /** The turn timer ran out: write `!skip` and wait for the phones to say who's next. */
  private onDeadline(): void {
    const g = this.current;
    if (!g) return;
    g.turn = null;
    g.moves.push({ by: null, move: '!skip' });
    const seq = g.moves.length;
    g.pendingAck = { seq, result: null };
    this.broadcast({ t: 'moved', gameId: g.id, seq, by: null, move: '!skip', turn: null });
    this.armAckTimeout();
  }

  /**
   * Connected players' phones ack within moments; none acking means a broken
   * room. With nobody seated connected, the 2-minute abandonment rule decides
   * instead, and a player who reconnects acks from the `game` frame.
   */
  private armAckTimeout(): void {
    if (this.turnTimer !== null) this.timers.clear(this.turnTimer);
    this.turnTimer = this.timers.set(() => {
      this.turnTimer = null;
      if (this.anySeatedConnected()) this.finish('abandoned');
    }, ACK_TIMEOUT_MS);
  }

  private awaitingAck(): number | null {
    const p = this.current?.pendingAck;
    return p && p.result === null ? p.seq : null;
  }

  private anySeatedConnected(): boolean {
    return this.current?.seats.some((t) => this.members.get(t)?.conn) ?? false;
  }

  private ack(m: Member, f: Extract<Inbound, { t: 'ack' }>): void {
    const g = this.current;
    if (!g || f.gameId !== g.id || !g.pendingAck || f.seq !== g.pendingAck.seq) return; // stale
    if (!g.seats.includes(m.token)) return; // spectators replay but don't decide
    const n = g.seats.length;
    if (!inRange(f.next, n) || (f.winner !== undefined && !inRange(f.winner, n))) return;
    const prior = g.pendingAck.result;
    if (prior === null) {
      g.pendingAck.result = f.winner === undefined ? { next: f.next } : { next: f.next, winner: f.winner };
      if (f.winner !== undefined) {
        this.clearTurn();
        return this.finish('won', f.winner);
      }
      this.setTurn(f.next, TURN_MS);
      this.broadcast({ t: 'turn', gameId: g.id, ...this.turnOut()! });
    } else if (prior.next !== f.next || prior.winner !== f.winner) {
      this.finish('desync');
    }
  }

  private desync(m: Member, f: Extract<Inbound, { t: 'desync' }>): void {
    const g = this.current;
    if (g && f.gameId === g.id && g.seats.includes(m.token)) this.finish('desync');
  }

  private finish(reason: EndReason, winner?: number): void {
    const g = this.current;
    if (!g) return;
    this.clearTurn();
    this.cancelAbandon();
    if (reason === 'won' && winner !== undefined) {
      const token = g.seats[winner];
      const w = token ? this.members.get(token) : undefined;
      if (w) w.wins++;
    }
    this.current = null;
    this.broadcast(
      reason === 'won' && winner !== undefined
        ? { t: 'ended', gameId: g.id, reason, winner }
        : { t: 'ended', gameId: g.id, reason },
    );
    this.broadcastRoom();
  }

  // MARK: timers

  private setTurn(seat: number, ms: number): void {
    const g = this.current;
    if (!g) return;
    this.clearTurn();
    g.turn = { seat, deadline: this.timers.now() + ms };
    this.turnTimer = this.timers.set(() => this.onDeadline(), ms);
  }

  private clearTurn(): void {
    if (this.turnTimer !== null) this.timers.clear(this.turnTimer);
    this.turnTimer = null;
    if (this.current) this.current.turn = null;
  }

  /** Durations, never clock times: phones count down from when a frame arrives. */
  private turnOut(): { seat: number; inMs: number } | null {
    const t = this.current?.turn;
    return t ? { seat: t.seat, inMs: Math.max(0, t.deadline - this.timers.now()) } : null;
  }

  private maybeAbandon(): void {
    const g = this.current;
    if (!g || this.abandonTimer !== null) return;
    if (!this.anySeatedConnected()) this.abandonTimer = this.timers.set(() => this.finish('abandoned'), ABANDON_MS);
  }

  private cancelAbandon(): void {
    if (this.abandonTimer !== null) this.timers.clear(this.abandonTimer);
    this.abandonTimer = null;
  }

  // MARK: frames

  private gameFrame(from: number): object {
    const g = this.current!;
    return {
      t: 'game',
      gameId: g.id,
      seed: g.seed,
      seats: g.seats,
      rv: g.rv,
      seq: g.moves.length,
      from,
      moves: g.moves.slice(from).map((x) => x.move),
      turn: this.turnOut(),
      /** The seq of a server-written move still waiting for its first ack, or null. */
      awaitingAck: this.awaitingAck(),
    };
  }

  private broadcastRoom(): void {
    this.broadcast({
      t: 'room',
      members: this.sortedMembers().map((m) => ({
        token: m.token,
        name: m.name,
        color: m.color,
        wins: m.wins,
        present: m.conn !== null,
      })),
      host: this.host,
      inGame: this.current !== null,
    });
  }

  private sortedMembers(): Member[] {
    return [...this.members.values()].sort((a, b) => a.joinOrder - b.joinOrder);
  }

  private broadcast(frame: object): void {
    for (const m of this.members.values()) m.conn?.send(frame);
  }

  private sendTo(m: Member, frame: object): void {
    m.conn?.send(frame);
  }

  // MARK: restart

  snapshot(): RoomSnapshot {
    const g = this.current;
    return {
      id: this.id,
      game: this.game,
      nextJoin: this.nextJoin,
      gameCounter: this.gameCounter,
      members: this.sortedMembers().map(({ conn: _conn, ...rest }) => rest),
      current: g ? { ...g, turn: this.turnOut() } : null,
    };
  }

  static restore(s: RoomSnapshot, timers: Timers = realTimers): Room {
    const r = new Room(s.id, s.game, timers);
    r.nextJoin = s.nextJoin;
    r.gameCounter = s.gameCounter;
    for (const m of s.members) r.members.set(m.token, { ...m, conn: null });
    if (s.current) {
      const { turn, ...rest } = s.current;
      r.current = { ...rest, turn: null };
      if (turn) r.setTurn(turn.seat, turn.inMs);
      // A pending ack is re-armed when the first seated player reconnects.
      r.maybeAbandon(); // nobody is connected yet; phones reconnect within seconds
    }
    return r;
  }
}

function inRange(v: number, n: number): boolean {
  return v >= 0 && v < n;
}

/** Fisher–Yates with the system CSPRNG. Seat order only needs to be fair, not reproducible. */
function shuffled<T>(xs: T[]): T[] {
  const a = [...xs];
  for (let i = a.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [a[i], a[j]] = [a[j]!, a[i]!];
  }
  return a;
}
