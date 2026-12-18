// Loads the shared protocol fixtures in docs/live-fixtures/ (also read by Swift's tests).

import { readFileSync } from 'node:fs';

export type Fixture = { valid: any[]; invalid: any[]; relay?: Fixture };

/** From dist/test/ back up to the repo root. */
const DIR = new URL('../../../docs/live-fixtures/', import.meta.url);

export const INBOUND = ['hello', 'ready', 'start', 'rules', 'leaveRoom', 'leaveGame', 'here', 'vote', 'log', 'emote', 'quick'] as const;
/** Both ways under one `t`: the client's frame in `valid`/`invalid`, the server's relay of it in `relay`. */
export const RELAYED = ['emote', 'quick'] as const;
export const OUTBOUND = [
  'room',
  'countdown',
  'game',
  'moved',
  'turn',
  'conflict',
  'player',
  'votes',
  'ended',
  'full',
  'needLog',
  'error',
] as const;

export function fixture(t: string): Fixture {
  return JSON.parse(readFileSync(new URL(`${t}.json`, DIR), 'utf8')) as Fixture;
}

/**
 * Same keys and JSON types as the pattern, recursively. A null in the pattern
 * matches only null; each array element must match some element of the
 * pattern's array.
 */
export function sameShape(actual: unknown, pattern: unknown): boolean {
  if (pattern === null) return actual === null;
  if (Array.isArray(pattern)) {
    return Array.isArray(actual) && actual.every((a) => pattern.some((p) => sameShape(a, p)));
  }
  if (typeof pattern === 'object') {
    if (typeof actual !== 'object' || actual === null || Array.isArray(actual)) return false;
    const ka = Object.keys(actual).sort();
    const kp = Object.keys(pattern).sort();
    if (ka.join('\n') !== kp.join('\n')) return false;
    return kp.every((k) => sameShape((actual as any)[k], (pattern as any)[k]));
  }
  return typeof actual === typeof pattern;
}

/**
 * True when the frame has the keys of one of its type's valid fixtures, and
 * each field the shape of that field in some valid fixture. Per field, because
 * nullable fields vary independently (`host` null, `rules` set, and so on).
 */
export function matchesValid(frame: any, fx: Fixture): boolean {
  if (typeof frame !== 'object' || frame === null || Array.isArray(frame)) return false;
  const keys = Object.keys(frame).sort().join('\n');
  if (!fx.valid.some((v) => Object.keys(v).sort().join('\n') === keys)) return false;
  return Object.keys(frame).every((k) => fx.valid.some((v) => k in v && sameShape(frame[k], v[k])));
}
