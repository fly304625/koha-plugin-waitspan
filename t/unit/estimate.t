#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;
use Test::More;

use Koha::Plugin::Waitspan::Calibration;
use Koha::Plugin::Waitspan::Estimator;
use Koha::Plugin::Waitspan::Model;
use Koha::Plugin::Waitspan::Samples;
use Koha::Plugin::Waitspan::Timeline;

# 40 past titles, one copy each: lent on day 0, hold on day 5, back on day 20,
# on the hold shelf on day 21, collected on day 23, back on day 43.
sub library {
    my (%extra) = @_;
    my (@loans, @holds, @items);
    for my $n (1 .. 40) {
        push @items, {item => $n, biblio => $n, itemtype => 'BK', since => 0};
        push @loans, {item => $n, out => 0, in => 20}, {item => $n, out => 23, in => 43};
        push @holds,
            {
            id         => $n,
            biblio     => $n,
            item       => $n,
            item_level => 0,
            placed     => 5,
            waiting    => 21,
            closed     => 23,
            suspended  => 0
            };
    }
    push @loans, @{$extra{loans} // []};
    push @holds, @{$extra{holds} // []};
    push @items, @{$extra{items} // []};
    return Koha::Plugin::Waitspan::Timeline->new({loans => \@loans, holds => \@holds, items => \@items});
}

sub estimate {
    my ($timeline, $day, $ahead) = @_;
    my $model = Koha::Plugin::Waitspan::Model->learn({timeline => $timeline, day => $day});
    return Koha::Plugin::Waitspan::Estimator->new({model => $model, runs => 50})
        ->estimate({day => $day, itemtype => 'BK', copies => $timeline->copies_on(100, $day), ahead => $ahead // []});
}

my @new = (items => [{item => 100, biblio => 100, itemtype => 'BK', since => 0}]);

subtest 'one copy out, nobody ahead' => sub {
    my $range = estimate(library(@new, loans => [{item => 100, out => 90}]), 100);
    is_deeply(
        $range,
        {low => 11, median => 11, high => 11, idle => 0},
        'the rest of a 20-day loan plus one day of turnaround'
    );
};

subtest 'nothing from the future is used' => sub {
    my $late = library(@new, loans => [{item => 100, out => 90}, map { {item => $_, out => 95, in => 300} } 1 .. 40]);
    is(estimate($late, 100)->{high}, 11, 'loans that end after the day asked about change nothing');
};

subtest 'too little history' => sub {
    is(estimate(library(@new, loans => [{item => 100, out => 9}]), 10), undef, 'no estimate instead of a guess');
    is(estimate(library(), 100), undef, 'no estimate for a title without copies');
};

subtest 'a copy on the open shelf' => sub {
    my @pulled = map { {
        id         => 500 + $_,
        biblio     => $_,
        item       => $_,
        item_level => 0,
        placed     => 60,
        waiting    => 62,
        closed     => 63,
        suspended  => 0
    } } 1 .. 40;
    my $timeline = library(@new, holds => \@pulled);
    is_deeply(estimate($timeline, 100), {low => 2, median => 2, high => 2, idle => 1}, 'only the time to fetch it');
};

subtest 'a copy kept longer than any before' => sub {
    is(estimate(library(@new, loans => [{item => 100, out => 50}]), 100), undef, 'no visible end, no estimate');
};

subtest 'remaining time depends on the age' => sub {
    my $samples = Koha::Plugin::Waitspan::Samples->new([{days => 5}, {days => 30, onset => 10}]);
    is(scalar @{$samples->candidates(4)},  1,     'the record without demand yet is left out');
    is(scalar @{$samples->candidates(12)}, 1,     'the finished one is left out');
    is($samples->draw_remaining(30),       undef, 'nothing lasted longer than 30 days');
};

subtest 'weeks are rounded outwards' => sub {
    my $weeks = \&Koha::Plugin::Waitspan::Estimator::in_weeks;
    is_deeply($weeks->({low => 13, high => 15}), {low => 1, high => 3}, 'both ends');
    is_deeply($weeks->({low => 14, high => 14}), {low => 2, high => 3}, 'never an empty range');
};

subtest 'calibration' => sub {
    my $class = 'Koha::Plugin::Waitspan::Calibration';
    my $case  = {idle => 0, ahead => 1, range => {low => 9, median => 14, high => 19}};
    my $learn = sub {
        return $class->learn([map { +{%{$case}, days => $_[0], open => $_[1]} } 1 .. 40]);
    };
    is_deeply($learn->(15)->widen($case), $case->{range}, 'good ranges stay as they are');
    is($learn->(39)->widen($case)->{high}, 39,    'waits that ran twice as long stretch the upper end');
    is($learn->(4)->widen($case)->{low},   4,     'short waits lower the lower end');
    is($learn->(5, 1)->widen($case),       undef, 'undecided waits prove nothing');
};

done_testing;
