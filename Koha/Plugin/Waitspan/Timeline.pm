package Koha::Plugin::Waitspan::Timeline;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use List::Util qw(first min max);

=head1 NAME

Koha::Plugin::Waitspan::Timeline - what the library looked like on a given day

=head1 DESCRIPTION

Koha does not keep the queue position a hold started with, nor the state of
the copies on a past day. This module rebuilds both from the dates of loans
and holds. It answers only with what was already known on the day asked about.
Knows nothing about Koha.

=head1 METHODS

=head2 new( { loans =E<gt> [], holds =E<gt> [], items =E<gt> [] } )

Takes the rows from L<Koha::Plugin::Waitspan::History>.

=cut

sub new {
    my ($class, $params) = @_;

    my $self = bless {
        items_of => {},
        item     => {},
        loans_of => {},
        holds_of => {},
        waits_on => {},
        holds    => [sort { $a->{id} <=> $b->{id} } @{$params->{holds}}],
    }, $class;

    for my $item (@{$params->{items}}) {
        $self->{item}{$item->{item}} = $item;
        push @{$self->{items_of}{$item->{biblio}}}, $item;
    }
    push @{$self->{loans_of}{$_->{item}}}, $_ for sort { $a->{out} <=> $b->{out} } @{$params->{loans}};
    for my $hold (@{$self->{holds}}) {
        push @{$self->{holds_of}{$hold->{biblio}}}, $hold;
        push @{$self->{waits_on}{$hold->{item}}},   $hold if $hold->{item} && defined $hold->{waiting};
    }
    @{$_} = sort { $a->{waiting} <=> $b->{waiting} } @{$_} for values %{$self->{waits_on}};
    for my $hold (@{$self->{holds}}) {
        $hold->{left_queue} = $hold->{waiting} // $hold->{cancelled} // $hold->{closed};
        $self->_set_shelf_end($hold) if $hold->{item} && defined $hold->{waiting};
    }
    return $self;
}

=head2 holds

All holds, oldest first. C<left_queue> is the day the hold stopped queueing;
C<shelf_end> and C<no_show> tell how the time on the hold shelf ended.

=cut

sub holds {
    my ($self) = @_;
    return $self->{holds};
}

=head2 item( $itemnumber ), loans_of( $itemnumber )

=cut

sub item {
    my ($self, $itemnumber) = @_;
    return $self->{item}{$itemnumber};
}

sub loans_of {
    my ($self, $itemnumber) = @_;
    return $self->{loans_of}{$itemnumber} // [];
}

=head2 situation( $hold, $day )

What C<Estimator-E<gt>estimate> needs to know about a hold on C<$day>:
C<< { day, copies, ahead, itemtype, item } >>, or undef when no copy can be
lent. With copies of several item types only the most common one counts,
because the steps are learnt per item type.

=cut

