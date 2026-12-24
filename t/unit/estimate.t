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

subtest 'the queue as it stands now' => sub {
    my @queue
        = map { {id => $_->[0], biblio => 100, placed => 90, suspended => $_->[2], priority => $_->[1]} } [901, 3, 0],
        [902, 1, 0], [903, 2, 1], [904, 4, 0];
    my $timeline = library(@new, holds => \@queue);
    my $ids      = sub {
        return [map { $_->{id} } @{$timeline->ahead_of($_[0], 100)}];
    };
    is_deeply($ids->({biblio => 100, now => 1}), [902, 901, 904], 'a new hold goes last, suspended ones do not count');
    is_deeply($ids->({%{$queue[0]}, now => 1}),  [902],           'an older hold moved up by staff is ahead');
    is_deeply($ids->($queue[1]),                 [901],           'on a past day the older hold goes first');
};

subtest 'copies of several item types' => sub {
    my $timeline = library(
        items => [
            map { {item => $_->[0], biblio => 100, itemtype => $_->[1], since => 0} } [100, 'BK'],
            [101, 'BK'],
            [102, 'REF']
        ]
    );
    my $situation = $timeline->situation({biblio => 100, now => 1}, 100);
    is($situation->{itemtype}, 'BK', 'the most common type counts');
    is_deeply([map { $_->{item} } @{$situation->{copies}}], [100, 101], 'and only its copies');
    my $one = $timeline->situation({biblio => 100, item_level => 1, item => 102, now => 1}, 100);
    is($one->{itemtype}, 'REF', 'a hold on one copy follows that copy');
    is($timeline->situation({biblio => 100, item_level => 1, item => 777, now => 1}, 100), undef,
        'a copy that is gone');
    is($timeline->situation({biblio => 555, now => 1}, 100), undef, 'a title without copies');
};

subtest 'the same question gets the same answer' => sub {
    my @varied = map { {item => $_, out => 60, in => 61 + $_} } 1 .. 30;
    my @asked
        = map { {id => 700 + $_, biblio => $_, placed => 60, closed => 99, cancelled => 99, suspended => 0} } 1 .. 30;
    my $timeline = library(@new, loans => [@varied, {item => 100, out => 98}], holds => \@asked);
    my $first    = estimate($timeline, 100);
    cmp_ok($first->{low}, '<', $first->{high}, 'a real range');
    is_deeply(estimate($timeline, 100), $first, 'twice the same');
};

done_testing;
