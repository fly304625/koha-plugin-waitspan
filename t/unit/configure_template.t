#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later
#
# The settings page shows one language at a time, with every text translated.

use Modern::Perl;
use utf8;
use Test::More;

use Carp           qw(croak);
use Cwd            qw(abs_path);
use File::Basename qw(dirname);
use Template;
use Template::Filters;

use Koha::Plugin::Waitspan::Languages;

binmode Test::More->builder->$_, ':encoding(UTF-8)' for qw(output failure_output todo_output);

my $dir = abs_path(dirname(__FILE__) . '/../../Koha/Plugin/Waitspan');

# Stand-ins for the two files that Koha provides.
my $tt = Template->new(
    ABSOLUTE => 1,
    ENCODING => 'UTF-8',
    BLOCKS   => {
        'wrapper-staff-tool-plugin.inc' => '<title>[% plugin_title | html %]</title>[% content %]',
        'csrf-token.inc'                => q{},
    },
) or croak(Template->error);

sub words {
    my ($lang) = @_;
    my $words;
    $tt->process(
        \qq{[% PROCESS "$dir/templates/i18n/$lang.inc"; keep(txt) %]},
        {keep => sub { $words = shift; return q{} }},
        \my $out
    ) or croak($tt->error);
    return $words;
}

sub page {
    my ($lang, $message) = @_;
    my %vars = (
        ui_lang    => $lang,
        direction  => Koha::Plugin::Waitspan::Languages::direction($lang),
        languages  => Koha::Plugin::Waitspan::Languages::all(),
        PLUGIN_DIR => $dir,
        message    => $message,
        config     => {show_record => 1,  min_cases => 30},
        limits     => {min         => 30, max       => 1000},
        itemtypes  => [{code => 'BK', name => 'Books', on => 1}, {code => 'MU', name => 'Music', on => 0}],
    );
    $tt->process("$dir/templates/configure.tt", \%vars, \my $html) or croak($tt->error);
    return $html;
}

my @codes = map { $_->{code} } @{Koha::Plugin::Waitspan::Languages::all()};
my %words = map { $_ => words($_) } @codes;

for my $lang (@codes) {
    is_deeply([sort keys %{$words{$lang}}], [sort keys %{$words{en}}], "$lang has the same texts as en");
    my $html = page($lang, 'saved') . page($lang, 'not_saved');
    my @missing
        = grep { index($html, Template::Filters::html_filter($words{$lang}{$_})) < 0 } sort keys %{$words{$lang}};
    is_deeply(\@missing, [], "$lang: every text is on the page");
    like($html, qr/<div[^>]*[ ]lang="$lang"/,              "$lang: the page is marked as such");
    like($html, qr/value="$lang"[^>]*selected="selected"/, "$lang: chosen in the list");

    # Whole texts between tags or in value="", so that a word inside a longer one does not count.
    my %own     = map  { $_ => 1 } values %{$words{$lang}};
    my @foreign = grep { !$own{$_} && $html =~ /[>"]\s*\Q${\Template::Filters::html_filter($_)}\E\s*[:<"]/ }
        map { values %{$words{$_}} } grep { $_ ne $lang } @codes;
    is_deeply(\@foreign, [], "$lang: no text in another language");
}

my %best = (
    'sv-SE'      => 'sv',
    'uk-UA'      => 'uk',
    'pt-BR'      => 'pt-BR',
    'pt'         => 'pt-PT',
    'zh-Hant-TW' => 'zh-Hant',
    'zh-Hans-CN' => 'en',
    'svx'        => 'en',
    '../sv'      => 'en',
    q{}          => 'en',
);
is(Koha::Plugin::Waitspan::Languages::best($_), $best{$_}, "'$_' gets $best{$_}") for sort keys %best;
is(Koha::Plugin::Waitspan::Languages::best(undef, 'sv-SE'), 'sv', 'no choice: the language of Koha');
is(Koha::Plugin::Waitspan::Languages::best('uk',  'sv-SE'), 'uk', 'the choice goes first');

my $html = page('en', undef);
unlike($html, qr/role="(?:status|alert)"/, 'no message before saving');
is_deeply([$html =~ /value="(BK|MU)"[^>]*checked/g], ['MU'], 'only the excluded type is ticked');
is(scalar(() = $html =~ /checked="checked"/g), 2, 'and only the page that is switched on');

done_testing;
