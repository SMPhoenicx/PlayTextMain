// One live room: members, host, crowns, the waiting room and the current
// (ephemeral) game. The room orders and relays moves and runs the turn timer.
// It knows no game rules: the mover's phone says whose turn is next, and after
// a move the server writes itself (`!skip`), the first ack from a player's
// phone does.
//
// Tokens identify returning members and never leave the server: every frame
// names members by their per-room member id.

import { randomBytes, randomInt } from 'node:crypto';
import {
  ABANDON_MS,
  ACK_TIMEOUT_MS,
  COUNTDOWN_MS,
  IDLE_MEMBER_MS,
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
  /** The member left the room on purpose. */
  left: 1000,
  upgrade: 4001,
  badGame: 4002,
  full: 4003,
  replaced: 4004,
} as const;

export interface Member {
  token: string;
  /** Per room, from 1, in join order, never reused. */
  id: number;
  /** Null shows as "Player N". */
  name: string | null;
  rv: number;
  wins: number;
  /** Cleared at each deal. Kept across a disconnect; only present members count. */
  ready: boolean;
  conn: Conn | null;
}

type Result = { next: number; winner?: number };

interface Game {
  id: number;
  /** A UInt64 as a decimal string: JSON numbers can't hold 64 bits. */
  seed: string;
  /** Member ids in seat order. */
  seats: number[];
  rv: number;
  /** The house rules at the deal. */
  c: string | null;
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
  nextMemberId: number;
  gameCounter: number;
  rules: string | null;
  members: Omit<Member, 'conn'>[];
  current:
    | (Omit<Game, 'turn'> & { turn: { seat: number; inMs: number } | null })
    | null;
}

export class Room {
  /** Keyed by token, which stays on the server. */
  readonly members = new Map<string, Member>();
  lastActive: number;
  private nextMemberId = 1;
  private gameCounter = 0;
  private rules: string | null = null;
  private current: Game | null = null;
  private turnTimer: unknown = null;
  private abandonTimer: unknown = null;
  private countdown: { timer: unknown; deadline: number } | null = null;
  /** Idle-removal timers by token, for disconnected members. */
  private readonly idleTimers = new Map<string, unknown>();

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

