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
  // Drafts: the languages below have not been reviewed by a native speaker yet.
  de: {
    wait: 'Geschätzte Wartezeit für eine Vormerkung:',
    left: 'Geschätzte Wartezeit ab heute:',
    basis: 'Beruht auf früheren Ausleihen dieser Bibliothek. Die tatsächliche Wartezeit kann kürzer oder länger sein.',
    range: { other: '{n} Wochen' },
    atMost: { one: 'bis zu {n} Woche', other: 'bis zu {n} Wochen' },
  },
  es: {
    wait: 'Espera estimada para una reserva:',
    left: 'Espera estimada desde hoy:',
    basis: 'Según los préstamos anteriores de esta biblioteca. La espera real puede ser más corta o más larga.',
    range: { other: '{n} semanas' },
    atMost: { one: 'hasta {n} semana', other: 'hasta {n} semanas' },
  },
  fi: {
    wait: 'Varauksen arvioitu odotusaika:',
    left: 'Arvioitu odotusaika tästä päivästä:',
    basis: 'Perustuu tämän kirjaston aiempiin lainoihin. Todellinen odotusaika voi olla lyhyempi tai pidempi.',
    range: { other: '{n} viikkoa' },
    atMost: { one: 'enintään {n} viikko', other: 'enintään {n} viikkoa' },
  },
  fr: {
    wait: 'Attente estimée pour une réservation\u00a0:',
    left: 'Attente estimée à partir d’aujourd’hui\u00a0:',
    basis: 'D’après les prêts passés de cette bibliothèque. L’attente réelle peut être plus courte ou plus longue.',
    range: { other: '{n} semaines' },
    atMost: { one: 'jusqu’à {n} semaine', other: 'jusqu’à {n} semaines' },
  },
  nl: {
    wait: 'Geschatte wachttijd voor een reservering:',
    left: 'Geschatte wachttijd vanaf vandaag:',
    basis: 'Gebaseerd op eerdere uitleningen van deze bibliotheek. De werkelijke wachttijd kan korter of langer zijn.',
    range: { other: '{n} weken' },
    atMost: { one: 'maximaal {n} week', other: 'maximaal {n} weken' },
  },
  pl: {
    wait: 'Szacowany czas oczekiwania na zamówienie:',
    left: 'Szacowany czas oczekiwania od dziś:',
    basis: 'Na podstawie wcześniejszych wypożyczeń w tej bibliotece. Rzeczywisty czas może być krótszy lub dłuższy.',
    range: { few: '{n} tygodnie', other: '{n} tygodni' },
    atMost: { one: 'do {n} tygodnia', other: 'do {n} tygodni' },
  },
  'pt-BR': {
    wait: 'Espera estimada para uma reserva:',
    left: 'Espera estimada a partir de hoje:',
    basis: 'Com base em empréstimos anteriores desta biblioteca. A espera real pode ser menor ou maior.',
    range: { other: '{n} semanas' },
    atMost: { one: 'até {n} semana', other: 'até {n} semanas' },
  },
  'pt-PT': {
    wait: 'Espera estimada para uma reserva:',
    left: 'Espera estimada a partir de hoje:',
    basis: 'Com base em empréstimos anteriores desta biblioteca. A espera real pode ser mais curta ou mais longa.',
    range: { other: '{n} semanas' },
    atMost: { one: 'até {n} semana', other: 'até {n} semanas' },
  },
  ar: {
    wait: 'مدة الانتظار المقدرة للحجز (بالأسابيع):',
    left: 'مدة الانتظار المقدرة من اليوم (بالأسابيع):',
    basis: 'بناءً على الإعارات السابقة في هذه المكتبة. قد تكون المدة الفعلية أقصر أو أطول.',
    range: { other: '{n}' },
    atMost: { other: 'حتى {n}' },
  },
  fa: {
    wait: 'زمان انتظار تقریبی برای رزرو:',
    left: 'زمان انتظار تقریبی از امروز:',
    basis: 'بر اساس امانت‌های گذشتهٔ این کتابخانه. انتظار واقعی ممکن است کوتاه‌تر یا طولانی‌تر باشد.',
    range: { other: '{n} هفته' },
    atMost: { other: 'حداکثر {n} هفته' },
  },
  hi: {
    wait: 'होल्ड के लिए अनुमानित प्रतीक्षा:',
    left: 'आज से अनुमानित प्रतीक्षा:',
    basis: 'इस पुस्तकालय के पिछले निर्गमों पर आधारित। वास्तविक प्रतीक्षा कम या अधिक हो सकती है।',
    range: { other: '{n} सप्ताह' },
    atMost: { other: 'अधिकतम {n} सप्ताह' },
  },
  'zh-Hant': {
    wait: '預約的估計等候時間：',
    left: '從今天起的估計等候時間：',
    basis: '根據本館過往的借閱紀錄。實際等候時間可能較短或較長。',
    range: { other: '{n} 週' },
    atMost: { other: '最多 {n} 週' },
  },
} satisfies Record<string, Texts>;

export type Language = keyof typeof TEXTS;
export const LANGUAGES = Object.keys(TEXTS) as Language[];

/** The page's own language, or English where there is no translation. */
export function languageOf(pageLanguage: string): Language {
  const tag = pageLanguage.toLowerCase();
  const page = tag === 'pt' ? 'pt-pt-' : `${tag}-`;
  return LANGUAGES.find((language) => page.startsWith(`${language.toLowerCase()}-`)) ?? 'en';
}

export function isRightToLeft(language: Language): boolean {
  return language === 'ar' || language === 'fa';
}

export function textsFor(language: Language): Texts {
  return TEXTS[language];
}

export function weeksText(language: Language, weeks: Weeks): string {
  const texts = textsFor(language);
  const [forms, number] =
    weeks.low === 0 ? [texts.atMost, String(weeks.high)] : [texts.range, `${String(weeks.low)}-${String(weeks.high)}`];
  const form = forms[new Intl.PluralRules(language).select(weeks.high)] ?? forms.other ?? '';
  // Without the isolate a right-to-left text would show 3-5 as 5-3.
  return form.replace('{n}', isRightToLeft(language) ? `\u2066${number}\u2069` : number);
}
