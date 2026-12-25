package Koha::Plugin::Waitspan::Forecast;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use List::Util qw(first);

use Koha::Plugin::Waitspan::Estimator;
use Koha::Plugin::Waitspan::History;
use Koha::Plugin::Waitspan::Timeline;

use constant {MAX_AGE => 30, RECENT => 365};

=head1 NAME

Koha::Plugin::Waitspan::Forecast - the wait for a hold, from today

=head1 DESCRIPTION

Joins what the nightly run has learnt with the queue and the copies as they
are at this moment. Every answer is C<{ low, high }> in whole weeks, or undef
where there is nothing honest to say: too little history, no copy that can be
lent, an item type the library has excluded, or a nightly run that has not worked for C<MAX_AGE> days.

=head1 METHODS

=head2 new( { dbh, learnt, config } )

C<learnt> comes from C<Storage-E<gt>load> and may be undef.

=cut

sub new {
    my ($class, $params) = @_;
    my $self = bless {dbh => $params->{dbh}, config => $params->{config}, timeline => {}}, $class;
    $self->{today} = Koha::Plugin::Waitspan::History->new({dbh => $params->{dbh}})->today;
    my $learnt = $params->{learnt};
    if ($learnt && $self->{today} - $learnt->{day} <= MAX_AGE) {
        $self->{calibration} = $learnt->{calibration};
        $self->{estimator}   = Koha::Plugin::Waitspan::Estimator->new({model => $learnt->{model}});
    }
    return $self;
}

=head2 for_title( $biblionumber )

The wait for a hold placed now on the next available copy.

=cut

sub for_title {
    my ($self, $biblio) = @_;
    return $self->_weeks({biblio => $biblio, now => 1});
}

=head2 for_hold( $reserve_id, $biblionumber )

The rest of the wait for a hold in the queue. Undef also for a hold that is
suspended, starts later, already has its copy or takes only some copies.

=cut

sub for_hold {
    my ($self, $id, $biblio) = @_;
    return if !$self->{estimator};
    my $hold = first { $_->{id} == $id } @{$self->_timeline($biblio)->holds};
    return if !$hold || !$hold->{priority} || $hold->{suspended} || $hold->{limited};
    return if $hold->{placed} > $self->{today};
    return $self->_weeks({%{$hold}, now => 1});
}

sub _weeks {
    my ($self, $hold) = @_;
    return if !$self->{estimator};
    my $situation = $self->_timeline($hold->{biblio})->situation($hold, $self->{today}) // return;
    return if $self->{config}->excludes($situation->{itemtype});
    my $range  = $self->{estimator}->estimate({%{$situation}, seed => $hold->{biblio}}) // return;
    my $honest = $self->{calibration}
        ->widen({range => $range, idle => $range->{idle}, ahead => scalar @{$situation->{ahead}}});
    return $honest && Koha::Plugin::Waitspan::Estimator::in_weeks($honest);
}

sub _timeline {
    my ($self, $biblio) = @_;
    return $self->{timeline}{$biblio} //= do {
        my $history = Koha::Plugin::Waitspan::History->new(
            {dbh => $self->{dbh}, biblio => $biblio, since => $self->{today} - RECENT});
        Koha::Plugin::Waitspan::Timeline->new({map { $_ => $history->$_ } qw(loans holds items)});
    };
}

1;