  /**
   * Host: the room's first member, or while they're away the earliest-joined
   * member who's present. Ids grow in join order, so that's the lowest present id.
   */
  get host(): number | null {
    let best: Member | null = null;
    for (const m of this.members.values()) {
      if (m.conn && (!best || m.id < best.id)) best = m;
    }
    return best?.id ?? null;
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
          members: this.sortedMembers().map((x) => ({ name: displayName(x), wins: x.wins })),
        });
        conn.close(CloseCode.full, 'full');
        return null;
      }
      m = { token: f.token, id: this.nextMemberId++, name: null, rv: f.rv, wins: 0, ready: false, conn: null };
      this.members.set(f.token, m);
    } else if (m.conn && m.conn !== conn) {
      m.conn.close(CloseCode.replaced, 'replaced');
    }
    m.conn = conn;
    m.rv = f.rv;
    // Every hello sets the name, so one cleared on the phone shows "Player N" again.
    m.name = f.name ?? null;
    this.cancelIdle(m);

    const g = this.current;
    if (g && g.seats.includes(m.id)) {
      this.cancelAbandon();
      if (this.awaitingAck() !== null && this.turnTimer === null) this.armAckTimeout();
    }
    this.broadcastRoom();
    const wasCounting = this.countdown !== null;
    this.updateCountdown('join');
    if (wasCounting && this.countdown) conn.send({ t: 'countdown', inMs: this.countdownLeft() });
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
        if (!this.isSeated(m)) this.armIdle(m);
        this.broadcastRoom();
        this.updateCountdown('leave');
        this.maybeAbandon();
        return;
      }
    }
  }

  /** `conn` is the socket the frame came in on. */
  handle(m: Member, conn: Conn, f: Inbound): void {
    // Frames can race a removal (leaveRoom, then the socket closes) or a
    // replacement (a closing socket still delivers what was in flight): only
    // the member's current socket acts for them.
    if (this.members.get(m.token) !== m || m.conn !== conn) return;
    this.lastActive = this.timers.now();
    switch (f.t) {
      case 'hello':
        return; // only the first hello counts
      case 'ready':
        return this.ready(m, f.on);
      case 'start':
        return this.start(m);
      case 'rules':
        return this.setRules(m, f.c);
      case 'leaveRoom':
        return this.leaveRoom(m);
      case 'move':
        return this.move(m, f);
      case 'ack':
        return this.ack(m, f);
      case 'desync':
        return this.desync(m, f);
    }
  }

  // MARK: waiting room

  private ready(m: Member, on: boolean): void {
    if (this.current) return this.sendTo(m, { t: 'error', code: 'bad' });
    if (m.ready === on) return;
    m.ready = on;
    this.broadcastRoom();
    this.updateCountdown('ready');
  }

  private setRules(m: Member, c: string | null): void {
    if (this.current || this.host !== m.id) return this.sendTo(m, { t: 'error', code: 'bad' });
    if (this.rules === c) return;
    this.rules = c;
    this.broadcastRoom();
  }

  private leaveRoom(m: Member): void {
    this.members.delete(m.token);
    this.cancelIdle(m);
    const conn = m.conn;
    m.conn = null;
    // A seated leaver's seat stays in the game and its turns time out (S2 adds leaveGame).
    conn?.close(CloseCode.left, 'left');
    this.broadcastRoom();
    this.updateCountdown('leave');
    this.maybeAbandon();
  }

  /**
   * The countdown runs while no game is on and every present member (2 or
   * more) is ready. Only a ready toggle starts it. A join keeps it running if
   * everyone present is still ready, and a leave or disconnect always cancels
   * it: who's playing changed, so someone has to ready again (or the host starts).
   */
  private updateCountdown(trigger: 'ready' | 'join' | 'leave'): void {
    if (trigger === 'leave') {
      if (this.countdown) {
        this.stopCountdown();
        this.broadcast({ t: 'countdown', inMs: null });
      }
      return;
    }
    const present = this.sortedMembers().filter((x) => x.conn);
    const should = !this.current && present.length >= MIN_PLAYERS && present.every((x) => x.ready);
    if (should && !this.countdown && trigger === 'ready') {
      const timer = this.timers.set(() => {
        this.countdown = null;
        // The phones count down to zero; an rv check that leaves fewer than 2 must say it's off.
        if (!this.deal()) this.broadcast({ t: 'countdown', inMs: null });
      }, COUNTDOWN_MS);
      this.countdown = { timer, deadline: this.timers.now() + COUNTDOWN_MS };
      this.broadcast({ t: 'countdown', inMs: COUNTDOWN_MS });
    } else if (!should && this.countdown) {
      this.stopCountdown();
      this.broadcast({ t: 'countdown', inMs: null });
    }
  }

  private stopCountdown(): void {
    if (this.countdown) this.timers.clear(this.countdown.timer);
    this.countdown = null;
  }

  private countdownLeft(): number {
    return this.countdown ? Math.max(0, this.countdown.deadline - this.timers.now()) : 0;
  }

  // MARK: game flow

  private start(m: Member): void {
    if (this.current || this.host !== m.id || !this.deal()) this.sendTo(m, { t: 'error', code: 'bad' });
  }

  /** Deals the ready, present members; everyone else spectates. False when fewer than 2 can play. */
  private deal(): boolean {
    if (this.current) return false;
    const ready = this.sortedMembers().filter((x) => x.conn && x.ready);
    if (ready.length < MIN_PLAYERS) return false;
    const rv = Math.max(...ready.map((x) => x.rv));
    // An older engine would replay differently: it waits out this game.
    for (const x of ready) {
      if (x.rv < rv) {
        x.ready = false;
        this.sendTo(x, { t: 'error', code: 'upgrade' });
      }
    }
    const players = ready.filter((x) => x.rv === rv);
    if (players.length < MIN_PLAYERS) {
      this.broadcastRoom();
      this.updateCountdown('ready'); // the rv check un-readied someone
      return false;
    }

    this.stopCountdown(); // the game frame ends it on the phones
    for (const x of this.members.values()) x.ready = false;
    this.current = {
      id: ++this.gameCounter,
      seed: randomBytes(8).readBigUInt64BE().toString(),
      seats: shuffled(players.map((x) => x.id)),
      rv,
      c: this.rules,
      moves: [],
      turn: null,
      pendingAck: null,
    };
    this.setTurn(0, TURN_MS);
    this.broadcast(this.gameFrame(0));
    this.broadcastRoom();
    return true;
  }

  private move(m: Member, f: Extract<Inbound, { t: 'move' }>): void {
    const g = this.current;
    if (!g) return this.sendTo(m, { t: 'error', code: 'bad' });
    const seat = g.seats.indexOf(m.id);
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
    return this.current?.seats.some((id) => this.byId(id)?.conn) ?? false;
  }

  private ack(m: Member, f: Extract<Inbound, { t: 'ack' }>): void {
    const g = this.current;
    if (!g || f.gameId !== g.id || !g.pendingAck || f.seq !== g.pendingAck.seq) return; // stale
    if (!g.seats.includes(m.id)) return; // spectators replay but don't decide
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
    if (g && f.gameId === g.id && g.seats.includes(m.id)) this.finish('desync');
  }

  private finish(reason: EndReason, winner?: number): void {
    const g = this.current;
    if (!g) return;
    this.clearTurn();
    this.cancelAbandon();
    if (reason === 'won' && winner !== undefined) {
      const id = g.seats[winner];
      const w = id === undefined ? undefined : this.byId(id);
      if (w) w.wins++;
    }
    this.current = null;
    // Seated members who were away now start their idle clock.
    for (const m of this.members.values()) if (!m.conn) this.armIdle(m);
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

  /** No-op when the member's clock already runs. */
  private armIdle(m: Member): void {
    if (this.idleTimers.has(m.token)) return;
    this.idleTimers.set(
      m.token,
      this.timers.set(() => {
        this.idleTimers.delete(m.token);
        if (this.members.get(m.token) !== m || m.conn) return;
        this.members.delete(m.token);
        this.broadcastRoom();
      }, IDLE_MEMBER_MS),
    );
  }

  private cancelIdle(m: Member): void {
    const h = this.idleTimers.get(m.token);
    if (h === undefined) return;
    this.timers.clear(h);
    this.idleTimers.delete(m.token);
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
      c: g.c,
      seq: g.moves.length,
      from,
      moves: g.moves.slice(from).map((x) => x.move),
      turn: this.turnOut(),
      /** The seq of a server-written move still waiting for its first ack, or null. */
      awaitingAck: this.awaitingAck(),
    };
  }

  /** Each member gets the same frame plus `you`, their own member id. */
  private broadcastRoom(): void {
    const base = {
      t: 'room',
      members: this.sortedMembers().map((m) => ({
        id: m.id,
        name: displayName(m),
        wins: m.wins,
        ready: m.ready,
        present: m.conn !== null,
      })),
      host: this.host,
      rules: this.rules,
      inGame: this.current !== null,
    };
    for (const m of this.members.values()) m.conn?.send({ ...base, you: m.id });
  }

  private sortedMembers(): Member[] {
    return [...this.members.values()].sort((a, b) => a.id - b.id);
  }

  private byId(id: number): Member | undefined {
    for (const m of this.members.values()) if (m.id === id) return m;
    return undefined;
  }

  private isSeated(m: Member): boolean {
    return this.current?.seats.includes(m.id) ?? false;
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
      nextMemberId: this.nextMemberId,
      gameCounter: this.gameCounter,
      rules: this.rules,
      members: this.sortedMembers().map(({ conn: _conn, ...rest }) => rest),
      current: g ? { ...g, turn: this.turnOut() } : null,
    };
  }

  static restore(s: RoomSnapshot, timers: Timers = realTimers): Room {
    const r = new Room(s.id, s.game, timers);
    r.nextMemberId = s.nextMemberId;
    r.gameCounter = s.gameCounter;
    r.rules = s.rules;
    for (const m of s.members) r.members.set(m.token, { ...m, conn: null });
    if (s.current) {
      const { turn, ...rest } = s.current;
      r.current = { ...rest, turn: null };
      if (turn) r.setTurn(turn.seat, turn.inMs);
      // A pending ack is re-armed when the first seated player reconnects.
      r.maybeAbandon(); // nobody is connected yet; phones reconnect within seconds
    }
    for (const m of r.members.values()) if (!r.isSeated(m)) r.armIdle(m);
    return r;
  }
}

function displayName(m: Member): string {
  return m.name ?? `Player ${m.id}`;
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
