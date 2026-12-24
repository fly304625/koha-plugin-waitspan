package Koha::Plugin::Waitspan::Model;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use List::Util qw(max min);

use Koha::Plugin::Waitspan::Samples;

use constant {WINDOW_DAYS => 365, MIN_SAMPLES => 30,};

=head1 NAME

Koha::Plugin::Waitspan::Model - how long each step of a hold takes in this library

=head1 DESCRIPTION

Learns the steps of one cycle from history, per item type:

  loans       how long copies stay out while somebody queues for the title
  turnaround  from a return to the hold shelf, transport between libraries included
  shelf       how long a copy waits to be collected, and how often nobody comes
  pull        from placing a hold to the hold shelf when a copy was free

It also learns how often queueing holds are cancelled. Only events that had
ended before the given day are used, so a model for a past day can be tested
against what happened next.

=head1 METHODS

=head2 learn( { timeline, day, window, min_samples } )

=cut

sub learn {
    my ($class, $params) = @_;
    my $self = bless {
        timeline    => $params->{timeline},
        until       => $params->{day},
        from        => $params->{day} - ($params->{window} // WINDOW_DAYS),
        min_samples => $params->{min_samples} // MIN_SAMPLES,
        records     => {},
        samples     => {},
    }, $class;
    $self->_learn_steps;
    $self->_learn_cancel_rate;
    return $self;
}

=head2 samples( $step, $itemtype )

The L<Koha::Plugin::Waitspan::Samples> for a step, or undef when fewer
than C<min_samples> cases are known. "Not enough data" is an answer.

=cut

sub samples {
    my ($self, $step, $itemtype) = @_;
    my $samples = $self->{samples}{$step}{$itemtype // q{}}
        //= Koha::Plugin::Waitspan::Samples->new($self->{records}{$step}{$itemtype // q{}});
    return $samples->count >= $self->{min_samples} ? $samples : undef;
}

=head2 cancel_rate

Share of queueing holds that are cancelled per day.

=cut

sub cancel_rate { return shift->{cancel_rate} }

sub _in_window {
    my ($self, $day) = @_;
    return defined $day && $day >= $self->{from} && $day < $self->{until};
}

sub _learn_steps {
    my ($self) = @_;
    for my $event (@{$self->{timeline}->finished_steps}) {
        next if !$self->_in_window($event->{day});
        push @{$self->{records}{$event->{step}}{$event->{itemtype} // q{}}}, $event;
    }
    return;
}

sub _learn_cancel_rate {
    my ($self) = @_;
    my ($cancelled, $queue_days) = (0, 0);
    for my $hold (@{$self->{timeline}->holds}) {
        my $end = min($hold->{left_queue} // $self->{until}, $self->{until});
        $queue_days += max(0, $end - max($hold->{placed}, $self->{from}));
        $cancelled++ if !defined $hold->{waiting} && $self->_in_window($hold->{cancelled});
    }
    $self->{cancel_rate} = $queue_days ? $cancelled / $queue_days : 0;
    return;
}

1;
