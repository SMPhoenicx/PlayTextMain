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
    } else if (f.t === 'moved' && f.gameId === this.gameId) {
      this.seq = f.seq;
      this.turnSeat = f.turn?.seat ?? null;
    } else if (f.t === 'turn' && f.gameId === this.gameId) {
      this.turnSeat = f.seat;
    } else if (f.t === 'ended') {
      this.turnSeat = null;
    }
  }

  get myTurn(): boolean {
    return this.turnSeat !== null && this.turnSeat === this.seat;
  }

  ready(on = true): void {
    this.send({ t: 'ready', on });
  }

  send(frame: object): void {
    if (this.ws.readyState === WebSocket.OPEN) this.ws.send(JSON.stringify(frame));
  }

  /** Sends a move for the next seat; returns the seq it should land at. */
  move(move: string, winner?: number): number {
    const expectSeq = this.seq + 1;
    const next = (this.seat + 1) % this.seats.length;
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
