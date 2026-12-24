#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later
#
# Koha itself lends, returns, catches, transfers and cancels; then we check
# that the history is read back as it happened. Runs in a transaction.

use Modern::Perl;
use Test::More;

use Time::Fake;
use C4::Circulation qw(AddIssue AddReturn);
use C4::Reserves    qw(AddReserve ModReserveAffect);
use Koha::Database;
use Koha::DateUtils qw(dt_from_string);
use Koha::Holds;
use t::lib::Mocks;
use t::lib::TestBuilder;

use Koha::Plugin::Waitspan::History;
use Koha::Plugin::Waitspan::Timeline;

my $schema = Koha::Database->new->schema;
$schema->storage->txn_begin;
my $builder = t::lib::TestBuilder->new;
my $start   = time - 100 * 86_400;

t::lib::Mocks::mock_preference($_, 0) for qw(CirculationLog HoldsLog AutomaticItemReturn RealTimeHoldsQueue);
t::lib::Mocks::mock_preference('LocalHoldsPriority', 'None');

sub on_day { return Time::Fake->offset($start + shift() * 86_400) }

on_day(0);
my ($here, $there) = map { $builder->build_object({class => 'Koha::Libraries'})->branchcode } 1 .. 2;
my $category = $builder->build_object({class => 'Koha::Patron::Categories', value => {category_type => 'A'}});
my @patron   = map {
    $builder->build_object({
        class => 'Koha::Patrons',
        value => {branchcode => $here, categorycode => $category->categorycode, privacy => 1}
    })
} 0 .. 6;
t::lib::Mocks::mock_userenv({patron => $patron[0], branchcode => $here});
my $itemtype = $builder->build_object({class => 'Koha::ItemTypes', value => {notforloan => 0}})->itemtype;
my $biblio   = $builder->build_sample_biblio({itemtype => $itemtype});
my @item
    = map { $builder->build_sample_item({biblionumber => $biblio->biblionumber, library => $here, itype => $itemtype}) }
    1 .. 2;

my %hold;

sub place {
    my ($who) = @_;
    $hold{$who} = AddReserve({
        branchcode     => $here,
        borrowernumber => $patron[$who]->borrowernumber,
        biblionumber   => $biblio->biblionumber,
        priority       => 1 + Koha::Holds->search({biblionumber => $biblio->biblionumber, found => undef})->count,
    });
    return;
}

sub check_in {
    my ($item, $library, $who) = @_;
    AddReturn($item->barcode, $library);
    ModReserveAffect($item->itemnumber, $patron[$who]->borrowernumber, $library ne $here ? 1 : 0, $hold{$who});
    return;
}

AddIssue($patron[$_], $item[$_ - 1]->barcode) for 1 .. 2;
on_day(3);
place(3);
on_day(4);
place(4);
on_day(5);
place(5);
on_day(6);
place(6);
on_day(8);
Koha::Holds->find($hold{6})->cancel;
on_day(10);
check_in($item[0], $here, 3);
on_day(12);
AddIssue($patron[3], $item[0]->barcode);
on_day(15);
check_in($item[1], $there, 4);    # caught at the other library, sent here
on_day(17);
check_in($item[1], $here, 4);
on_day(25);
Koha::Holds->find($hold{4})->cancel;    # never collected
ModReserveAffect($item[1]->itemnumber, $patron[5]->borrowernumber, 0, $hold{5});
on_day(26);
AddIssue($patron[5], $item[1]->barcode);
Time::Fake->reset;

my $history  = Koha::Plugin::Waitspan::History->new({dbh => C4::Context->dbh});
my $timeline = Koha::Plugin::Waitspan::Timeline->new({map { $_ => $history->$_ } qw(loans holds items)});
my ($zero) = C4::Context->dbh->selectrow_array('SELECT TO_DAYS(?)', undef, dt_from_string->subtract(days => 100)->ymd);
my %seen   = map { $_->{id} => $_ } @{$timeline->holds};
my $number = $biblio->biblionumber;

sub copies {
    my ($day) = @_;
    my %copy = map { $_->{item} => "$_->{state} $_->{age}" } @{$timeline->copies_on($number, $zero + $day)};
    return [map { $copy{$_->itemnumber} } @item];
}

is($seen{$hold{3}}{waiting} - $zero,    10, 'a hold filled at once waits until the return');
is($seen{$hold{4}}{waiting} - $zero,    17, 'a transferred copy counts from its arrival');
is($seen{$hold{5}}{waiting} - $zero,    25, 'the next hold gets the uncollected copy');
is($seen{$hold{6}}{left_queue} - $zero, 8,  'a cancelled hold leaves the queue');
ok($seen{$hold{4}}{no_show}, 'an uncollected hold is recognised');
is($seen{$hold{3}}{shelf_end} - $zero, 12, 'the shelf time ends with the loan');

is(scalar @{$timeline->ahead_of($seen{$hold{5}}, $zero + 5)},  2, 'two holds ahead on the day it was placed');
is(scalar @{$timeline->ahead_of($seen{$hold{5}}, $zero + 11)}, 1, 'one after the first is served');
is(scalar @{$timeline->ahead_of($seen{$hold{5}}, $zero + 18)}, 0, 'none after the second');

is_deeply(copies(5),  ['loan 5',  'loan 5'],  'both copies out');
is_deeply(copies(11), ['shelf 1', 'loan 11'], 'one waiting to be collected');
is_deeply(copies(16), ['loan 4',  'free 1'],  'one on its way between libraries');
is_deeply(copies(26), ['loan 14', 'loan 0'],  'both out again');
is($timeline->free_since($item[1]->itemnumber, $zero + 25) - $zero, 25, 'uncollected copies are free again that day');

ok(!(grep {/borrower|patron|issuer/} map { keys %{$_} } @{$history->loans}, @{$history->holds}),
    'no patron or staff number is read');

$schema->storage->txn_rollback;
done_testing;
