#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later
#
# Runs inside koha-testing-docker: the two routes as Koha serves them. Who gets
# an answer, about which holds, and what the answer gives away. What the
# nightly run would have learnt is set here, so the plugin's tables are
# left alone. No transaction: Koha's session store commits, so the test removes
# what it made itself.

use Modern::Perl;
use Test::More;
use Test::Mojo;
use Test::MockModule;

use C4::Auth;
use C4::Context;
use C4::Reserves    qw(AddReserve);
use Koha::DateUtils qw(dt_from_string);
use Koha::Holds;
use Mojo::JSON qw(encode_json);
use Koha::Plugins;
use t::lib::Mocks;
use t::lib::TestBuilder;

plan skip_all => 'Koha plugins are not enabled' unless C4::Context->config('enable_plugins');

use Koha::Plugin::Waitspan;
use Koha::Plugin::Waitspan::Calibration;
use Koha::Plugin::Waitspan::Config;
use Koha::Plugin::Waitspan::History;
use Koha::Plugin::Waitspan::Model;

my $builder = t::lib::TestBuilder->new;
Koha::Plugins->new->InstallPlugins;
Koha::Plugin::Waitspan->new->enable;

# Every step takes a week, whatever the item type.
my $today  = Koha::Plugin::Waitspan::History->new({dbh => C4::Context->dbh})->today;
my $learnt = {
    day         => $today,
    calibration => Koha::Plugin::Waitspan::Calibration->new({idle => {low => 1, high => 1}}),
    model       => Koha::Plugin::Waitspan::Model->new({records_of => sub { return [{days => 7, cases => 30}] }}),
};
my $storage = Test::MockModule->new('Koha::Plugin::Waitspan::Storage');
$storage->mock(load => sub { return $learnt });
my %settings;
my $plugin = Test::MockModule->new('Koha::Plugin::Waitspan');
$plugin->mock(config => sub { return Koha::Plugin::Waitspan::Config->new({%settings}) });

t::lib::Mocks::mock_preference(@{$_})
    for ['RESTPublicAPI', 1], ['RESTPublicAnonymousRequests', 1], ['OPACMaintenance', 0], ['RealTimeHoldsQueue', 0];

my $library  = $builder->build_object({class => 'Koha::Libraries'});
my $itemtype = $builder->build_object({class => 'Koha::ItemTypes', value => {notforloan => 0}});
my ($reader, $other)
    = map { $builder->build_object({class => 'Koha::Patrons', value => {flags => 0, branchcode => $library->id}}) }
    1 .. 2;

my @made;

sub title {
    my (%item) = @_;
    my $biblio = $builder->build_sample_biblio({itemtype => $itemtype->id});
    my $item   = $builder->build_sample_item({
        biblionumber    => $biblio->biblionumber,
        library         => $library->id,
        itype           => $itemtype->id,
        dateaccessioned => '2020-01-01',
        %item
    });
    push @made, $item;
    return $item->biblionumber;
}

sub place {
    my ($patron, $biblio, %with) = @_;
    my $id = AddReserve({
        branchcode     => $library->id,
        borrowernumber => $patron->id,
        biblionumber   => $biblio,
        priority       => 1 + Koha::Holds->search({biblionumber => $biblio})->count,
    });
    Koha::Holds->find($id)->set(\%with)->store if %with;
    return $id;
}

sub session_of {
    my ($who) = @_;
    my $session = C4::Auth::get_session(q{});
    $session->param(@{$_})
        for ['number', $who->id], ['id', $who->userid], ['ip', '127.0.0.1'], ['lasttime', time],
        ['branch', $who->branchcode], ['interface', 'opac'];
    $session->flush;
    return $session->id;
}

my $t = Test::Mojo->new('Koha::REST::V1');

sub get {
    my ($path, $session) = @_;
    my $tx = $t->ua->build_tx(GET => "/api/v1/contrib/waitspan$path");
    $tx->req->cookies({name => 'CGISESSID', value => $session}) if $session;
    $tx->req->env({REMOTE_ADDR => '127.0.0.1'});
    return $t->request_ok($tx);
}

