// SPDX-License-Identifier: GPL-3.0-or-later
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { showEstimates } from '../src/pages';

const asked: string[] = [];
let answer: () => Response | Promise<Response>;

beforeEach(() => {
  asked.length = 0;
  vi.stubGlobal('fetch', (url: string) => {
    asked.push(url);
    return Promise.resolve(answer());
  });
});
afterEach(() => {
  vi.unstubAllGlobals();
});

function json(data: unknown): void {
  answer = () => new Response(JSON.stringify(data));
}

function page(id: string, html: string, lang = 'en', on = 'record form holds'): Document {
  document.documentElement.lang = lang;
  document.body.id = id;
  document.body.innerHTML = `${html}<script data-waitspan="${on}"></script>`; // eslint-disable-line no-restricted-properties -- fixed test markup
  return document;
}

const shown = () => [...document.querySelectorAll('.waitspan')].map((line) => line.textContent);

describe('record page', () => {
  const link =
    '<ul id="action"><li><a class="reserve" href="/cgi-bin/koha/opac-reserve.pl?biblionumber=7">x</a></li></ul>';

  it('shows the wait under the link for placing a hold', async () => {
    json([{ biblio_id: 7, weeks: { low: 3, high: 5 } }]);
    await showEstimates(page('opac-detail', link));
    expect(asked).toEqual(['/api/v1/contrib/waitspan/titles?biblio_id=7']);
    expect(shown()).toEqual(['Estimated wait for a hold: 3-5 weeks']);
    expect(document.querySelector('li .hint')?.textContent).toContain('may be shorter or longer');
  });

  it('asks nothing when the title cannot be placed on hold, or on another page', async () => {
    json([]);
    await showEstimates(page('opac-detail', '<ul id="action"></ul>'));
    await showEstimates(page('opac-main', link));
    expect(asked).toEqual([]);
  });

  it.each(['form holds', ''])('asks nothing when the library shows estimates only on "%s"', async (on) => {
    json([]);
    await showEstimates(page('opac-detail', link, 'en', on));
    expect(asked).toEqual([]);
  });

  it.each([
    ['no estimate', () => new Response('[]')],
    ['a refusal', () => new Response('{"error":"x"}', { status: 401 })],
    ['a broken answer', () => new Response('<html>')],
    ['no connection', () => Promise.reject(new Error('offline'))],
  ])('stays as Koha made it with %s', async (_name, result) => {
    answer = result;
    const before = page('opac-detail', link).body.textContent;
    await showEstimates(document);
    expect(document.body.textContent).toBe(before);
  });
});

describe('placing holds', () => {
  const row = (biblio: number, more = '') =>
    `<div class="holdrow"><input class="single_bib" value="${String(biblio)}">
     <fieldset class="rows"><ul><li>Pick up</li></ul>${more}</fieldset></div>`;
  const form = (rows: string) => `<form id="hold-request-form">${rows}</form>`;

  it('gives each title its own line and skips those without an estimate', async () => {
    json([
      { biblio_id: 1, weeks: { low: 0, high: 1 } },
      { biblio_id: 3, weeks: { low: 2, high: 4 } },
    ]);
    await showEstimates(page('opac-holds', form(row(1) + row(2) + row(3))));
    expect(asked).toEqual(['/api/v1/contrib/waitspan/titles?biblio_id=1,2,3']);
    const lines = [...document.querySelectorAll('.holdrow')].map(
      (r) => r.querySelector('.waitspan .label + span')?.textContent,
    );
    expect(lines).toEqual(['up to 1 week', undefined, '2-4 weeks']);
  });

  it('asks for at most 20 titles at a time', async () => {
    json([]);
    await showEstimates(page('opac-holds', form(Array.from({ length: 45 }, (_, n) => row(n + 1)).join(''))));
    expect(asked.map((url) => url.split(',').length)).toEqual([20, 20, 5]);
  });

  it.each([
    [
      'one copy',
      '<input type="radio" name="r" class="selectany" checked><input type="radio" name="r" class="selectspecific">',
      '.selectspecific',
    ],
    [
      'one item type',
      '<select name="itemtype"><option value="">Any</option><option value="BK">Books</option></select>',
      'select',
    ],
    ['a later start', '<input class="holddatefrom" value="2026-12-24">', '.holddatefrom'],
  ])('hides the line when the patron chooses %s', async (_name, control, selector) => {
    json([{ biblio_id: 1, weeks: { low: 2, high: 4 } }]);
    await showEstimates(page('opac-holds', form(row(1, control))));
    const line = document.querySelector<HTMLElement>('.waitspan');
    expect(line?.hidden).toBe(false);
    const input = document.querySelector<HTMLInputElement>(selector);
    if (input?.type === 'radio') input.checked = true;
    else if (input) input.value = selector === 'select' ? 'BK' : '2027-02-01';
    input?.dispatchEvent(new Event('change', { bubbles: true }));
    expect(line?.hidden).toBe(true);
  });
});

describe('own holds', () => {
  it('matches the holds by number', async () => {
    json([{ hold_id: 12, weeks: { low: 5, high: 21 } }]);
    const row = (hold: number) =>
      `<tr><td class="title">T</td><td><input name="reserve_id" value="${String(hold)}"></td></tr>`;
    await showEstimates(page('opac-user', `<table id="holdst"><tbody>${row(11)}${row(12)}</tbody></table>`, 'uk-UA'));
    expect(asked).toEqual(['/api/v1/contrib/waitspan/holds']);
    expect([...document.querySelectorAll('td.title')].map((cell) => cell.textContent)).toEqual([
      'T',
      'TОрієнтовно чекати від сьогодні: 5-21 тиждень',
    ]);
    expect(document.querySelector<HTMLElement>('.waitspan')?.lang).toBe('uk');
  });
});
