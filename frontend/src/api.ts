// SPDX-License-Identifier: GPL-3.0-or-later
import type { Weeks } from './texts';

const BASE = '/api/v1/contrib/waitspan';
/** As many titles as the server accepts in one request. */
const BATCH = 20;

export type Estimates = ReadonlyMap<number, Weeks>;

/** The wait for a hold placed now, by biblio number. Titles without an estimate are missing. */
export async function titleEstimates(biblios: readonly number[]): Promise<Estimates> {
  const unique = [...new Set(biblios)];
  const batches: Promise<Estimates>[] = [];
  for (let start = 0; start < unique.length; start += BATCH) {
    batches.push(load(`/titles?biblio_id=${unique.slice(start, start + BATCH).join(',')}`, 'biblio_id'));
  }
  return new Map((await Promise.all(batches)).flatMap((batch) => [...batch]));
}

/** The rest of the wait for the holds of the patron logged in, by hold number. */
export function holdEstimates(): Promise<Estimates> {
  return load('/holds', 'hold_id');
}

/** An estimate is an extra: when it cannot be had, the page stays as Koha made it. */
async function load(path: string, key: string): Promise<Estimates> {
  try {
    const response = await fetch(BASE + path, { headers: { Accept: 'application/json' } });
    if (!response.ok) return new Map();
    const rows = (await response.json()) as (Record<string, number> & { weeks: Weeks })[];
    return new Map(rows.map((row) => [Number(row[key]), row.weeks]));
  } catch {
    return new Map();
  }
}
