package Koha::Plugin::Waitspan::Nightly;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use Koha::Plugin::Waitspan::Backtest;
use Koha::Plugin::Waitspan::Calibration;
use Koha::Plugin::Waitspan::History;
use Koha::Plugin::Waitspan::Model;
use Koha::Plugin::Waitspan::Timeline;

use constant {CHECKS => 3000, RUNS => 200, WINDOW => 365};

=head1 NAME

Koha::Plugin::Waitspan::Nightly - learns from the history of this library

=head1 FUNCTIONS

=head2 learn( $dbh )

Reads the history and returns C<{ model, calibration, day }>, ready for
C<Storage-E<gt>save>. Reads only. For the calibration up to C<CHECKS> past holds,
spread evenly, are estimated again as if it were the day they were placed.

=cut

sub learn {
    my ($dbh) = @_;
    my ($oldest, $newest) = (Koha::Plugin::Waitspan::Backtest::OLDEST, Koha::Plugin::Waitspan::Backtest::NEWEST);
    my $today    = Koha::Plugin::Waitspan::History->new({dbh => $dbh})->today;
    my $history  = Koha::Plugin::Waitspan::History->new({dbh => $dbh, since => $today - $oldest - WINDOW});
    my $timeline = Koha::Plugin::Waitspan::Timeline->new({map { $_ => $history->$_ } qw(loans holds items)});

    my @past     = grep { $_->{placed} >= $today - $oldest && $_->{placed} < $today - $newest } @{$timeline->holds};
    my $stride   = @past > CHECKS ? @past / CHECKS : 1;
    my $backtest = Koha::Plugin::Waitspan::Backtest->new({timeline => $timeline, runs => RUNS, window => WINDOW});
    my @checks   = map { $backtest->check($past[$_ * $stride], $today) } 0 .. int(@past / $stride) - 1;
    return {
        day         => $today,
        model       => Koha::Plugin::Waitspan::Model->learn({timeline => $timeline, day => $today, window => WINDOW}),
        calibration =>
            Koha::Plugin::Waitspan::Calibration->learn(Koha::Plugin::Waitspan::Backtest::cases(\@checks, $today)),
    };
}

1;
