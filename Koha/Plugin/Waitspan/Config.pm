package Koha::Plugin::Waitspan::Config;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use List::Util qw(any);
use Mojo::JSON qw(decode_json encode_json);

# setting => default
my %SWITCHES = (show_record => 1, show_form => 1, show_holds => 1, show_hidden_queue => 1);

use constant {MIN_CASES => 30, MAX_CASES => 1000};

=head1 NAME

Koha::Plugin::Waitspan::Config - the settings of the library, with safe defaults

=head1 DESCRIPTION

  show_record, show_form, show_holds   the pages that show an estimate
  show_hidden_queue   also where OPACShowHoldQueueDetails hides the queue
  min_cases           past cases a step needs before there is an estimate
  excluded            item types without an estimate

C<min_cases> cannot go below C<MIN_CASES>: a range from fewer cases would be a
guess. Missing or invalid stored values get the default.

=head1 METHODS

=head2 new( \%stored )

=cut

sub new {
    my ($class, $stored) = @_;
    my %value = map { $_ => $stored->{$_} // $SWITCHES{$_} } keys %SWITCHES;
    $value{min_cases} = _valid_cases($stored->{min_cases}) ? 0 + $stored->{min_cases} : MIN_CASES;
    my $excluded = eval { decode_json($stored->{excluded} // '[]') };
    $value{excluded} = ref $excluded eq 'ARRAY' ? $excluded : [];
    return bless \%value, $class;
}

=head2 from_form( \%input )

The settings as sent by the form, or undef when C<min_cases> is out of range.
A switch that is missing is off, as browsers send it.

=cut

sub from_form {
    my ($class, $input) = @_;
    return if !_valid_cases($input->{min_cases});
    return $class->new({
        (map { $_ => $input->{$_} ? 1 : 0 } keys %SWITCHES),
        min_cases => $input->{min_cases},
        excluded  => encode_json($input->{excluded} // []),
    });
}

=head2 keys_stored, to_storable

What C<store_data> and C<retrieve_data> of the plugin work with.

=cut

sub keys_stored { return (sort(keys %SWITCHES), 'min_cases', 'excluded') }

sub to_storable {
    my ($self) = @_;
    return {%{$self}, excluded => encode_json($self->{excluded})};
}

=head2 pages( $queue_details )

The pages that show an estimate, out of C<record>, C<form> and C<holds>.
C<$queue_details> is the value of Koha's C<OPACShowHoldQueueDetails>.

=cut

sub pages {
    my ($self, $queue_details) = @_;
    return if !$self->{show_hidden_queue} && ($queue_details || 'none') eq 'none';
    return grep { $self->{"show_$_"} } qw(record form holds);
}

=head2 excludes( $itemtype )

=cut

sub excludes {
    my ($self, $itemtype) = @_;
    return any { $_ eq $itemtype } @{$self->{excluded}};
}

sub _valid_cases {
    my ($cases) = @_;
    return defined $cases && $cases =~ /\A[0-9]{1,4}\z/ && $cases >= MIN_CASES && $cases <= MAX_CASES;
}

1;
