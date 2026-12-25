package Koha::Plugin::Waitspan;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use base qw(Koha::Plugins::Base);

use C4::Context;
use C4::Languages;
use C4::Output qw(output_html_with_http_headers);
use Koha::Plugin::Waitspan::Config;
use Koha::Plugin::Waitspan::Languages;
use Koha::ItemTypes;
use Mojo::JSON qw(decode_json);

our $VERSION = '0.0.1';

use constant LANGUAGE_COOKIE => 'waitspan_language';

my $metadata = {
    name            => 'Waitspan',
    author          => 'Serge',
    description     => 'Shows patrons an honest estimate of how long they will wait for a hold',
    date_authored   => '2026-12-24',
    date_updated    => '2026-12-24',
    minimum_version => '24.11',
    maximum_version => undef,
    version         => $VERSION,
};

# Table name => columns. Koha adds the plugin's prefix to the names.
my %TABLES = (
    steps => q{
        itemtype VARCHAR(10) NOT NULL,
        step VARCHAR(10) NOT NULL COMMENT 'loans, turnaround, shelf or pull',
        days SMALLINT UNSIGNED NOT NULL COMMENT 'how long the step took',
        onset SMALLINT UNSIGNED NOT NULL COMMENT 'age of the loan when the first hold was waiting',
        ended_early TINYINT(1) NOT NULL COMMENT 'the hold was not collected',
        cases INT UNSIGNED NOT NULL COMMENT 'how often this was seen in the past year',
        PRIMARY KEY (itemtype, step, days, onset, ended_early)
    },
    factors => q{
        queue VARCHAR(10) NOT NULL PRIMARY KEY COMMENT 'group of queue lengths',
        low DOUBLE NOT NULL,
        high DOUBLE NOT NULL
    },
    summary => q{
        learnt_on DATE NOT NULL PRIMARY KEY,
        cancel_rate DOUBLE NOT NULL COMMENT 'share of queueing holds cancelled per day'
    },
);

=head1 NAME

Koha::Plugin::Waitspan - estimated waiting time for holds in the OPAC

=head1 DESCRIPTION

The class Koha knows: hooks, routes and the plugin's own tables. Changes
nothing in Koha's tables.

=head1 METHODS

=head2 new, install, uninstall

=cut

sub new {
    my ($class, $args) = @_;
    return $class->SUPER::new({%{$args // {}}, metadata => $metadata});
}

sub install {
    my ($self) = @_;
    my $dbh = C4::Context->dbh;
    for my $name (sort keys %TABLES) {
        my $table = $self->get_qualified_table_name($name);
        $dbh->do(
            "CREATE TABLE IF NOT EXISTS $table ($TABLES{$name}) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci"
        );
    }
    return 1;
}

sub uninstall {
    my ($self) = @_;
    my $dbh = C4::Context->dbh;
    $dbh->do('DROP TABLE IF EXISTS ' . $self->get_qualified_table_name($_)) for sort keys %TABLES;
    return 1;
}

=head2 cronjob_nightly

Learns from the history once a night (Koha's F<plugins_nightly.pl>).

=cut

sub cronjob_nightly {
    my ($self) = @_;
    require Koha::Plugin::Waitspan::Nightly;
    $self->storage->save(Koha::Plugin::Waitspan::Nightly::learn(C4::Context->dbh));
    return;
}

=head2 opac_js

One small script on every OPAC page. It acts only on the pages named in its tag:
the record page, the page for placing a hold and the list of the patron's own
holds. No script at all when the library has switched every page off.

=cut

sub opac_js {
    my ($self) = @_;
    my $pages  = join q{ }, $self->pages or return q{};
    my $script = decode_json($self->mbf_read('bundle.json'))->{js};
    my $url    = '/api/v1/contrib/' . $self->api_namespace . "/static/assets/$script";
    return qq{<script type="module" src="$url" data-waitspan="$pages"></script>};
}

=head2 api_namespace, api_routes, static_routes

=cut

sub api_namespace { return 'waitspan' }

sub api_routes {
    my ($self) = @_;
    return decode_json($self->mbf_read('openapi.json'));
}

sub static_routes {
    my ($self) = @_;
    return decode_json($self->mbf_read('staticapi.json'));
}

=head2 configure

The settings page, in one language: the one chosen on the page, kept in a
cookie, or else the one of Koha's staff interface.

=cut

sub configure {
    my ($self) = @_;
    my $cgi = $self->{cgi};
    my ($config, $message) = ($self->config);
    if (($cgi->param('op') // q{}) eq 'cud-save') {
        my %input = map { $_ => scalar $cgi->param($_) } $config->keys_stored;
        my $new   = Koha::Plugin::Waitspan::Config->from_form({%input, excluded => [$cgi->multi_param('excluded')]});
        $self->store_data($new->to_storable) if $new;
        ($config, $message) = $new ? ($new, 'saved') : ($config, 'not_saved');
    }
    my @itemtypes
        = map { {code => $_->itemtype, name => $_->translated_description, on => !$config->excludes($_->itemtype)} }
        Koha::ItemTypes->search_with_localization->as_list;
    my $chosen   = $cgi->param('ui_lang') // $cgi->cookie(LANGUAGE_COOKIE);
    my $language = Koha::Plugin::Waitspan::Languages::best($chosen, C4::Languages::getlanguage($cgi));
    my $template = $self->get_template({file => 'templates/configure.tt'});
    $template->param(
        config    => $config,
        message   => $message,
        itemtypes => \@itemtypes,
        limits    => {min => $config->MIN_CASES, max => $config->MAX_CASES},
        languages => Koha::Plugin::Waitspan::Languages::all(),
        ui_lang   => $language,
        direction => Koha::Plugin::Waitspan::Languages::direction($language),
    );
    my $cookie = defined $cgi->param('ui_lang') && $cgi->cookie(
        -name     => LANGUAGE_COOKIE,
        -value    => $language,
        -path     => '/cgi-bin/koha/plugins',
        -expires  => '+1y',
        -httponly => 1,
        -secure   => $cgi->https ? 1 : 0,
        -samesite => 'Lax',
    );
    output_html_with_http_headers($cgi, $cookie || undef, $template->output);
    return;
}

=head2 config, pages

The settings, and the pages that show an estimate under them.

=cut

sub config {
    my ($self) = @_;
    return Koha::Plugin::Waitspan::Config->new(
        {map { $_ => scalar $self->retrieve_data($_) } Koha::Plugin::Waitspan::Config->keys_stored});
}

sub pages {
    my ($self) = @_;
    return $self->config->pages(C4::Context->preference('OPACShowHoldQueueDetails'));
}

=head2 storage, forecast

=cut

sub storage {
    my ($self) = @_;
    require Koha::Plugin::Waitspan::Storage;
    return Koha::Plugin::Waitspan::Storage->new({
        dbh => C4::Context->dbh, tables => {map { $_ => $self->get_qualified_table_name($_) } keys %TABLES},
    });
}

sub forecast {
    my ($self) = @_;
    require Koha::Plugin::Waitspan::Forecast;
    my $config = $self->config;
    return Koha::Plugin::Waitspan::Forecast->new(
        {dbh => C4::Context->dbh, config => $config, learnt => $self->storage->load($config->{min_cases})});
}

1;
