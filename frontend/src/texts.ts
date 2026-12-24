// SPDX-License-Identifier: GPL-3.0-or-later

export interface Weeks {
  low: number;
  high: number;
}

interface Texts {
  /** The wait for a hold that has not been placed yet. */
  wait: string;
  /** The rest of the wait for a hold in the queue. */
  left: string;
  basis: string;
  /** "{n}" weeks; the form follows the last number of the range. */
  range: Partial<Record<Intl.LDMLPluralRule, string>>;
  /** At most "{n}" weeks. */
  atMost: Partial<Record<Intl.LDMLPluralRule, string>>;
}

const TEXTS = {
  en: {
    wait: 'Estimated wait for a hold:',
    left: 'Estimated wait from today:',
    basis: 'Based on past loans at this library. The real wait may be shorter or longer.',
    range: { other: '{n} weeks' },
    atMost: { one: 'up to {n} week', other: 'up to {n} weeks' },
  },
  sv: {
    wait: 'Beräknad väntetid för en reservation:',
    left: 'Beräknad väntetid från i dag:',
    basis: 'Bygger på tidigare lån på biblioteket. Den verkliga väntetiden kan bli kortare eller längre.',
    range: { other: '{n} veckor' },
    atMost: { one: 'högst {n} vecka', other: 'högst {n} veckor' },
  },
  uk: {
    wait: 'Орієнтовний час очікування:',
    left: 'Орієнтовно чекати від сьогодні:',
    basis: 'За минулими видачами цієї бібліотеки. Насправді може вийти швидше або довше.',
    range: { one: '{n} тиждень', few: '{n} тижні', other: '{n} тижнів' },
    atMost: { one: 'до {n} тижня', other: 'до {n} тижнів' },
  },
} satisfies Record<string, Texts>;

export type Language = keyof typeof TEXTS;

/** The page's own language, or English where there is no translation. */
export function languageOf(pageLanguage: string): Language {
  const code = pageLanguage.toLowerCase().split('-')[0] ?? '';
  return code === 'sv' || code === 'uk' ? code : 'en';
}

export function textsFor(language: Language): Texts {
  return TEXTS[language];
}

export function weeksText(language: Language, weeks: Weeks): string {
  const texts = textsFor(language);
  const [forms, number] =
    weeks.low === 0 ? [texts.atMost, String(weeks.high)] : [texts.range, `${String(weeks.low)}-${String(weeks.high)}`];
  const form = forms[new Intl.PluralRules(language).select(weeks.high)] ?? forms.other ?? '';
  return form.replace('{n}', number);
}
