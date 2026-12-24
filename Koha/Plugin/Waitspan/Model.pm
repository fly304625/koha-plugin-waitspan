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

=head2 new( { records_of, cancel_rate, min_samples } )

C<records_of-E<gt>( $step, $itemtype )> returns the cases known for a step.

=cut

sub new {
    my ($class, $params) = @_;
    return bless {
        records_of  => $params->{records_of},
        cancel_rate => $params->{cancel_rate} // 0,
        min_samples => $params->{min_samples} // MIN_SAMPLES,
        samples     => {},
    }, $class;
}

=head2 learn( { timeline, day, window, min_samples } )

=cut

sub learn {
    my ($class, $params) = @_;
    my %span    = (from => $params->{day} - ($params->{window} // WINDOW_DAYS), until => $params->{day});
    my $records = _steps($params->{timeline}, \%span);
    my $self    = $class->new({
        records_of  => sub { my ($step, $itemtype) = @_; return $records->{$itemtype}{$step} },
        cancel_rate => _cancel_rate($params->{timeline}, \%span),
        min_samples => $params->{min_samples},
    });
    $self->{records} = $records;
    return $self;
}

=head2 records

Everything learnt, C<{ itemtype =E<gt> { step =E<gt> [ records ] } }>. Steps with
fewer than C<min_samples> cases are left out.

=cut

sub records {
    my ($self) = @_;
    my %enough;
    for my $itemtype (keys %{$self->{records}}) {
        my $steps = $self->{records}{$itemtype};
        my @known = grep { @{$steps->{$_}} >= $self->{min_samples} } keys %{$steps};
        $enough{$itemtype} = {map { $_ => $steps->{$_} } @known} if @known;
    }
    return \%enough;
}

=head2 samples( $step, $itemtype )

The L<Koha::Plugin::Waitspan::Samples> for a step, or undef when fewer
than C<min_samples> cases are known. "Not enough data" is an answer.

=cut

sub samples {
    my ($self, $step, $itemtype) = @_;
    $itemtype //= q{};
    my $samples = $self->{samples}{$itemtype}{$step}
        //= Koha::Plugin::Waitspan::Samples->new($self->{records_of}->($step, $itemtype));
    return $samples->count >= $self->{min_samples} ? $samples : undef;
}

=head2 cancel_rate

Share of queueing holds that are cancelled per day.

=cut

sub cancel_rate { return shift->{cancel_rate} }

sub _within {
    my ($span, $day) = @_;
    return defined $day && $day >= $span->{from} && $day < $span->{until};
}

sub _steps {
    my ($timeline, $span) = @_;
    my %records;
    push @{$records{$_->{itemtype} // q{}}{$_->{step}}}, $_
        for grep { _within($span, $_->{day}) } @{$timeline->finished_steps};
    return \%records;
}

sub _cancel_rate {
    my ($timeline,  $span)       = @_;
    my ($cancelled, $queue_days) = (0, 0);
    for my $hold (@{$timeline->holds}) {
        my $end = min($hold->{left_queue} // $span->{until}, $span->{until});
        $queue_days += max(0, $end - max($hold->{placed}, $span->{from}));
        $cancelled++ if !defined $hold->{waiting} && _within($span, $hold->{cancelled});
    }
    return $queue_days ? $cancelled / $queue_days : 0;
}

1;
