package Koha::Plugin::Waitspan::Controller;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use Mojo::Base 'Mojolicious::Controller';

use C4::Context;
use Koha::Plugin::Waitspan;

=head1 NAME

Koha::Plugin::Waitspan::Controller - the two routes the catalogue pages ask

=head1 DESCRIPTION

Read-only. Titles and holds without an estimate are left out of the answer, and
so is everything the library has switched off. No
answer tells the length of the queue.

=head1 METHODS

=head2 titles

C<GET /titles?biblio_id=1,2>: the wait for a hold placed now. Koha does not
apply its rules for public routes to plugins, so they are checked here.

=cut

sub titles {
    my $c    = shift->openapi->valid_input or return;
    my $user = $c->stash('koha.user');
    return $c->render(status => 503, openapi => {error => 'Under maintenance'})
        if C4::Context->preference('OPACMaintenance');
    return $c->render(status => 403, openapi => {error => 'The public API is switched off'})
        if !C4::Context->preference('RESTPublicAPI');
    return $c->render(status => 401, openapi => {error => 'Authentication required'})
        if !$user && !C4::Context->preference('RESTPublicAnonymousRequests');

    my $plugin = Koha::Plugin::Waitspan->new;
    return $c->_answer if !grep { $_ ne 'holds' } $plugin->pages;
    my $forecast = $plugin->forecast;
    return $c->_answer(map { {biblio_id => 0 + $_, weeks => scalar $forecast->for_title($_)} }
            @{$c->every_param('biblio_id')});
}

=head2 holds

C<GET /holds>: the rest of the wait for each hold of the person logged in, and
of nobody else.

=cut

sub holds {
    my $c    = shift->openapi->valid_input or return;
    my $user = $c->stash('koha.user')
        or return $c->render(status => 401, openapi => {error => 'Authentication required'});
    my $plugin = Koha::Plugin::Waitspan->new;
    return $c->_answer if !grep { $_ eq 'holds' } $plugin->pages;
    my $forecast = $plugin->forecast;
    return $c->_answer(
        map { {hold_id => $_->reserve_id, weeks => scalar $forecast->for_hold($_->reserve_id, $_->biblionumber)} }
            $user->holds->as_list);
}

sub _answer {
    my ($c, @estimates) = @_;
    $c->res->headers->cache_control('no-store');
    return $c->render(status => 200, openapi => [grep { $_->{weeks} } @estimates]);
}

1;
