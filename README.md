# Waitspan: calculation prototype

Estimates how long a patron will wait for a hold in Koha, as a range. This is
a prototype of the calculation only. It has no user interface, cannot be
installed as a plugin yet, and has been tried on invented data only.

## How it works

1. `History` reads loans, holds and copies. It never selects patron or staff numbers.
2. `Timeline` rebuilds the queue and the state of each copy on any day.
3. `Model` collects how long each step took in the past year, per item type:
   loan, return to hold shelf (transport included), time on the hold shelf,
   and fetching a free copy.
4. `Estimator` plays the queue forward many times with those durations. The
   range runs from the 10th to the 90th percentile.
5. `Calibration` compares earlier ranges with what then happened and widens
   the new ones accordingly.

With fewer than 30 past cases for a step there is no estimate. Only `History`
knows Koha's tables; the other modules work with plain day numbers.

## Trying it in koha-testing-docker

The generator writes to the database and refuses to run on one with more than
200 real patrons.

    perl dev/generate_history.pl --test-database --seed 2
    dev/backtest.sh
    dev/scenarios.sh      # all scenarios, about 5 minutes, reports in results/
    dev/check.sh          # perltidy, perlcritic, unit tests
    cd /kohadevbox/koha && prove -I<this directory> <this directory>/t/db_dependent

## Known limits

- The history is synthetic. Its behaviour (early, late and renewed loans, extra
  copies, lost copies, transport, cancelled, suspended and uncollected holds)
  is invented, so the hit rates say nothing about a real library.
- Koha does not record when a past hold was suspended.
- Holds checked out without passing the hold shelf have no `waitingdate` and
  are left out of the check.
- Closed days, item types mixed on one title, hold groups and
  `decreaseLoanHighHolds` are not modelled.