my $session = session_of($reader);
my $free    = title();

subtest 'a title anyone may ask about' => sub {
    my @without = (title(notforloan => -1), title(itemlost => 1), title(damaged => 1));
    t::lib::Mocks::mock_preference('AllowHoldsOnDamagedItems', 0);
    get('/titles?biblio_id=' . join q{,}, $free, @without)->status_is(200)->json_is(
        '' => [{biblio_id => $free, weeks => {low => 1, high => 2}}],
        'nothing for copies on order, lost or damaged'
    )->header_is('Cache-Control' => 'no-store');
    get('/titles?biblio_id=0')->status_is(400);
    get('/titles')->status_is(400);
    get('/titles?biblio_id=' . join q{,}, 1 .. 21)->status_is(400, 'at most 20 titles');
};

subtest 'the rules of Koha for public routes are kept' => sub {
    my $path = "/titles?biblio_id=$free";
    t::lib::Mocks::mock_preference('RESTPublicAnonymousRequests', 0);
    get($path)->status_is(401);
    get($path, $session)->status_is(200);
    t::lib::Mocks::mock_preference('RESTPublicAnonymousRequests', 1);
    t::lib::Mocks::mock_preference('RESTPublicAPI',               0);
    get($path, $session)->status_is(403);
    t::lib::Mocks::mock_preference('RESTPublicAPI',   1);
    t::lib::Mocks::mock_preference('OPACMaintenance', 1);
    get($path)->status_is(503);
    t::lib::Mocks::mock_preference('OPACMaintenance', 0);
};

subtest 'own holds only' => sub {
    my $mine  = place($reader, $free);
    my $later = dt_from_string->add(days => 20)->ymd;
    place($other, title());
    place($reader, title(), %{$_}) for { suspend => 1 }
    , {reservedate => $later}, {itemtype => $itemtype->id}, {found => 'T', priority => 0};
    get('/holds')->status_is(401);
    get('/holds', $session)->status_is(200)->json_is(
        '' => [{hold_id => $mine, weeks => {low => 1, high => 2}}],
        'not suspended or later ones, not one type only, not on its way, not of others'
    )->header_is('Cache-Control' => 'no-store');
};

subtest 'the settings of the library are kept' => sub {
    my $path = "/titles?biblio_id=$free";
    my $tag  = sub { return Koha::Plugin::Waitspan->new->opac_js };
    like($tag->(), qr/data-waitspan="record form holds"/, 'the script knows the pages');

    %settings = (excluded => encode_json([$itemtype->id]));
    get($path)->json_is('' => [], 'an excluded item type');
    get('/holds', $session)->json_is('' => [], 'nor for own holds');

    %settings = (show_record => 0, show_form => 0);
    get($path)->json_is('' => [], 'both pages about titles are off');
    get('/holds', $session)->json_has('/0', 'own holds are still on');
    like($tag->(), qr/data-waitspan="holds"/, 'and the script knows');

    %settings = (show_holds => 0);
    get($path)->json_has('/0');
    get('/holds', $session)->json_is('' => [], 'own holds are off');

    %settings = (show_hidden_queue => 0);
    t::lib::Mocks::mock_preference('OPACShowHoldQueueDetails', 'none');
    get($path)->json_is('' => [], 'the queue is hidden, so is the estimate');
    is($tag->(), q{}, 'and there is no script');
    t::lib::Mocks::mock_preference('OPACShowHoldQueueDetails', 'holds');
    get($path)->json_has('/0', 'the queue is shown, so is the estimate');
    %settings = ();
};

subtest 'no estimate without recent data' => sub {
    local $learnt->{day} = $today - 31;
    get("/titles?biblio_id=$free")->status_is(200)->json_is('' => [], 'the nightly run has not worked for a month');
    $learnt = undef;
    get("/titles?biblio_id=$free")->status_is(200)->json_is('' => [], 'before the first nightly run');
};

for my $item (@made) {
    my $biblio = $item->biblio;
    $_->delete for $biblio->holds->as_list;
    $item->delete;
    $biblio->delete;
}
$_->delete for $reader, $other, $itemtype, $library;

done_testing;
