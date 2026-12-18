// Fake time and sockets for the room tests. No network in unit tests.

import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import type { Conn, Timers } from '../src/room.js';
import { Store } from '../src/store.js';

/** A temp directory per call, for a database. */
export const tempDir = () => mkdtempSync(join(tmpdir(), 'playtext-live-'));
/** A database in a fresh temp directory. */
export const tempStore = () => new Store(tempDir());

export class FakeTimers implements Timers {
  private t = 0;
  private nextId = 1;
  private pending = new Map<number, { at: number; fn: () => void }>();
  now(): number {
    return this.t;
  }
  set(fn: () => void, ms: number): unknown {
    const id = this.nextId++;
    this.pending.set(id, { at: this.t + ms, fn });
    return id;
  }
  clear(h: unknown): void {
    this.pending.delete(h as number);
  }
  advance(ms: number): void {
    const end = this.t + ms;
    for (;;) {
      let due: [number, { at: number; fn: () => void }] | undefined;
      for (const e of this.pending) if (e[1].at <= end && (!due || e[1].at < due[1].at)) due = e;
      if (!due) break;
      this.pending.delete(due[0]);
      this.t = due[1].at;
      due[1].fn();
    }
    this.t = end;
  }
}

/** Every frame any FakeConn was sent in this test process, for whole-suite checks. */
export const sentFrames: any[] = [];

export class FakeConn implements Conn {
  frames: any[] = [];
  closed: { code: number; reason: string } | null = null;
  send(frame: object): void {
    const f = JSON.parse(JSON.stringify(frame));
    this.frames.push(f);
    sentFrames.push(f);
  }
  close(code: number, reason: string): void {
    this.closed = { code, reason };
  }
  last(t: string): any {
    return [...this.frames].reverse().find((f) => f.t === t);
  }
  all(t: string): any[] {
    return this.frames.filter((f) => f.t === t);
  }
}
