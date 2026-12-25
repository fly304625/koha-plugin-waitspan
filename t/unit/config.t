#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;
use Test::More;

use Koha::Plugin::Waitspan::Config;

my $class = 'Koha::Plugin::Waitspan::Config';

subtest 'defaults' => sub {
    for my $stored ({}, {min_cases => 5, excluded => '{'}) {
        my $config = $class->new($stored);
        is($config->{min_cases}, 30, 'never fewer than 30 cases');
        is_deeply([$config->pages('none')], [qw(record form holds)], 'every page, also where the queue is hidden');
        ok(!$config->excludes('BK'), 'no item type is left out');
    }
};

subtest 'the form' => sub {
    is($class->from_form({min_cases => $_}), undef, "'$_' cases are refused") for 29, 1001, q{}, '40x', -40;
    my $config = $class->from_form({show_form => 1, min_cases => 50, excluded => ['BK', 'Ö,1']});
    is_deeply($class->new($config->to_storable), $config,                    'what is stored is what comes back');
    is_deeply([sort keys %{$config}],            [sort $class->keys_stored], 'every setting is stored');
    ok($config->excludes('Ö,1') && !$config->excludes('MU'), 'the chosen item types are left out');
    is_deeply([$config->pages('none')],           [],       'nothing where the queue is hidden');
    is_deeply([$config->pages(undef)],            [],       'an unset preference hides the queue too');
    is_deeply([$config->pages('holds_priority')], ['form'], 'the chosen page where it is not');
};

done_testing;