sub situation {
    my ($self, $hold, $day) = @_;
    my $item = $hold->{item_level} ? $hold->{item} : undef;
    my %copies;
    push @{$copies{$self->{item}{$_->{item}}{itemtype} // q{}}}, $_ for @{$self->copies_on($hold->{biblio}, $day)};
    my ($itemtype)
        = defined $item
        ? grep { exists $copies{$_} } $self->{item}{$item}
            ? $self->{item}{$item}{itemtype} // q{}
            : ()
        : sort { @{$copies{$b}} <=> @{$copies{$a}} || $a cmp $b } keys %copies;
    return if !defined $itemtype;
    return {
        day      => $day,
        copies   => $copies{$itemtype},
        ahead    => $self->ahead_of($hold, $day),
        itemtype => $itemtype,
        item     => $item,
    };
}

=head2 ahead_of( $hold, $day )

Holds of the same title that are served earlier and still queue on C<$day>, in
the order of the queue. A hold that left the queue on that very day counts as
gone. Koha keeps the C<priority> of current holds only: with C<now> set in
C<$hold> the queue is taken as it stands, otherwise older holds go first.

=cut

sub ahead_of {
    my ($self, $hold, $day) = @_;
    my $order    = $hold->{now} ? 'priority' : 'id';
    my @queueing = grep { !$_->{suspended} && _queueing($_, $day) } @{$self->{holds_of}{$hold->{biblio}} // []};
    my @ahead = grep { defined $_->{$order} && (!defined $hold->{$order} || $_->{$order} < $hold->{$order}) } @queueing;
    return [sort { $a->{$order} <=> $b->{$order} } @ahead];
}

=head2 first_demand( $biblio, $from, $to )

The first day in the span on which somebody was queueing for the title, or undef.

=cut

sub first_demand {
    my ($self, $biblio, $from, $to) = @_;
    my @days
        = map { max($_->{placed}, $from) }
        grep  { $_->{placed} <= $to && (!defined $_->{left_queue} || $_->{left_queue} > $from) }
        @{$self->{holds_of}{$biblio} // []};
    return min(@days);
}

=head2 copies_on( $biblio, $day )

State of each copy that could be lent on C<$day>: C<< { item, state, age } >>.
C<state> is C<loan>, C<shelf> (waiting for the patron it was caught for) or
C<free>; C<age> is the number of days it has lasted.

=cut

sub copies_on {
    my ($self, $biblio, $day) = @_;
    my @items = @{$self->{items_of}{$biblio} // []};
    my @there = grep { $_->{since} <= $day && (!defined $_->{until} || $_->{until} > $day) } @items;
    return [map { $self->_copy_on($_, $day) } @there];
}

=head2 free_since( $itemnumber, $day )

The day the copy last came back before or on C<$day>: from a loan, from the
hold shelf without being collected, or new to the library.

=cut

sub free_since {
    my ($self, $itemnumber, $day) = @_;
    my @ends = map { $_->{in} } grep { defined $_->{in} && $_->{in} <= $day } @{$self->loans_of($itemnumber)};
    push @ends,
        map { $_->{shelf_end} }
        grep { $_->{no_show} && $_->{shelf_end} <= $day } @{$self->{waits_on}{$itemnumber} // []};
    push @ends, $self->{item}{$itemnumber}{since} if !@ends;
    return max(@ends);
}

=head2 finished_steps

Every step of a hold cycle that has ended, for
L<Koha::Plugin::Waitspan::Model> to learn from:
C<< { step, itemtype, day, days, onset, ended_early } >>. C<day> is the day it
ended, C<days> how long it took.

=cut

sub finished_steps {
    my ($self) = @_;
    return $self->{finished_steps} //= [$self->_finished_loans, map { $self->_finished_hold_steps($_) } $self->_served];
}

sub _served {
    my ($self) = @_;
    return grep { defined $_->{waiting} && $_->{item} && $self->{item}{$_->{item}} } @{$self->{holds}};
}

# Only loans of titles somebody was queueing for.
sub _finished_loans {
    my ($self) = @_;
    my @steps;
    for my $item (values %{$self->{item}}) {
        for my $loan (grep { defined $_->{in} } @{$self->loans_of($item->{item})}) {
            my $demand = $self->first_demand($item->{biblio}, $loan->{out}, $loan->{in}) // next;
            push @steps,
                {
                step     => 'loans',
                itemtype => $item->{itemtype},
                day      => $loan->{in},
                days     => $loan->{in} - $loan->{out},
                onset    => $demand - $loan->{out},
                };
        }
    }
    return @steps;
}

sub _finished_hold_steps {
    my ($self, $hold) = @_;
    my $itemtype = $self->{item}{$hold->{item}}{itemtype};
    my $free     = $self->free_since($hold->{item}, $hold->{waiting});
    my @steps    = {
        step     => $free >= $hold->{placed} ? 'turnaround' : 'pull',
        itemtype => $itemtype,
        day      => $hold->{waiting},
        days     => $hold->{waiting} - max($free, $hold->{placed}),
    };
    push @steps,
        {
        step        => 'shelf',
        itemtype    => $itemtype,
        day         => $hold->{shelf_end},
        days        => $hold->{shelf_end} - $hold->{waiting},
        ended_early => $hold->{no_show},
        }
        if defined $hold->{shelf_end};
    return @steps;
}

sub _queueing {
    my ($hold, $day) = @_;
    return $hold->{placed} <= $day && (!defined $hold->{left_queue} || $hold->{left_queue} > $day);
}

sub _copy_on {
    my ($self, $item, $day) = @_;
    my $itemnumber = $item->{item};

    my $loan = first { $_->{out} <= $day && (!defined $_->{in} || $_->{in} > $day) } @{$self->loans_of($itemnumber)};
    return {item => $itemnumber, state => 'loan', age => $day - $loan->{out}} if $loan;

    my $hold = first { $_->{waiting} <= $day && (!defined $_->{shelf_end} || $_->{shelf_end} > $day) }
        @{$self->{waits_on}{$itemnumber} // []};
    return {item => $itemnumber, state => 'shelf', age => $day - $hold->{waiting}} if $hold;

    return {item => $itemnumber, state => 'free', age => $day - $self->free_since($itemnumber, $day)};
}

sub _set_shelf_end {
    my ($self, $hold) = @_;
    if (defined $hold->{cancelled}) {
        @{$hold}{qw(shelf_end no_show)} = ($hold->{cancelled}, 1);
        return;
    }
    return if !defined $hold->{closed};
    my $loan = first { $_->{out} >= $hold->{waiting} } @{$self->loans_of($hold->{item})};
    $hold->{shelf_end} = $loan ? $loan->{out} : $hold->{closed};
    return;
}

1;
