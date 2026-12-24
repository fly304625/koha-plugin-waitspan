package Koha::Plugin::Waitspan::History;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

=head1 NAME

Koha::Plugin::Waitspan::History - reads circulation history, read-only

=head1 DESCRIPTION

The only module that knows Koha's tables. Every date becomes a day number
(C<TO_DAYS>), so the rest of the code works with plain integers.

Patron and staff numbers are never selected.

=head1 METHODS

=head2 new( { dbh =E<gt> $dbh } )

=cut

sub new {
    my ($class, $params) = @_;
    return bless {dbh => $params->{dbh}}, $class;
}

=head2 loans

C<< { item, out, in } >>, C<in> is undef while the copy is out.

=cut

sub loans {
    my ($self) = @_;
    return $self->_rows(
        q{
        SELECT itemnumber AS item, TO_DAYS(issuedate) AS `out`, TO_DAYS(returndate) AS `in`
        FROM old_issues
        WHERE itemnumber IS NOT NULL AND issuedate IS NOT NULL AND returndate IS NOT NULL AND onsite_checkout = 0
        UNION ALL
        SELECT itemnumber, TO_DAYS(issuedate), NULL
        FROM issues
        WHERE issuedate IS NOT NULL AND onsite_checkout = 0
        }
    );
}

=head2 holds

C<< { id, biblio, item, item_level, placed, waiting, cancelled, closed, suspended } >>.
C<closed> is the day the hold left the C<reserves> table, undef for a current
hold. It comes from C<timestamp>, which a later anonymisation moves, so it is
the last resort only.

=cut

sub holds {
    my ($self) = @_;
    return $self->_rows(
        q{
        SELECT reserve_id AS id, biblionumber AS biblio, itemnumber AS item, item_level_hold AS item_level,
            TO_DAYS(reservedate) AS placed, TO_DAYS(waitingdate) AS waiting, TO_DAYS(cancellationdate) AS cancelled,
            TO_DAYS(timestamp) AS closed, 0 AS suspended
        FROM old_reserves
        WHERE biblionumber IS NOT NULL AND reservedate IS NOT NULL
        UNION ALL
        SELECT reserve_id, biblionumber, itemnumber, item_level_hold,
            TO_DAYS(reservedate), TO_DAYS(waitingdate), NULL, NULL, suspend
        FROM reserves
        WHERE reservedate IS NOT NULL
        }
    );
}

=head2 items

C<< { item, biblio, itemtype, since, until } >>: the days between which the
copy could be lent. Copies that cannot be lent and have no date for it are
left out.

=cut

sub items {
    my ($self) = @_;
    return $self->_rows(
        q{
        SELECT i.itemnumber AS item, i.biblionumber AS biblio, COALESCE(i.itype, bi.itemtype) AS itemtype,
            COALESCE(TO_DAYS(i.dateaccessioned), 0) AS since,
            CASE
                WHEN i.itemlost <> 0 THEN TO_DAYS(i.itemlost_on)
                WHEN i.withdrawn <> 0 THEN TO_DAYS(i.withdrawn_on)
            END AS `until`
        FROM items i
        JOIN biblioitems bi ON bi.biblioitemnumber = i.biblioitemnumber
        WHERE i.notforloan <= 0
            AND (i.itemlost = 0 OR i.itemlost_on IS NOT NULL)
            AND (i.withdrawn = 0 OR i.withdrawn_on IS NOT NULL)
        }
    );
}

=head2 today

=cut

sub today {
    my ($self) = @_;
    return $self->{dbh}->selectrow_array('SELECT TO_DAYS(CURDATE())');
}

sub _rows {
    my ($self, $sql) = @_;
    return $self->{dbh}->selectall_arrayref($sql, {Slice => {}});
}

1;
