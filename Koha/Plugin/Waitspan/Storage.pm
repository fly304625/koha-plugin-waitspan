package Koha::Plugin::Waitspan::Storage;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use Carp qw(croak);

use Koha::Plugin::Waitspan::Calibration;
use Koha::Plugin::Waitspan::Model;

use constant {BATCH => 500};

=head1 NAME

Koha::Plugin::Waitspan::Storage - keeps what the nightly run has learnt

=head1 DESCRIPTION

Knows the plugin's own tables and nothing else. They hold counts only: how
many times a step took so many days for an item type. No titles, copies,
patrons or dates of single events.

=head1 METHODS

=head2 new( { dbh, tables =E<gt> { steps, factors, summary } } )

=cut

sub new {
    my ($class, $params) = @_;
    return bless {dbh => $params->{dbh}, %{$params->{tables}}}, $class;
}

=head2 save( { model, calibration, day } )

Replaces everything in one transaction, so that a page never reads half of it.

=cut

sub save {
    my ($self, $learnt) = @_;
    my $dbh   = $self->{dbh};
    my $steps = _count($learnt->{model}->records);
    my $by    = $learnt->{calibration}->factors;
    $dbh->begin_work;
    my $saved = eval {
        $dbh->do("DELETE FROM $self->{$_}") for qw(steps factors summary);
        while (my @batch = splice @{$steps}, 0, BATCH) {
            $dbh->do(
                "INSERT INTO $self->{steps} (itemtype, step, days, onset, ended_early, cases) VALUES "
                    . join(',', ('(?,?,?,?,?,?)') x @batch),
                undef,
                map { @{$_} } @batch
            );
        }
        $dbh->do("INSERT INTO $self->{factors} (queue, low, high) VALUES (?,?,?)",
            undef, $_, @{$by->{$_}}{qw(low high)})
            for sort keys %{$by};
        $dbh->do("INSERT INTO $self->{summary} (learnt_on, cancel_rate) VALUES (FROM_DAYS(?),?)",
            undef, $learnt->{day}, $learnt->{model}->cancel_rate);
        $dbh->commit;
        1;
    };
    return if $saved;
    my $error = $@;
    $dbh->rollback;
    croak $error;
}

=head2 load( $min_cases )

C<< { model, calibration, day } >> of the last nightly run, or undef before the
first one. The steps of an item type are read when they are asked for, and
those with fewer than C<$min_cases> cases count as unknown.

=cut

sub load {
    my ($self, $min_cases) = @_;
    my $dbh = $self->{dbh};
    my ($day, $cancel_rate) = $dbh->selectrow_array("SELECT TO_DAYS(learnt_on), cancel_rate FROM $self->{summary}");
    return if !defined $day;
    my $factors = $dbh->selectall_hashref("SELECT queue, low, high FROM $self->{factors}", 'queue');
    return {
        day         => $day,
        calibration => Koha::Plugin::Waitspan::Calibration->new($factors),
        model       => Koha::Plugin::Waitspan::Model->new({
            cancel_rate => $cancel_rate,
            min_samples => $min_cases,
            records_of  => sub {
                return $dbh->selectall_arrayref(
                    "SELECT days, onset, ended_early, cases FROM $self->{steps} WHERE step = ? AND itemtype = ?"
                        . ' ORDER BY days, onset, ended_early',
                    {Slice => {}},
                    @_
                );
            },
        }),
    };
}

# Rows of (itemtype, step, days, onset, ended_early, number of such cases).
sub _count {
    my ($records) = @_;
    my %cases;
    for my $itemtype (keys %{$records}) {
        for my $step (keys %{$records->{$itemtype}}) {
            $cases{$itemtype}{$step}{join q{,}, $_->{days}, $_->{onset} // 0, $_->{ended_early} ? 1 : 0}++
                for @{$records->{$itemtype}{$step}};
        }
    }
    my @rows;
    for my $itemtype (sort keys %cases) {
        for my $step (sort keys %{$cases{$itemtype}}) {
            my $counted = $cases{$itemtype}{$step};
            push @rows, map { [$itemtype, $step, split(/,/, $_), $counted->{$_}] } sort keys %{$counted};
        }
    }
    return \@rows;
}

1;
