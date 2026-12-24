package Koha::Plugin::Waitspan::Estimator;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use List::Util qw(any);

use constant {RUNS => 400, LOW => 0.1, HIGH => 0.9, NEVER => 9**9**9, WEEK => 7,};

=head1 NAME

Koha::Plugin::Waitspan::Estimator - a range for one hold

=head1 DESCRIPTION

Plays the queue forward many times. In each run every copy comes back after a
delay that really happened in this library, the holds ahead are served in
order, and the wait of our hold is noted. The range runs from the 10th to the
90th percentile of those waits, so about 8 out of 10 waits should fall inside.

=head1 METHODS

=head2 new( { model, runs, low, high } )

=cut

sub new {
    my ($class, $params) = @_;
    return bless {
        model => $params->{model},
        runs  => $params->{runs} // RUNS,
        low   => $params->{low}  // LOW,
        high  => $params->{high} // HIGH,
    }, $class;
}

=head2 estimate( { day, copies, ahead, itemtype, item } )

C<copies> comes from C<Timeline-E<gt>copies_on>, C<ahead> from
C<Timeline-E<gt>ahead_of>, both for C<day>. C<item> is set for a hold on one particular copy.

Returns C<< { low, median, high, idle } >> in days, or undef when there is too
little history or the wait has no visible end. C<idle> is true when a copy
stands on the open shelf and nobody is ahead.

=cut

sub estimate {
    my ($self, $params) = @_;

    my %steps    = map { $_ => $self->{model}->samples($_, $params->{itemtype}) } qw(loans turnaround shelf pull);
    my $copies   = $params->{copies};
    my @on_shelf = grep { $_->{state} eq 'free' } @{$copies};
    my @at_once
        = @{$params->{ahead}} ? () : grep { !defined $params->{item} || $_->{item} == $params->{item} } @on_shelf;
    my @needed = @at_once ? 'pull' : (qw(loans turnaround shelf), @on_shelf ? 'pull' : ());
    $copies = \@at_once if @at_once;
    return if !@{$copies} || any { !$steps{$_} } @needed;

    my @waits = sort { $a <=> $b } map { $self->_run({%{$params}, copies => $copies}, \%steps) } 1 .. $self->{runs};
    my %range = map  { $_->[0] => $waits[int($_->[1] * $#waits + 0.5)] }
        (['low', $self->{low}], ['median', 0.5], ['high', $self->{high}]);
    return $range{high} == NEVER ? undef : {%range, idle => @at_once ? 1 : 0};
}

=head2 in_weeks( $range )

The range as a patron would read it: whole weeks, rounded outwards.

=cut

sub in_weeks {
    my ($range) = @_;
    my $low     = int($range->{low} / WEEK);
    my $high    = int(($range->{high} + WEEK - 1) / WEEK);
    return {low => $low, high => $high > $low ? $high : $low + 1};
}

sub _run {
    my ($self, $params, $steps) = @_;

    my $ahead     = $params->{ahead};
    my $queue_age = @{$ahead} ? $params->{day} - $ahead->[0]{placed} : 0;
    my %ready     = map { $_->{item} => _first_ready($_, $steps, $queue_age) } @{$params->{copies}};
    my $rate      = $self->{model}->cancel_rate;

    for my $hold (@{$ahead}) {
        my $item = _next_copy(\%ready, $hold->{item_level} ? $hold->{item} : undef) // next;
        my $day  = $ready{$item};
        next if $day == NEVER;
        next if $rate && -log(1 - rand) / $rate < $day;
        my $shelf = $steps->{shelf}->draw;
        $ready{$item}
            = $day + $shelf->{days}
            + $steps->{turnaround}->draw->{days}
            + ($shelf->{ended_early} ? 0 : _new_loan($steps));
    }
    my $item = _next_copy(\%ready, $params->{item});
    return defined $item ? $ready{$item} : NEVER;
}

sub _next_copy {
    my ($ready, $only) = @_;
    return exists $ready->{$only} ? $only : undef if defined $only;
    my $best;
    for my $item (keys %{$ready}) {
        $best = $item if !defined $best || $ready->{$item} < $ready->{$best};
    }
    return $best;
}

# A loan that starts while others queue: only loans with demand from day 0.
sub _new_loan {
    my ($steps) = @_;
    my $loan = $steps->{loans}->draw_remaining(0) // $steps->{loans}->draw;
    return $loan->{days};
}

sub _first_ready {
    my ($copy, $steps, $queue_age) = @_;
    my ($state, $age) = @{$copy}{qw(state age)};

    # A copy that stood on the open shelf before the queue began is being
    # fetched; one that came back later is on its way to the next hold.
    if ($state eq 'free') {
        return $steps->{pull}->draw->{days} if !$queue_age;
        return $age >= $queue_age ? _remaining($steps->{pull}, $queue_age) : _remaining($steps->{turnaround}, $age);
    }
    if ($state eq 'shelf') {
        my $shelf = $steps->{shelf}->draw_remaining($age) // {days => $age, ended_early => 0};
        return $shelf->{days} - $age + $steps->{turnaround}->draw->{days}
            + ($shelf->{ended_early} ? 0 : _new_loan($steps));
    }
    return _remaining($steps->{loans}, $age) + $steps->{turnaround}->draw->{days};
}

sub _remaining {
    my ($samples, $age) = @_;
    my $case = $samples->draw_remaining($age);
    return $case ? $case->{days} - $age : NEVER;
}

1;
