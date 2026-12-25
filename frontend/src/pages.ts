// SPDX-License-Identifier: GPL-3.0-or-later
import { holdEstimates, titleEstimates } from './api';
import { isRightToLeft, languageOf, textsFor, weeksText, type Language, type Weeks } from './texts';

const PAGES = { record: recordPage, form: holdForm, holds: ownHolds };

/** Adds the estimates to whichever catalogue page this is, if the library shows them there. */
export async function showEstimates(page: Document): Promise<void> {
  const language = languageOf(page.documentElement.lang);
  const switchedOn = page.querySelector<HTMLElement>('script[data-waitspan]')?.dataset['waitspan']?.split(' ') ?? [];
  const shown = Object.entries(PAGES).filter(([name]) => switchedOn.includes(name));
  await Promise.all(shown.map(([, show]) => show(page, language)));
}

/** Record page: under the link for placing a hold. No link, no estimate. */
async function recordPage(page: Document, language: Language): Promise<void> {
  const link = page.querySelector<HTMLAnchorElement>('#opac-detail #action a.reserve');
  const biblio = Number(link && new URL(link.href).searchParams.get('biblionumber'));
  if (!link || !biblio) return;
  const weeks = (await titleEstimates([biblio])).get(biblio);
  if (!weeks) return;
  const box = page.createElement('div');
  box.style.paddingInline = getComputedStyle(link).paddingLeft; // in line with the links around it
  box.append(estimate(page, language, 'div', 'wait', weeks), basis(page, language));
  link.after(box);
}

/** The page for placing holds: one line for each title. */
async function holdForm(page: Document, language: Language): Promise<void> {
  const rows = [...page.querySelectorAll<HTMLElement>('#hold-request-form .holdrow')].flatMap((row) => {
    const biblio = Number(row.querySelector<HTMLInputElement>('input.single_bib')?.value);
    const list = row.querySelector('fieldset.rows > ul');
    return biblio && list ? [{ row, biblio, list }] : [];
  });
  if (!rows.length) return;
  const estimates = await titleEstimates(rows.map(({ biblio }) => biblio));
  for (const { row, biblio, list } of rows) {
    const weeks = estimates.get(biblio);
    if (!weeks) continue;
    const line = estimate(page, language, 'li', 'wait', weeks);
    line.append(basis(page, language));
    list.append(line);
    const update = () => {
      line.hidden = !isForNextCopyNow(row);
    };
    row.addEventListener('change', update);
    update();
  }
}

/** The estimate is for the next available copy from today, not for a chosen copy, type, group or later start. */
function isForNextCopyNow(row: HTMLElement): boolean {
  if (row.querySelector<HTMLInputElement>('input.selectspecific')?.checked) return false;
  const choices = row.querySelectorAll<HTMLSelectElement>('select[name="itemtype"], select[name^="item_group_id_"]');
  if ([...choices].some((choice) => choice.value !== '')) return false;
  const start = row.querySelector<HTMLInputElement>('input.holddatefrom');
  return !start || start.value === start.defaultValue;
}

/** The patron's own holds. The title cell is the one that stays visible on a narrow screen. */
async function ownHolds(page: Document, language: Language): Promise<void> {
  const rows = [...page.querySelectorAll<HTMLElement>('#opac-user #holdst tbody tr')];
  if (!rows.length) return;
  const estimates = await holdEstimates();
  for (const row of rows) {
    const hold = Number(row.querySelector<HTMLInputElement>('input[name="reserve_id"]')?.value);
    const weeks = estimates.get(hold);
    if (weeks) row.querySelector('td.title')?.append(estimate(page, language, 'p', 'left', weeks));
  }
}

function estimate(
  page: Document,
  language: Language,
  tag: 'div' | 'li' | 'p',
  label: 'wait' | 'left',
  weeks: Weeks,
): HTMLElement {
  const line = page.createElement(tag);
  line.className = 'waitspan';
  const name = page.createElement('span');
  name.className = 'label';
  name.textContent = textsFor(language)[label];
  setLanguage(line, language);
  const value = page.createElement('span');
  value.style.whiteSpace = 'nowrap';
  value.textContent = weeksText(language, weeks);
  line.append(name, ' ', value);
  return line;
}

function setLanguage(element: HTMLElement, language: Language): void {
  element.lang = language;
  element.dir = isRightToLeft(language) ? 'rtl' : 'ltr';
}

function basis(page: Document, language: Language): HTMLElement {
  const hint = page.createElement('div');
  hint.className = 'hint';
  setLanguage(hint, language);
  hint.textContent = textsFor(language).basis;
  return hint;
}
