package Koha::Plugin::Waitspan::Calibration;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use List::Util qw(first max min);

use constant {MIN_CASES => 30, TAIL => 0.1, GROUPS => [0, 2, 5, 10, 20],};

=head1 NAME

Koha::Plugin::Waitspan::Calibration - widens ranges by the errors of the past

=head1 DESCRIPTION

A played-out queue knows nothing about copies bought next month, suspended
holds or an unusually slow title, so its ranges are too narrow, most of all
for long queues. This module compares earlier ranges with what then happened
and stretches each end until only 1 in 10 past waits lay beyond it. It never
makes a range narrower. Knows nothing about Koha.

=head1 METHODS

=head2 learn( \@cases )

Each case is C<{ idle, ahead, range =E<gt> { low, high }, days, open }>: a
past estimate and the real wait. C<open> marks a wait that had not ended yet
after C<days>.

=cut

sub learn {
    my ($class, $cases) = @_;
    my %ratios;
    for my $case (@{$cases}) {
        my $group = _group($case);
        my ($low, $high) = map { ($case->{days} + 1) / ($_ + 1) } @{$case->{range}}{qw(low high)};
        next if $case->{open} && $high < 1;    # still undecided
        push @{$ratios{$group}{low}},  $low;
        push @{$ratios{$group}{high}}, $high;
    }
    my %factors;
    for my $group (keys %ratios) {
        next if @{$ratios{$group}{low}} < MIN_CASES;
        $factors{$group} = {
            low  => min(1, _quantile(TAIL, $ratios{$group}{low})),
            high => max(1, _quantile(1 - TAIL, $ratios{$group}{high})),
        };
    }
    return $class->new(\%factors);
}

=head2 new( \%factors ), factors

The factors by queue length, C<{ group =E<gt> { low, high } }>, to keep and to use again.

=cut

sub new {
    my ($class, $factors) = @_;
    my $self = {factors => $factors};
    $self->{widest}
        = {low => min(map { $_->{low} } values %{$factors}), high => max(map { $_->{high} } values %{$factors}),}
        if %{$factors};
    return bless $self, $class;
}

sub factors { return shift->{factors} }

=head2 widen( $case )

The range of C<$case>, stretched. A queue length with too few past cases gets
the widest factors known; without any past cases the answer is undef.

=cut

sub widen {
    my ($self, $case) = @_;
    my $factor = $self->{factors}{_group($case)} // $self->{widest} // return;
    my $range  = $case->{range};
    return {
        %{$range},
        low  => max(0, int(($range->{low} + 1) * $factor->{low} - 1)),
        high => int(($range->{high} + 1) * $factor->{high} - 1 + 0.999),
    };
}

sub _group {
    my ($case) = @_;
    return 'idle' if $case->{idle};
    return (first { $case->{ahead} <= $_ } @{+GROUPS}) // 'more';
}

sub _quantile {
    my ($share, $values) = @_;
    my @sorted = sort { $a <=> $b } @{$values};
    return $sorted[int($share * $#sorted + 0.5)];
}

1;
