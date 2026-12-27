#!/usr/bin/perl

# SPDX-License-Identifier: GPL-3.0-or-later
#
# Fills a TEST Koha database with a generated history of loans and holds.
# Removes what an earlier run of this script created, touches nothing else.

use Modern::Perl;

use FindBin qw($Bin);
use lib "$Bin/lib";

use Getopt::Long qw(GetOptions);
use C4::Context;
use SyntheticLibrary;

use constant {MARK => 'SYNTHETIC', BATCH => 500};

my %option = (seed => 1, titles => 1000, patrons => 3000, days => 1500);
GetOptions(\%option, 'seed=i', 'titles=i', 'patrons=i', 'days=i', 'local-priority', 'test-database')
    or die "Unknown option\n";
die "This writes to the database. Add --test-database if this Koha is only for tests.\n" if !$option{'test-database'};

my $dbh = C4::Context->dbh;
my ($real) = $dbh->selectrow_array(q{SELECT COUNT(*) FROM borrowers WHERE cardnumber NOT LIKE 'SYNTHETIC%'});
die "This database has $real patrons: it does not look like a test database.\n" if $real > 200;

srand $option{seed};
my $today    = $dbh->selectrow_array('SELECT TO_DAYS(CURDATE())');
my $branches = [qw(CPL FPL MPL SPL)];
my $library  = SyntheticLibrary->new({
    from           => $today - $option{days},
    to             => $today - 1,
    titles         => $option{titles},
    patrons        => $option{patrons},
    branches       => $branches,
    local_priority => $option{'local-priority'},
})->play;

$dbh->begin_work;
remove_old();
write_all($library);
$dbh->commit;

say sprintf 'Seed %d: %d titles, %d copies, %d loans, %d holds', $option{seed},
    map { scalar @{$library->{$_}} } qw(title item loan hold);

sub remove_old {
    my $items   = q{(SELECT itemnumber FROM items WHERE barcode LIKE 'SYNTHETIC%')};
    my $biblios = q{(SELECT biblionumber FROM biblio WHERE title LIKE 'SYNTHETIC%')};
    $dbh->do("DELETE FROM $_ WHERE itemnumber IN $items")     for qw(issues old_issues branchtransfers);
    $dbh->do("DELETE FROM $_ WHERE biblionumber IN $biblios") for qw(reserves old_reserves items biblioitems biblio);
    $dbh->do(q{DELETE FROM borrowers WHERE cardnumber LIKE 'SYNTHETIC%'});
    return;
}

