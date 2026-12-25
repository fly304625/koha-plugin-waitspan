# Waitspan

**English** · [Svenska](README.sv.md) · [Українська](README.uk.md)

A Koha plugin that shows patrons how long they will probably wait for a hold,
as a range such as "3-5 weeks". In development: there is no release, and it has
been tried on invented data only.

## What patrons see

- **Record page:** the wait for a hold placed now, under the link for placing it.
- **Placing a hold:** the same for each title. The line disappears when the
  patron picks one particular copy, an item type, an item group or a later start.
- **Their own holds:** the rest of the wait, counted from today.

The text follows the language of the catalogue page.

## Languages

English, Swedish and Ukrainian are the main languages. German, Spanish,
French, Dutch, Polish, Portuguese (Brazil and Portugal), Finnish, Arabic,
Persian, Hindi and Traditional Chinese are drafts that no native speaker has
reviewed yet; Arabic and Persian are shown right to left. Every other language
gets English.

## Settings

The settings page opens in the language of the staff interface. Another one can
be chosen on the page and is remembered in a cookie in that browser. Libraries
choose:

- on which of the three pages patrons see the estimate;
- whether they see it where `OPACShowHoldQueueDetails` hides the queue (yes by default);
- how many past cases each step needs, from 30 (the default) to 1000;
- item types that never get an estimate.

Where there is nothing honest to say, nothing is shown: too little history, no
copy that can be lent, a suspended hold, or a nightly run that has not worked
for 30 days.

## How it works

Every night Koha's `plugins_nightly.pl` calls the plugin, which learns from the
library's own history. A page then asks the plugin's API, which joins what was
learnt with the queue and the copies as they are at that moment.

1. `History` reads loans, holds and copies. It never selects patron or staff numbers.
2. `Timeline` rebuilds the queue and the state of each copy on any day.
3. `Model` collects how long each step took in the past year, per item type:
   loan, return to hold shelf (transport included), time on the hold shelf,
   and fetching a free copy.
4. `Estimator` plays the queue forward many times with those durations. The
   range runs from the 10th to the 90th percentile.
5. `Backtest` estimates past holds as if it were the day they were placed, and
   `Calibration` widens the new ranges by the errors found.
6. `Storage` keeps the result in the plugin's own tables, and `Forecast`
   answers the page.

With fewer than 30 past cases for a step (the library can ask for more) there is
no estimate. Only `History` knows Koha's circulation tables; steps 2 to 5 work
with plain day numbers.

## Privacy

- The plugin's tables hold counts per item type ("a loan of 23 days: 14 times")
  and no patrons, staff, titles, copies or dates of single events.
- The list of own holds is answered only to the person logged in.
- The API gives whole weeks and never the length of the queue. Still, a long
  range lets patrons guess that a queue is long, even where
  `OPACShowHoldQueueDetails` hides it.
- Visitors who are not logged in get an answer only where `RESTPublicAPI` and
  `RESTPublicAnonymousRequests` are on.
- No requests to other servers, and nothing is written to Koha's own tables.

## Installation

There is no release to download yet. To try the plugin, build the package from
this repository with Node.js 22 or later:

    cd frontend && npm ci && npm run build
    scripts/build-kpz.sh  # run from the top directory, writes dist/waitspan-v0.0.1.kpz

1. The Koha server needs Koha 24.11 or later and `enable_plugins` set to 1 in
   `koha-conf.xml`.
2. Upload the `.kpz` file on the plugin page of Koha administration.
3. Restart Plack, so that Koha finds the plugin's API.
4. Let `plugins_nightly.pl` run once. Until then patrons see nothing.

## Development

Needs Node.js 22 or later and koha-testing-docker with this directory among its
plugins.

    cd frontend && npm ci && npm run lint && npm test && npm run build

Inside the container:

    dev/check.sh          # perltidy, perlcritic, unit tests
    cd /kohadevbox/koha && perl misc/devel/install_plugins.pl
    prove -I<this directory> <this directory>/t/db_dependent
    perl misc/cronjobs/plugins_nightly.pl

The generator writes an invented history to the database and refuses to run on
one with more than 200 real patrons.

    perl dev/generate_history.pl --test-database --seed 2
    dev/backtest.sh       # how often was the real wait inside the range?
    dev/scenarios.sh      # all scenarios, reports in results/

GitHub Actions runs the same checks, builds the `.kpz` and tests it inside Koha:
the development version, the two newest stable series and the oldest supported one.

## Known limits

- The history is synthetic. Its behaviour (early, late and renewed loans, extra
  copies, lost copies, transport, cancelled, suspended and uncollected holds)
  is invented, so the hit rates say nothing about a real library.
- Koha does not record when a past hold was suspended.
- Holds checked out without passing the hold shelf have no `waitingdate` and
  are left out of the check.
- With several item types on one title only the most common one counts.
- Circulation rules, closed days, hold groups and `decreaseLoanHighHolds` are
  not modelled.
