package Koha::Plugin::Waitspan::Backtest;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use Koha::Plugin::Waitspan::Estimator;
use Koha::Plugin::Waitspan::Model;

use constant {RELEARN_DAYS => 7, OLDEST => 545, NEWEST => 180,};

=head1 NAME

Koha::Plugin::Waitspan::Backtest - estimates past holds as if it were the day they were placed

=head1 DESCRIPTION

The honesty check: what would the estimate have been, and what happened then?
The nightly run learns from it how far to widen the ranges.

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
    my $timeline  = $self->{timeline};
    my $day       = $hold->{placed};
    my $situation = $timeline->situation($hold, $day);
    my $range     = $situation && $self->_estimator($day)->estimate({%{$situation}, seed => $hold->{id}});
    my $outcome
        = defined $hold->{waiting}   ? 'waited'
        : defined $hold->{cancelled} ? 'cancelled'
        : defined $hold->{closed}    ? 'unknown'
        :                              'open';
    return {
        id       => $hold->{id},
        ahead    => $situation ? scalar @{$situation->{ahead}}  : 0,
        copies   => $situation ? scalar @{$situation->{copies}} : 0,
        itemtype => $situation ? $situation->{itemtype}         : undef,
        idle     => $range     ? $range->{idle}                 : 0,
        range    => $range || undef,
        outcome  => $outcome,
        placed   => $day,
        days     => ($hold->{left_queue} // $last_day) - $day,
    };
}

=head2 cases( \@checks, $day )

What was known of those checks on C<$day>, for C<Calibration-E<gt>learn>: only holds
placed 6 to 18 months earlier, whose waits were mostly over.

=cut

sub cases {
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
