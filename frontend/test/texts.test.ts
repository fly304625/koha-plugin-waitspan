// SPDX-License-Identifier: GPL-3.0-or-later
import { describe, expect, it } from 'vitest';
import { languageOf, textsFor, weeksText } from '../src/texts';

describe('language', () => {
  it.each([
    ['sv-SE', 'sv'],
    ['uk-UA', 'uk'],
    ['uk', 'uk'],
    ['en', 'en'],
    ['de-DE', 'en'],
    ['', 'en'],
  ])('a page in "%s" gets %s', (page, language) => {
    expect(languageOf(page)).toBe(language);
  });

  it('has every text, without long dashes', () => {
    for (const language of ['en', 'sv', 'uk'] as const) {
      const all = JSON.stringify(textsFor(language));
      expect(all).not.toContain('""');
      expect(all).not.toMatch(/[\u2013\u2014]/);
    }
  });
});

describe('weeks', () => {
  it.each([
    ['en', 0, 1, 'up to 1 week'],
    ['en', 0, 3, 'up to 3 weeks'],
    ['en', 3, 5, '3-5 weeks'],
    ['sv', 0, 1, 'högst 1 vecka'],
    ['sv', 1, 2, '1-2 veckor'],
    ['uk', 0, 1, 'до 1 тижня'],
    ['uk', 0, 3, 'до 3 тижнів'],
    ['uk', 0, 5, 'до 5 тижнів'],
    ['uk', 1, 3, '1-3 тижні'],
    ['uk', 3, 5, '3-5 тижнів'],
    ['uk', 8, 21, '8-21 тиждень'],
  ] as const)('%s %i-%i: %s', (language, low, high, text) => {
    expect(weeksText(language, { low, high })).toBe(text);
  });
});
