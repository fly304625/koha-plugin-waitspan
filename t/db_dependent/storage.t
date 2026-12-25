#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later
#
# What the nightly run saves is what the catalogue reads. Works on temporary
# copies of the plugin's tables.

use Modern::Perl;
use Test::More;

use C4::Context;
use Koha::Plugins;

plan skip_all => 'Koha plugins are not enabled' unless C4::Context->config('enable_plugins');

use Koha::Plugin::Waitspan;
use Koha::Plugin::Waitspan::Calibration;
use Koha::Plugin::Waitspan::Model;
use Koha::Plugin::Waitspan::Storage;
use Koha::Plugin::Waitspan::Timeline;

Koha::Plugins->new->InstallPlugins;
my $plugin = Koha::Plugin::Waitspan->new;
my $dbh    = C4::Context->dbh;
my %tables = map { $_ => "waitspan_test_$_" } qw(steps factors summary);
$dbh->do("CREATE TEMPORARY TABLE $tables{$_} LIKE " . $plugin->get_qualified_table_name($_)) for sort keys %tables;
my $storage = Koha::Plugin::Waitspan::Storage->new({dbh => $dbh, tables => \%tables});

is($storage->load, undef, 'nothing before the first nightly run');

# 40 loans of 20 or 21 days with a hold from day 5, and 3 of a rare item type.
my (@loans, @holds, @items);
for my $n (1 .. 43) {
    push @items, {item => $n, biblio => $n, itemtype => $n > 40 ? 'RARE' : 'BK', since => 0};
    push @loans, {item => $n, out    => 0, in => 20 + $n % 2};
    push @holds, {id   => $n, biblio => $n, placed => 5, cancelled => 30, closed => 30, suspended => 0};
}
my $timeline = Koha::Plugin::Waitspan::Timeline->new({loans => \@loans, holds => \@holds, items => \@items});
my $model    = Koha::Plugin::Waitspan::Model->learn({timeline => $timeline, day => 100});
my $day      = $dbh->selectrow_array('SELECT TO_DAYS(CURDATE())');

for my $run (1 .. 2) {
    $storage->save({
        day         => $day,
        model       => $model,
        calibration => Koha::Plugin::Waitspan::Calibration->new({idle => {low => 0.5, high => 2}}),
    });
}
my $learnt = $storage->load;
my $row    = $dbh->selectall_arrayref("SELECT itemtype, step, days, onset, cases FROM $tables{steps} ORDER BY days");
is_deeply($row, [['BK', 'loans', 20, 5, 20], ['BK', 'loans', 21, 5, 20]], 'counts only, nothing from rare item types');
is($learnt->{day}, $day, 'the day');
is($learnt->{model}->samples('loans', 'BK')->count, 40,    'as many cases as were saved');
is($learnt->{model}->samples('loans', 'RARE'),      undef, 'too few cases stay unknown');
cmp_ok(abs($learnt->{model}->cancel_rate - $model->cancel_rate), '<', 1e-9, 'the share of cancelled holds');
is($storage->load(41)->{model}->samples('loans', 'BK'), undef, 'the library may ask for more cases');
is_deeply(
    $learnt->{calibration}->widen({idle => 1, ahead => 0, range => {low => 9, high => 9}}),
    {low => 4, high => 19},
    'the widening'
);

done_testing;
