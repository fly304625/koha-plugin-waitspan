package Backtest;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use Koha::Plugin::Waitspan::Calibration;
use Koha::Plugin::Waitspan::Estimator;
use Koha::Plugin::Waitspan::Model;

use constant {RELEARN_DAYS => 7, MONTH => 30, OLDEST => 545, NEWEST => 180,};

=head1 NAME

Backtest - estimates past holds as if it were the day they were placed

=head1 METHODS

=head2 new( { timeline, runs, window } )

=cut

sub new {
    my ($class, $params) = @_;
    return bless {%{$params}, estimator => {}}, $class;
}

=head2 check( $hold, $last_day )

Estimates one past hold with nothing but what was known on the day it was
placed, and adds what really happened up to C<$last_day>:

  outcome  waited (reached the hold shelf), cancelled, open, or unknown
  days     the real wait, or how long the hold had queued when it ended

=cut

sub check {
    my ($self, $hold, $last_day) = @_;
    my $timeline = $self->{timeline};
    my $day      = $hold->{placed};
    my $copies   = $timeline->copies_on($hold->{biblio}, $day);
    my $ahead    = $timeline->ahead_of($hold, $day);
    my ($known)  = grep {defined} map { $timeline->item($_->{item}) } @{$copies};

    my $range = $known && $self->_estimator($day)->estimate({
        day      => $day,
        copies   => $copies,
        ahead    => $ahead,
        itemtype => $known->{itemtype},
        item     => $hold->{item_level} ? $hold->{item} : undef,
    });
    my $outcome
        = defined $hold->{waiting}   ? 'waited'
        : defined $hold->{cancelled} ? 'cancelled'
        : defined $hold->{closed}    ? 'unknown'
        :                              'open';
    return {
        id       => $hold->{id},
        ahead    => scalar @{$ahead},
        copies   => scalar @{$copies},
        idle     => $range ? $range->{idle}     : 0,
        itemtype => $known ? $known->{itemtype} : undef,
        range    => $range || undef,
        outcome  => $outcome,
        placed   => $day,
        days     => ($hold->{left_queue} // $last_day) - $day,
    };
}

=head2 calibrate( \@checks, $from )

Widens the range of every check placed on or after C<$from> with what was
known by then: holds placed 6 to 18 months earlier, whose waits were mostly
over. Returns those checks.

=cut

sub calibrate {
    my ($checks, $from) = @_;
    my (%calibration, @calibrated);
    for my $check (grep { $_->{placed} >= $from } @{$checks}) {
        my $day = $check->{placed} - ($check->{placed} - $from) % MONTH;
        $calibration{$day} //= Koha::Plugin::Waitspan::Calibration->learn(_cases($checks, $day));
        push @calibrated, {%{$check}, range => $check->{range} && $calibration{$day}->widen($check)};
    }
    return @calibrated;
}

# Past checks as they looked on $day.
sub _cases {
    my ($checks, $day) = @_;
    my @cases;
    for my $check (@{$checks}) {
        next if !$check->{range} || $check->{placed} < $day - OLDEST || $check->{placed} >= $day - NEWEST;
        next if $check->{outcome} eq 'unknown';
        my $known = $check->{placed} + $check->{days} < $day;
        next if $known && $check->{outcome} eq 'cancelled';
        push @cases, {%{$check}, $known ? () : (days => $day - $check->{placed}, open => 1)};
    }
    return \@cases;
}

# The plugin would learn every night; once a week is close enough and faster.
sub _estimator {
    my ($self, $day) = @_;
    my $learned = $day - $day % RELEARN_DAYS;
    return $self->{estimator}{$learned} //= Koha::Plugin::Waitspan::Estimator->new({
        runs  => $self->{runs},
        model => Koha::Plugin::Waitspan::Model->learn(
            {timeline => $self->{timeline}, day => $learned, window => $self->{window}}
        ),
    });
}

1;
