// One live room: members, host, crowns, the waiting room and the current
// (ephemeral) game. The room orders and relays moves and runs the turn timer.
// It knows no game rules: the mover's phone says whose turn is next, and after
// a move the server writes itself (`!skip`, `!leave:<seat>`), the first ack
// from a player's phone does.
//
// Tokens identify returning members and never leave the server: every frame
// names members by their per-room member id.

import { randomBytes, randomInt } from 'node:crypto';
import {
  ABANDON_MS,
  ACK_TIMEOUT_MS,
  COUNTDOWN_MS,
  IDLE_MEMBER_MS,
  INSTANT_AFTER_SKIPS,
  LEAVE_AFTER_SKIPS,
  MIN_PLAYERS,
  PROTOCOL_VERSION,
  TURN_MS,
  gameInfo,
  maxMoves,
  type GameInfo,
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

/** Per seat, in seat order. */
interface SeatState {
  /** Server-written `!skip`s in a row; a move by the seat resets it. */
  skips: number;
  /** The seat's turns skip at once until its player sends a frame of their own. */
  instant: boolean;
  /** Out of this game for good; the member spectates until it ends. */
  left: boolean;
}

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
  /**
   * Set after a server-written move until the next player move. `resume` is
   * the turn a leave paused (someone else's), which goes on with its time left.
   */
  pendingAck: { seq: number; result: Result | null; resume: { seat: number; inMs: number } | null } | null;
  players: SeatState[];
  /** Member ids that voted to end, in vote order. */
  votes: number[];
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
  private readonly info: GameInfo;

  /** `game` must be on the server's game table; `admit` checks it first. */
  constructor(
    readonly id: string,
    readonly game: string,
    private readonly timers: Timers = realTimers,
  ) {
    const info = gameInfo(game);
    if (!info) throw new Error('unknown game');
    this.info = info;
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
      refuseGame(conn);
      return null;
    }
    let m = this.members.get(f.token);
    if (!m) {
      const cap = this.info.seatLimit;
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
    const wasAway = m.conn === null;
    m.conn = conn;
    m.rv = f.rv;
    // Every hello sets the name, so one cleared on the phone shows "Player N" again.
    m.name = f.name ?? null;
    this.cancelIdle(m);

    const g = this.current;
    const playing = this.playingSeat(m) >= 0;
    if (playing) {
      this.markBack(m); // a reconnect means the player is here: no more instant skips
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
    if (playing && wasAway) {
      this.broadcast({ t: 'player', id: m.id, state: 'here' });
      this.recountVotes();
    }
    return m;
  }

  disconnect(conn: Conn): void {
    this.lastActive = this.timers.now();
    for (const m of this.members.values()) {
      if (m.conn === conn) {
        m.conn = null;
        const playing = this.playingSeat(m) >= 0;
        if (!playing) this.armIdle(m);
        this.broadcastRoom();
        this.updateCountdown('leave');
        if (playing) {
          this.broadcast({ t: 'player', id: m.id, state: 'away' });
          this.recountVotes(); // an away player never blocks the vote
        }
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
    // Frames the player sends themselves end instant skips. `ack` and `desync`
    // don't: an open phone sends them with nobody looking.
    if (f.t === 'here' || f.t === 'move' || f.t === 'vote' || f.t === 'leaveGame') this.markBack(m);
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
      case 'leaveGame':
        return this.leaveGame(m);
      case 'here':
        return; // only ends instant skips, above
      case 'vote':
        return this.vote(m, f.end);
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
    const seat = this.playingSeat(m);
    if (seat >= 0) this.writeLeave(seat);
    this.members.delete(m.token);
    this.cancelIdle(m);
    const conn = m.conn;
    m.conn = null;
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
      players: players.map(() => ({ skips: 0, instant: false, left: false })),
      votes: [],
    };
    this.setTurn(0, TURN_MS);
    this.broadcast(this.gameFrame(0));
    this.broadcastRoom();
    return true;
  }

  private move(m: Member, f: Extract<Inbound, { t: 'move' }>): void {
    const g = this.current;
    if (!g) return this.sendTo(m, { t: 'error', code: 'bad' });
    const seat = this.playingSeat(m);
    // No turn while a server-written move waits for its ack.
    if (f.gameId !== g.id || seat < 0 || !g.turn || g.turn.seat !== seat || f.expectSeq !== g.moves.length + 1) {
      return this.sendTo(m, { t: 'conflict', gameId: g.id, seq: g.moves.length });
    }
    if (
      f.move.length > this.info.maxMoveLength ||
      !this.canMoveNext(f.next) ||
      (f.winner !== undefined && !inRange(f.winner, g.seats.length))
    ) {
      return this.sendTo(m, { t: 'error', code: 'bad' });
    }
    g.moves.push({ by: seat, move: f.move });
    g.pendingAck = null;
    g.players[seat]!.skips = 0;
    const seq = g.moves.length;
    if (f.winner !== undefined || seq >= maxMoves(this.info)) {
      this.clearTurn();
      this.broadcast({ t: 'moved', gameId: g.id, seq, by: seat, move: f.move, turn: null });
      return f.winner !== undefined ? this.finish('won', f.winner) : this.finish('full');
    }
    this.setTurn(f.next, TURN_MS);
    this.broadcast({ t: 'moved', gameId: g.id, seq, by: seat, move: f.move, turn: this.turnOut() });
  }

  /**
   * The turn timer ran out: write `!skip` and wait for the phones to say who's
   * next. A seat already skipped 5 times in a row leaves instead.
   */
  private onDeadline(): void {
    this.turnTimer = null;
    const g = this.current;
    const seat = g?.turn?.seat;
    if (!g || seat === undefined) return;
    const p = g.players[seat]!;
    if (p.skips >= LEAVE_AFTER_SKIPS) return this.writeLeave(seat);
    p.skips++;
    if (p.skips >= INSTANT_AFTER_SKIPS) p.instant = true;
    this.writeServerMove('!skip', null);
  }

  /**
   * Appends a move the server writes and waits for the first ack. False when
   * it reached the log cap, which ends the game at once.
   */
  private writeServerMove(move: string, resume: { seat: number; inMs: number } | null): boolean {
    const g = this.current!;
    this.clearTurn();
    g.moves.push({ by: null, move });
    const seq = g.moves.length;
    this.broadcast({ t: 'moved', gameId: g.id, seq, by: null, move, turn: null });
    if (seq >= maxMoves(this.info)) {
      this.finish('full');
      return false;
    }
    g.pendingAck = { seq, result: null, resume };
    this.armAckTimeout();
    return true;
  }

  private leaveGame(m: Member): void {
    const seat = this.playingSeat(m);
    if (seat < 0) return this.sendTo(m, { t: 'error', code: 'bad' });
    this.writeLeave(seat);
  }

  /**
   * Writes `!leave:<seat>`: the seat is out at once (no moves, votes or acks),
   * and the phones' first ack says who's next. Someone else's turn pauses and
   * resumes with the time it had; a leave on an earlier unacked server move
   * supersedes it and keeps any turn that one had paused. Fewer than 2 seats
   * left in ends the game at once: the server wrote every leave, so no ack is
   * needed to know it, and one may never come.
   */
  private writeLeave(seat: number): void {
    const g = this.current!;
    const id = g.seats[seat]!;
    g.players[seat]!.left = true;
    const hadVote = g.votes.includes(id);
    g.votes = g.votes.filter((v) => v !== id);
    const t = g.turn;
    const resume = t
      ? t.seat === seat
        ? null
        : { seat: t.seat, inMs: Math.max(0, t.deadline - this.timers.now()) }
      : (g.pendingAck?.result === null ? g.pendingAck.resume : null);
    if (!this.writeServerMove(`!leave:${seat}`, resume)) return;
    this.broadcast({ t: 'player', id, state: 'left' });
    // Before the vote recount, so a standing vote can't make it a "vote" ending.
    if (g.players.filter((p) => !p.left).length < MIN_PLAYERS) return this.finish('short');
    this.recountVotes(hadVote); // the leaver's vote is gone: phones must hear it
    this.maybeAbandon();
  }

  private vote(m: Member, end: boolean): void {
    const g = this.current;
    if (!g || this.playingSeat(m) < 0) return this.sendTo(m, { t: 'error', code: 'bad' });
    if (g.votes.includes(m.id) === end) return;
    g.votes = end ? [...g.votes, m.id] : g.votes.filter((v) => v !== m.id);
    this.recountVotes(true);
  }

  /**
   * Who's counted changes with every vote, disconnect, return and leave. Only
   * present players still in the game count, so an away player never blocks it.
   * Without `force`, a recount with no votes standing stays quiet.
   */
  private recountVotes(force = false): void {
    const g = this.current;
    if (!g || (!force && g.votes.length === 0)) return;
    const tally = this.tally();
    this.broadcast({ t: 'votes', ...tally });
    if (tally.yes.length > 0 && tally.yes.length >= tally.needed) this.finish('vote');
  }

  /** Fewer than 4 present players need all of them; 4 or more, a majority. */
  private tally(): { yes: number[]; needed: number } {
    const g = this.current!;
    const present = g.seats.filter((id, i) => !g.players[i]!.left && this.byId(id)?.conn);
    const n = present.length;
    return { yes: g.votes.filter((id) => present.includes(id)), needed: n < 4 ? n : Math.floor(n / 2) + 1 };
  }

  /** The member's seat while they're still in the current game, else -1. */
  private playingSeat(m: Member): number {
    const g = this.current;
    const seat = g ? g.seats.indexOf(m.id) : -1;
    return seat >= 0 && !g!.players[seat]!.left ? seat : -1;
  }

  /** The next seat must be in range and still in the game. */
  private canMoveNext(next: number): boolean {
    const g = this.current!;
    return inRange(next, g.seats.length) && !g.players[next]!.left;
  }

  private markBack(m: Member): void {
    const seat = this.playingSeat(m);
    if (seat >= 0) this.current!.players[seat]!.instant = false;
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

  /** Seats that left don't count: their members only spectate. */
  private anySeatedConnected(): boolean {
    const g = this.current;
    return g?.seats.some((id, i) => !g.players[i]!.left && this.byId(id)?.conn) ?? false;
  }

  private ack(m: Member, f: Extract<Inbound, { t: 'ack' }>): void {
    const g = this.current;
    if (!g || f.gameId !== g.id || !g.pendingAck || f.seq !== g.pendingAck.seq) return; // stale
    if (this.playingSeat(m) < 0) return; // spectators and leavers replay but don't decide
    if (!this.canMoveNext(f.next) || (f.winner !== undefined && !inRange(f.winner, g.seats.length))) return;
    const prior = g.pendingAck.result;
    if (prior === null) {
      g.pendingAck.result = f.winner === undefined ? { next: f.next } : { next: f.next, winner: f.winner };
      if (f.winner !== undefined) return this.finish('won', f.winner);
      const r = g.pendingAck.resume;
      this.setTurn(f.next, r && r.seat === f.next ? r.inMs : TURN_MS);
      this.broadcast({ t: 'turn', gameId: g.id, ...this.turnOut()! });
    } else if (prior.next !== f.next || prior.winner !== f.winner) {
      this.finish('desync');
    }
  }

  private desync(m: Member, f: Extract<Inbound, { t: 'desync' }>): void {
    const g = this.current;
    if (g && f.gameId === g.id && this.playingSeat(m) >= 0) this.finish('desync');
  }

  private finish(reason: EndReason, winner?: number): void {
    const g = this.current;
    if (!g) return;
    this.clearTurn();
    this.cancelAbandon();
    const winnerId = reason === 'won' && winner !== undefined ? g.seats[winner] : undefined;
    if (winnerId !== undefined) {
      const w = this.byId(winnerId);
      if (w) w.wins++;
    }
    this.current = null;
    // Seated members who were away now start their idle clock.
    for (const m of this.members.values()) if (!m.conn) this.armIdle(m);
    this.broadcast(
      winnerId !== undefined
        ? { t: 'ended', gameId: g.id, reason, winner: winnerId }
        : { t: 'ended', gameId: g.id, reason },
    );
    this.broadcastRoom();
  }

  // MARK: timers

  /** An instant-skip seat gets a 0 ms turn. */
  private setTurn(seat: number, ms: number): void {
    const g = this.current;
    if (!g) return;
    this.clearTurn();
    const due = g.players[seat]?.instant ? 0 : ms;
    g.turn = { seat, deadline: this.timers.now() + due };
    this.turnTimer = this.timers.set(() => this.onDeadline(), due);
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
      players: g.seats.map((id, i) => ({
        id,
        state: g.players[i]!.left ? 'left' : this.byId(id)?.conn ? 'here' : 'away',
      })),
      votes: this.tally(),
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
    for (const m of r.members.values()) if (r.playingSeat(m) < 0) r.armIdle(m);
    return r;
  }
}

/**
 * Finds or opens the room for a socket's first hello. An unknown game is
 * refused before any room exists, and a new room is kept only once a hello
 * into it succeeds.
 */
export function admit(
  rooms: Map<string, Room>,
  roomId: string,
  conn: Conn,
  f: Hello,
  timers: Timers = realTimers,
): { room: Room; member: Member } | null {
  if (!gameInfo(f.g)) {
    refuseGame(conn);
    return null;
  }
  const room = rooms.get(roomId) ?? new Room(roomId, f.g, timers);
  const member = room.hello(conn, f);
  if (!member) return null;
  rooms.set(roomId, room);
  return { room, member };
}

function refuseGame(conn: Conn): void {
  conn.send({ t: 'error', code: 'badGame' });
  conn.close(CloseCode.badGame, 'game');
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
