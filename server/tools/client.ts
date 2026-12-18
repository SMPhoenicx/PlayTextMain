// A minimal protocol client for the probe and load test (not the app's client).

import { randomBytes } from 'node:crypto';
import { WebSocket } from 'ws';
import { PROTOCOL_VERSION } from '../src/protocol.js';

export const randomId = (bytes = 16): string => randomBytes(bytes).toString('base64url');

export type Frame = { t: string; [k: string]: any };

export class TestClient {
  readonly ws: WebSocket;
  /** This client's member id, from the `room` frame. */
  you = 0;
  seat = -1;
  gameId = 0;
  seq = 0;
  turnSeat: number | null = null;
  seats: number[] = [];
  /** Seats out of the current game (`!leave:<seat>`). */
  left = new Set<number>();
  /**
   * Whose turn the game says it is, carried through server-written moves
   * (when `turnSeat` is null), so every bot acks the same `next`.
   */
  private engineTurn: number | null = null;
  onFrame: (f: Frame, at: number) => void = () => {};
  /** Resolves with ms from connect to the first `room` frame (room open time). */
  readonly opened: Promise<number>;

  constructor(url: string, roomId: string, readonly token: string, name: string, extra: object = {}) {
    const t0 = performance.now();
    this.ws = new WebSocket(`${url.replace(/\/$/, '')}/room/${roomId}`);
    this.opened = new Promise((resolve, reject) => {
      this.ws.once('error', reject);
      this.ws.once('close', (code) => reject(new Error(`closed ${code}`)));
      this.ws.on('message', (data) => {
        const at = performance.now();
        const f = JSON.parse(data.toString()) as Frame;
        this.track(f);
        if (f.t === 'room') resolve(at - t0);
        this.onFrame(f, at);
      });
    });
    this.ws.once('open', () =>
      this.send({ t: 'hello', pv: PROTOCOL_VERSION, g: 'e8s', rv: 1, token, name, ...extra }),
    );
    this.opened.catch(() => {});
  }

  private track(f: Frame): void {
    if (f.t === 'room') {
      this.you = f.you;
    } else if (f.t === 'game') {
      this.gameId = f.gameId;
      this.seats = f.seats;
      this.seat = this.seats.indexOf(this.you);
      this.seq = f.seq;
      this.turnSeat = f.turn?.seat ?? null;
      this.engineTurn = this.turnSeat;
      this.left = new Set((f.players as { state: string }[]).flatMap((p, i) => (p.state === 'left' ? [i] : [])));
    } else if (f.t === 'moved' && f.gameId === this.gameId) {
      this.seq = f.seq;
      this.turnSeat = f.turn?.seat ?? null;
      if (f.by !== null) this.engineTurn = this.turnSeat;
      else this.serverMove(f.move as string);
    } else if (f.t === 'turn' && f.gameId === this.gameId) {
      this.turnSeat = f.seat;
      this.engineTurn = f.seat;
    } else if (f.t === 'ended') {
      this.turnSeat = null;
    }
  }

  /**
   * A stand-in for the engine's replay of `!skip` (the turn passes) and
   * `!leave:<seat>` (the seat is out; its turn passes, anyone else's resumes),
   * then the ack every player still in sends.
   */
  private serverMove(move: string): void {
    const leave = /^!leave:(\d+)$/.exec(move);
    if (leave) {
      const s = Number(leave[1]);
      this.left.add(s);
      if (this.engineTurn === s) this.engineTurn = this.nextIn(s);
    } else if (this.engineTurn !== null) {
      this.engineTurn = this.nextIn(this.engineTurn);
    }
    if (this.inGame && this.engineTurn !== null) {
      this.send({ t: 'ack', gameId: this.gameId, seq: this.seq, next: this.engineTurn });
    }
  }

  /** The next seat after `seat` still in the game. */
  nextIn(seat: number): number {
    for (let i = 1; i <= this.seats.length; i++) {
      const s = (seat + i) % this.seats.length;
      if (!this.left.has(s)) return s;
    }
    return seat;
  }

  /** Seated in the current game and not left. */
  get inGame(): boolean {
    return this.seat >= 0 && !this.left.has(this.seat);
  }

  get myTurn(): boolean {
    return this.inGame && this.turnSeat === this.seat;
  }

  ready(on = true): void {
    this.send({ t: 'ready', on });
  }

  chat(kind: 'emote' | 'quick', id: number): void {
    this.send({ t: kind, id });
  }

  leaveGame(): void {
    this.send({ t: 'leaveGame' });
  }

  send(frame: object): void {
    if (this.ws.readyState === WebSocket.OPEN) this.ws.send(JSON.stringify(frame));
  }

  /** Sends a move for the next seat; returns the seq it should land at. */
  move(move: string, winner?: number): number {
    const expectSeq = this.seq + 1;
    const next = this.nextIn(this.seat);
    this.send(winner === undefined ? { t: 'move', gameId: this.gameId, expectSeq, move, next } : { t: 'move', gameId: this.gameId, expectSeq, move, next, winner });
    return expectSeq;
  }

  close(): void {
    this.ws.close();
  }
}

export function percentile(xs: number[], p: number): number {
  if (xs.length === 0) return NaN;
  const s = [...xs].sort((a, b) => a - b);
  return s[Math.min(s.length - 1, Math.floor((p / 100) * s.length))]!;
}

export function arg(name: string, fallback: string): string {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1]! : fallback;
}

export const fmt = (ms: number): string => (Number.isNaN(ms) ? '—' : `${ms.toFixed(0)} ms`);
