package Koha::Plugin::Waitspan::History;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use C4::Context;

=head1 NAME

Koha::Plugin::Waitspan::History - reads circulation history, read-only

=head1 DESCRIPTION

The only module that knows Koha's circulation tables. Every date becomes a day
number (C<TO_DAYS>), so the rest of the code works with plain integers.

Patron and staff numbers are never selected.

=head1 METHODS

=head2 new( { dbh, since, biblio } )

C<since> is the first day to read; what ended before is left out. C<biblio>
limits everything to one title. Without it only titles that somebody has placed
a hold on are read.

=cut

sub new {
    my ($class, $params) = @_;
    return bless {dbh => $params->{dbh}, since => $params->{since} // 0, biblio => $params->{biblio}}, $class;
}

=head2 loans

C<< { item, out, in } >>, C<in> is undef while the copy is out.

=cut

sub loans {
    my ($self) = @_;
    my ($titles, @title) = $self->_titles('i.biblionumber');
    return $self->_rows(
        qq{
        SELECT l.itemnumber AS item, TO_DAYS(l.issuedate) AS `out`, TO_DAYS(l.returndate) AS `in`
        FROM old_issues l
        JOIN items i ON i.itemnumber = l.itemnumber
        WHERE l.issuedate IS NOT NULL AND TO_DAYS(l.returndate) >= ? AND l.onsite_checkout = 0 AND $titles
        UNION ALL
        SELECT l.itemnumber, TO_DAYS(l.issuedate), NULL
        FROM issues l
        JOIN items i ON i.itemnumber = l.itemnumber
        WHERE l.issuedate IS NOT NULL AND l.onsite_checkout = 0 AND $titles
        }, $self->{since}, @title, @title
    );
}

=head2 holds

C<< { id, biblio, item, item_level, placed, waiting, cancelled, closed, suspended, priority, limited } >>.
C<closed> is the day the hold left the C<reserves> table, undef for a current
hold. It comes from C<timestamp>, which a later anonymisation moves, so it is
the last resort only. C<priority> is the place in the queue of a current hold,
0 once a copy has been caught for it. C<limited> marks a hold that only some
copies can fill (one item type or one item group).

=cut

sub holds {
    my ($self) = @_;
    my ($title, @title)
        = defined $self->{biblio} ? ('biblionumber = ?', $self->{biblio}) : ('biblionumber IS NOT NULL');
    return $self->_rows(
        qq{
        SELECT reserve_id AS id, biblionumber AS biblio, itemnumber AS item, item_level_hold AS item_level,
            TO_DAYS(reservedate) AS placed, TO_DAYS(waitingdate) AS waiting, TO_DAYS(cancellationdate) AS cancelled,
            TO_DAYS(timestamp) AS closed, 0 AS suspended, NULL AS priority, 0 AS limited
        FROM old_reserves
        WHERE $title AND reservedate IS NOT NULL AND TO_DAYS(timestamp) >= ?
        UNION ALL
        SELECT reserve_id, biblionumber, itemnumber, item_level_hold,
            TO_DAYS(reservedate), TO_DAYS(waitingdate), NULL, NULL, suspend, priority,
            itemtype IS NOT NULL OR item_group_id IS NOT NULL
        FROM reserves
        WHERE $title AND reservedate IS NOT NULL
        }, @title, $self->{since}, @title
    );
}

=head2 items

C<< { item, biblio, itemtype, since, until } >>: the days between which the
copy could be lent. Left out are copies that cannot be lent and have no date
for it, copies that are only on order, and damaged ones where Koha does not
allow holds on them.

=cut

sub items {
    my ($self) = @_;
    my ($titles, @title) = $self->_titles('i.biblionumber');
    my $itemtype = C4::Context->preference('item-level_itypes') ? 'COALESCE(i.itype, bi.itemtype)' : 'bi.itemtype';
    my $damaged  = C4::Context->preference('AllowHoldsOnDamagedItems') ? q{} : 'AND i.damaged = 0';
    return $self->_rows(
        qq{
        SELECT i.itemnumber AS item, i.biblionumber AS biblio, $itemtype AS itemtype,
            COALESCE(TO_DAYS(i.dateaccessioned), 0) AS since,
            CASE
                WHEN i.itemlost <> 0 THEN TO_DAYS(i.itemlost_on)
                WHEN i.withdrawn <> 0 THEN TO_DAYS(i.withdrawn_on)
            END AS `until`
        FROM items i
        JOIN biblioitems bi ON bi.biblioitemnumber = i.biblioitemnumber
        LEFT JOIN itemtypes t ON t.itemtype = $itemtype
        WHERE i.notforloan = 0 AND COALESCE(t.notforloan, 0) = 0 $damaged
            AND (i.itemlost = 0 OR i.itemlost_on IS NOT NULL)
            AND (i.withdrawn = 0 OR i.withdrawn_on IS NOT NULL)
            AND $titles
        ORDER BY i.itemnumber
        }, @title
    );
}

=head2 today

=cut

sub today {
    my ($self) = @_;
    return $self->{dbh}->selectrow_array('SELECT TO_DAYS(CURDATE())');
}

sub _titles {
    my ($self, $column) = @_;
    return ("$column = ?", $self->{biblio}) if defined $self->{biblio};
    return "(EXISTS (SELECT 1 FROM reserves r WHERE r.biblionumber = $column)"
        . " OR EXISTS (SELECT 1 FROM old_reserves r WHERE r.biblionumber = $column))";
}

sub _rows {
    my ($self, $sql, @bind) = @_;
    return $self->{dbh}->selectall_arrayref($sql, {Slice => {}}, @bind);
}

1;