sub write_all {
    my ($data) = @_;
    my %first;
    for (
        ['patron', 'borrowers',   'borrowernumber'],
        ['title',  'biblio',      'biblionumber'],
        ['record', 'biblioitems', 'biblioitemnumber'],
        ['item',   'items',       'itemnumber'],
        )
    {
        my ($name, $table, $key) = @{$_};
        $first{$name} = 1 + $dbh->selectrow_array("SELECT COALESCE(MAX($key), 0) FROM $table");
    }
    $first{loan}
        = 1 + $dbh->selectrow_array(
        'SELECT GREATEST((SELECT COALESCE(MAX(issue_id), 0) FROM issues), (SELECT COALESCE(MAX(issue_id), 0) FROM old_issues))'
        );
    $first{hold}
        = 1 + $dbh->selectrow_array(
        'SELECT GREATEST((SELECT COALESCE(MAX(reserve_id), 0) FROM reserves), (SELECT COALESCE(MAX(reserve_id), 0) FROM old_reserves))'
        );
    my ($category) = $dbh->selectrow_array(q{SELECT MIN(categorycode) FROM categories WHERE category_type = 'A'});

    insert(
        'borrowers',
        [qw(borrowernumber cardnumber surname categorycode branchcode)],
        [
            map { [$first{patron} + $_, MARK . $_, MARK, $category, $branches->[$_ % @{$branches}]] }
                0 .. $option{patrons} - 1
        ]
    );
    my @titles = @{$data->{title}};
    insert(
        'biblio',
        [qw(biblionumber title frameworkcode datecreated)],
        [map { [$first{title} + $_, MARK . " $_", q{}, day($titles[$_]{since})] } 0 .. $#titles]
    );
    insert(
        'biblioitems',
        [qw(biblioitemnumber biblionumber itemtype)],
        [map { [$first{record} + $_, $first{title} + $_, $titles[$_]{itemtype}] } 0 .. $#titles]
    );
    insert(
        'biblio_metadata',
        [qw(biblionumber format schema metadata)],
        [map { [$first{title} + $_, 'marcxml', 'MARC21', marcxml($first{title} + $_, MARK . " $_")] } 0 .. $#titles]
    );
    my @items;

    for my $item (@{$data->{item}}) {
        my $title = $item->{title}{number} - 1;
        push @items,
            [
            $first{item} + $item->{number}, $first{title} + $title,
            $first{record} + $title,        MARK . $item->{number},
            $item->{title}{itemtype},       $item->{home},
            $item->{at},                    day($item->{since}),
            $item->{until} ? 1 : 0,         day($item->{until}),
            ];
    }
    insert(
        'items',
        [
            qw(itemnumber biblionumber biblioitemnumber barcode itype homebranch holdingbranch dateaccessioned itemlost itemlost_on)
        ],
        \@items
    );
    write_loans($data, \%first);
    write_holds($data, \%first);
    return;
}

# Just enough for the record page of the catalogue.
sub marcxml {
    my ($number, $title) = @_;
    return <<"XML";
<?xml version="1.0" encoding="UTF-8"?>
<record xmlns="http://www.loc.gov/MARC21/slim">
  <leader>00000nam a2200000 a 4500</leader>
  <datafield tag="245" ind1="0" ind2="0"><subfield code="a">$title</subfield></datafield>
  <datafield tag="999" ind1=" " ind2=" "><subfield code="c">$number</subfield><subfield code="d">$number</subfield></datafield>
</record>
XML
}

sub write_loans {
    my ($data, $first) = @_;
    my %rows;
    my $number = $first->{loan};
    for my $loan (@{$data->{loan}}) {
        push @{$rows{defined $loan->{in} ? 'old_issues' : 'issues'}},
            [
            $number++,
            $first->{patron} + $loan->{patron},
            $first->{item} + $loan->{item}{number},
            $loan->{branch},
            day($loan->{out}, '14:00:00'),
            day($loan->{due}, '23:59:00'),
            day($loan->{in},  '11:00:00'),
            $loan->{renewals},
            day($loan->{renewed}),
            ];
    }
    insert(
        $_,
        [
            qw(issue_id borrowernumber itemnumber branchcode issuedate date_due returndate renewals_count lastreneweddate)
        ],
        $rows{$_}
    ) for sort keys %rows;
    return;
}

sub write_holds {
    my ($data, $first) = @_;
    my (%rows, %priority);
    for my $hold (@{$data->{hold}}) {
        my $old = defined $hold->{closed};
        my $found
            = $old             ? (defined $hold->{cancelled} ? undef : 'F')
            : $hold->{waiting} ? 'W'
            : $hold->{caught}  ? 'T'
            :                    undef;
        $found = 'W' if defined $hold->{waiting} && defined $hold->{cancelled};
        my $item = $hold->{item} // $hold->{caught} // $hold->{item_level};
        push @{$rows{$old ? 'old_reserves' : 'reserves'}},
            [
            $first->{hold} + $hold->{number},
            $first->{patron} + $hold->{patron},
            $first->{title} + $hold->{title}{number} - 1,
            $item               ? $first->{item} + $item->{number} : undef,
            $hold->{item_level} ? 1                                : 0,
            $hold->{branch},
            $found,
            $old || $found                    ? 0 : ++$priority{$hold->{title}{number}},
            $hold->{suspended_until} && !$old ? 1 : 0,
            (map { day($hold->{$_}) } qw(placed waiting cancelled)),
            day($hold->{closed} // $hold->{waiting} // $hold->{placed}, '14:00:00'),
            ];
    }
    insert(
        $_,
        [
            qw(reserve_id borrowernumber biblionumber itemnumber item_level_hold branchcode found priority suspend reservedate waitingdate cancellationdate timestamp)
        ],
        $rows{$_}
    ) for sort keys %rows;
    return;
}

sub insert {
    my ($table, $columns, $rows) = @_;
    my $row   = '(' . join(',', ('?') x @{$columns}) . ')';
    my @queue = @{$rows};
    while (my @batch = splice @queue, 0, BATCH) {
        $dbh->do(
            "INSERT INTO $table (" . join(',', map {"`$_`"} @{$columns}) . ') VALUES ' . join(',', ($row) x @batch),
            undef, map { @{$_} } @batch);
    }
    return;
}

sub day {
    my ($number, $time) = @_;
    state %date;
    my $date;
    $date = $date{$number} //= $dbh->selectrow_array('SELECT FROM_DAYS(?)', undef, $number) if defined $number;
    return $date && $time ? "$date $time" : $date;
}
