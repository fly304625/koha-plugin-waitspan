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

Each record is C<{ days =E<gt> $n, onset =E<gt> $m, ended_early =E<gt> $bool, cases =E<gt> $c }>;
only C<days> is required. C<cases> says how often this very duration was seen.

=cut

sub new {
    my ($class, $records) = @_;
    return bless {records => [map { ($_) x ($_->{cases} // 1) } @{$records // []}], by_age => {}}, $class;
}

=head2 count

=cut

sub count {
    my ($self) = @_;
    return scalar @{$self->{records}};
}

=head2 draw( $at )

The record at C<$at>, a random number from 0 up to 1, or undef when the bag is
empty.

=cut

sub draw {
    my ($self, $at) = @_;
    return _pick($self->{records}, $at);
}

=head2 candidates( $age )

The records that were still running at C<$age> and had their onset by then.
This is what makes an estimate depend on how long a copy has been out already.

=cut

sub candidates {
    my ($self, $age) = @_;
    return $self->{by_age}{$age} //= [grep { $_->{days} > $age && ($_->{onset} // 0) <= $age } @{$self->{records}}];
}

=head2 draw_remaining( $age, $at )

The same out of C<candidates( $age )>, or undef when nothing in the past ever
lasted this long.

=cut

sub draw_remaining {
    my ($self, $age, $at) = @_;
    return _pick($self->candidates($age), $at);
}

sub _pick {
    my ($records, $at) = @_;
    return @{$records} ? $records->[$at * @{$records}] : undef;
}

1;
