#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later
#
# How often does the real wait fall inside the estimated range?
# Reads the history of this Koha, prints totals only and writes nothing.

use Modern::Perl;

use FindBin qw($Bin);
use lib "$Bin/..";

use Getopt::Long qw(GetOptions);
use JSON::PP;
use List::Util qw(max min sum0);
use C4::Context;
use Koha::Plugin::Waitspan::Backtest;
use Koha::Plugin::Waitspan::Calibration;
use Koha::Plugin::Waitspan::Estimator;
use Koha::Plugin::Waitspan::History;
use Koha::Plugin::Waitspan::Timeline;

use constant {
    MONTH  => 30,
    K      => 5,                                                           # smaller groups are not printed
    PERIOD => {BK => 28, MU => 7},                                         # loan rules of the synthetic library
    GROUPS => [[0, 0], [1, 2], [3, 5], [6, 10], [11, 20], [21, 10_000]],
};

my %option = (from => 545, to => 180, runs => 400, window => 365, share => '0/1', history => 0);
GetOptions(\%option, 'from=i', 'to=i', 'runs=i', 'window=i', 'share=s', 'history=i', 'json', 'merge')
    or die "Unknown option\n";

my @found = $option{merge} ? map { @{decode_json($_)} } <> : run();
if ($option{json}) {
    print encode_json(\@found), "\n";
}
else {
    my $start = max(map { $_->{placed} } @found) - ($option{from} - $option{to}) + 1;
    say "BEFORE CALIBRATION\n";
    report(grep { $_->{placed} >= $start } @found);
    say "\nAFTER CALIBRATION\n";
    report(calibrate(\@found, $start));
}

sub run {
    my $history = Koha::Plugin::Waitspan::History->new({dbh => C4::Context->dbh});
    my $today   = $history->today;
    my ($loans, $holds) = ($history->loans, $history->holds);
    if ($option{history}) {    # as if older rows had been purged by cleanup_database.pl
        my $oldest = $today - $option{from} - $option{history};
        @{$loans} = grep { !defined $_->{in}     || $_->{in} >= $oldest } @{$loans};
        @{$holds} = grep { !defined $_->{closed} || $_->{closed} >= $oldest } @{$holds};
    }
    my $timeline = Koha::Plugin::Waitspan::Timeline->new({loans => $loans, holds => $holds, items => $history->items});
    my $backtest = Koha::Plugin::Waitspan::Backtest->new(
        {timeline => $timeline, runs => $option{runs}, window => $option{window}});
    my ($part, $parts) = split m{/}, $option{share};
    return map { $backtest->check($_, $today) } grep {
        $_->{placed} >= $today - 2 * $option{from}    # the older half only feeds the calibration
            && $_->{placed} < $today - $option{to} && $_->{id} % $parts == $part
    } @{$timeline->holds};
}

# Widens the range of every check placed on or after $from with what was known by then.
sub calibrate {
    my ($checks, $from) = @_;
    my (%calibration, @calibrated);
    for my $check (grep { $_->{placed} >= $from } @{$checks}) {
        my $day = $check->{placed} - ($check->{placed} - $from) % MONTH;
        $calibration{$day}
            //= Koha::Plugin::Waitspan::Calibration->learn(Koha::Plugin::Waitspan::Backtest::cases($checks, $day));
        push @calibrated, {%{$check}, range => $check->{range} && $calibration{$day}->widen($check)};
    }
    return @calibrated;
}

sub report {
    my (@all)  = @_;
    my @known  = grep { $_->{range} } @all;
    my @waited = grep { $_->{outcome} eq 'waited' } @known;

    printf "Holds checked: %d, with an estimate: %d (%.1f%%)\n", scalar @all, scalar @known, 100 * @known / @all;
    my %outcome;
    $outcome{$_->{outcome}}++ for @known;
    say 'What happened to them: ', join ', ', map {"$_ $outcome{$_}"} sort keys %outcome;

    say "\nHolds that reached the hold shelf";
    say
        '  holds ahead         n  inside(days)  inside(weeks)  sooner  later  width(weeks)  real median  | rule of thumb: median error  ours';
    line('all',       @waited);
    line('copy free', grep { $_->{idle} } @waited);
    for my $group (@{+GROUPS}) {
        my ($low, $high) = @{$group};
        my $name = $low == $high ? $low : $high == 10_000 ? "$low+" : "$low-$high";
        line($name, grep { !$_->{idle} && $_->{ahead} >= $low && $_->{ahead} <= $high } @waited);
    }
    line('wait over 8 weeks', grep { $_->{days} > 56 } @waited);

    # Cancelled and open holds whose upper limit had already passed are certain misses.
    my @late = grep { $_->{outcome} =~ /cancelled|open/ && $_->{days} > weeks($_)->{high} * 7 } @known;
    my $in   = grep { inside_weeks($_) } @waited;
    printf "\nCounting the %d cancelled or open holds that had outwaited their range as misses: %.1f%% inside\n",
        scalar @late, 100 * $in / (@waited + @late);
    return;
}

sub line {
    my ($name, @checks) = @_;
    return if @checks < K;
    my $n = @checks;
    printf "  %-17s %5d  %11.1f%%  %12.1f%%  %5.1f%%  %4.1f%%  %12.1f  %11d  | %26d  %4d\n", $name, $n,
        100 * (grep { $_->{days} >= $_->{range}{low} && $_->{days} <= $_->{range}{high} } @checks) / $n,
        100 * (grep { inside_weeks($_) } @checks) / $n,
        100 * (grep { $_->{days} < weeks($_)->{low} * 7 } @checks) / $n,
        100 * (grep { $_->{days} > weeks($_)->{high} * 7 } @checks) / $n,
        sum0(map { weeks($_)->{high} - weeks($_)->{low} } @checks) / $n, median(map { $_->{days} } @checks),
        median(map { abs($_->{days} - thumb($_)) } @checks),
        median(map { abs($_->{days} - $_->{range}{median}) } @checks);
    return;
}

sub weeks {
    my ($check) = @_;
    return Koha::Plugin::Waitspan::Estimator::in_weeks($check->{range});
}

sub inside_weeks {
    my ($check) = @_;
    my $weeks = weeks($check);
    return $check->{days} >= $weeks->{low} * 7 && $check->{days} <= $weeks->{high} * 7;
}

# Queue length times loan period, shared between the copies (bugs 13209, 29947).
sub thumb {
    my ($check) = @_;
    return 0 if $check->{idle};
    return ($check->{ahead} + 1) * PERIOD->{$check->{itemtype}} / max(1, $check->{copies});
}

sub median {
    my (@values) = @_;
    my @sorted = sort { $a <=> $b } @values;
    return $sorted[$#sorted / 2];
}
