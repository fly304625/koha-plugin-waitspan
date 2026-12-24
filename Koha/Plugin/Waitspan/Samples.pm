package Koha::Plugin::Waitspan::Samples;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

=head1 NAME

Koha::Plugin::Waitspan::Samples - durations seen in the past, to draw from

=head1 DESCRIPTION

A bag of whole-day durations. No distribution is assumed: a draw returns one
of the durations that really happened. Each duration may carry an C<onset>:
the age at which it began to matter (for a loan, the age at which the first
hold was waiting for the title). Knows nothing about Koha.

=head1 METHODS

=head2 new( \@records )

Each record is C<{ days =E<gt> $n, onset =E<gt> $m, ended_early =E<gt> $bool }>;
only C<days> is required.

=cut

sub new {
    my ($class, $records) = @_;
    return bless {records => $records // [], by_age => {}}, $class;
}

=head2 count

=cut

sub count {
    my ($self) = @_;
    return scalar @{$self->{records}};
}

=head2 draw

One random record, or undef when the bag is empty.

=cut

sub draw {
    my ($self) = @_;
    my $records = $self->{records};
    return @{$records} ? $records->[rand @{$records}] : undef;
}

=head2 candidates( $age )

The records that were still running at C<$age> and had their onset by then.
This is what makes an estimate depend on how long a copy has been out already.

=cut

sub candidates {
    my ($self, $age) = @_;
    return $self->{by_age}{$age} //= [grep { $_->{days} > $age && ($_->{onset} // 0) <= $age } @{$self->{records}}];
}

=head2 draw_remaining( $age )

One random record out of C<candidates( $age )>, or undef when nothing in the
past ever lasted this long.

=cut

sub draw_remaining {
    my ($self, $age) = @_;
    my $candidates = $self->candidates($age);
    return @{$candidates} ? $candidates->[rand @{$candidates}] : undef;
}

1;
