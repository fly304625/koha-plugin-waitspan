package Koha::Plugin::Waitspan::Languages;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;
use utf8;

use List::Util qw(first);

# In the order of the language choice, each by its own name.
my @LANGUAGES = (
    ['en',      'English'],
    ['sv',      'Svenska'],
    ['uk',      'Українська'],
    ['de',      'Deutsch'],
    ['es',      'Español'],
    ['fi',      'Suomi'],
    ['fr',      'Français'],
    ['nl',      'Nederlands'],
    ['pl',      'Polski'],
    ['pt-BR',   'Português (Brasil)'],
    ['pt-PT',   'Português (Portugal)'],
    ['ar',      'العربية'],
    ['fa',      'فارسی'],
    ['hi',      'हिन्दी'],
    ['zh-Hant', '繁體中文'],
);

=head1 NAME

Koha::Plugin::Waitspan::Languages - the languages of the settings page

=head1 FUNCTIONS

=head2 all

C<< [ { code, name } ] >>. Each has a file in F<templates/i18n>.

=cut

sub all {
    return [map { {code => $_->[0], name => $_->[1]} } @LANGUAGES];
}

=head2 best( @wanted )

The first of the wanted language tags that there is a translation for, or
English. Koha's own tags have more parts (C<sv-SE>, C<zh-Hant-TW>).

=cut

sub best {
    my (@wanted) = @_;
    for my $tag (map { lc($_ // q{}) } @wanted) {
        $tag = 'pt-pt' if $tag eq 'pt';
        my $found = first { index("$tag-", lc("$_->[0]-")) == 0 } @LANGUAGES;
        return $found->[0] if $found;
    }
    return 'en';
}

=head2 direction( $code )

=cut

sub direction { return shift =~ /\A(?:ar|fa)\z/ ? 'rtl' : 'ltr' }

1;
