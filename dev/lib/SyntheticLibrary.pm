package SyntheticLibrary;

# SPDX-License-Identifier: GPL-3.0-or-later

use Modern::Perl;

use List::Util qw(first max min);

use constant {
    SUNDAY       => 2,                     # TO_DAYS % 7
    PERIOD       => {BK => 28, MU => 7},
    MAX_RENEWALS => 3,
    PICKUP_DAYS  => 7,
};

=head1 NAME

SyntheticLibrary - an invented library, played day by day (test data only)

=head1 DESCRIPTION

Produces loans and holds for a test database. It is written on its own terms
and shares no code or assumptions with the estimator. The behaviour is made
up, not measured: early, late and renewed loans, slow and quick titles,
bestsellers, extra copies bought when the queue grows, lost copies, transport
between libraries, uncollected, cancelled and suspended holds, item-level
holds, Sundays closed and longer loans in summer.

=head1 METHODS

=head2 new( { from, to, branches, titles, patrons, local_priority } )

C<from> and C<to> are day numbers as in MariaDB's C<TO_DAYS>.

=cut

sub new {
    my ($class, $params) = @_;
    my $self = bless {%{$params}, agenda => {}, title => [], item => [], loan => [], hold => [],}, $class;
    $self->_add_title($_) for 1 .. $params->{titles};
    return $self;
}

=head2 play

Runs the whole span. Afterwards C<title>, C<item>, C<loan> and C<hold> hold the rows.

=cut

sub play {
    my ($self) = @_;
    for my $day ($self->{from} .. $self->{to}) {

        # An event may plan another one for the same day.
        while (my $event = shift @{$self->{agenda}{$day} // []}) {
            my ($method, @args) = @{$event};
            $self->$method($day, @args);
        }
        delete $self->{agenda}{$day};
        $self->_title_day($day, $_) for @{$self->{title}};
    }
    return $self;
}

sub _add_title {
    my ($self, $number) = @_;
    my $rate  = min(0.5, 0.008 / (rand() + 0.003)**0.75);
    my $hit   = rand() < 0.25;
    my $since = $hit ? $self->{from} + int(rand($self->{to} - $self->{from})) : $self->{from} - 1;
    my $title = {
        number   => $number,
        itemtype => rand() < 0.85 ? 'BK' : 'MU',
        rate     => $rate,
        hit      => $hit,
        since    => $since,
        pace     => exp(0.25 * _gauss()),
        queue    => [],
        items    => [],
        ordered  => 0,
    };
    push @{$self->{title}}, $title;
    $self->_add_item($since, $title) for 1 .. min(8, 1 + int($rate * 22 + rand));
    return;
}

sub _add_item {
    my ($self, $day, $title) = @_;
    my $item
        = {number => scalar @{$self->{item}}, title => $title, home => $self->_branch, since => $day, state => 'free',};
    $item->{at} = $item->{home};
    push @{$self->{item}},   $item;
    push @{$title->{items}}, $item;
    return $item;
}

# Events, called by name from play().

sub on_new_copy {
    my ($self, $day, $title) = @_;
    $title->{ordered}--;
    $self->_dispatch($day, $self->_add_item($day, $title));
    return;
}

sub _title_day {
    my ($self, $day, $title) = @_;
    return if $day < $title->{since};

    for my $hold (@{$title->{queue}}) {
        delete $hold->{suspended_until}               if $hold->{suspended_until} && $hold->{suspended_until} <= $day;
        @{$hold}{qw(cancelled closed)} = ($day, $day) if rand() < 0.004;
    }
    @{$title->{queue}} = grep { !defined $_->{closed} } @{$title->{queue}};

    my $copies = scalar(grep { $_->{state} ne 'lost' } @{$title->{items}}) + $title->{ordered};
    if (@{$title->{queue}} > 10 * max(1, $copies) && rand() < 0.1) {
        $title->{ordered}++;
        $self->_plan($day + 25 + int(rand 40), 'on_new_copy', $title);
    }

    my $rate = $title->{rate};
    $rate *= 1 + 14 * exp(-($day - $title->{since}) / 70) if $title->{hit};
    for (1 .. _poisson($rate)) {
        my $free = first { $_->{state} eq 'free' } @{$title->{items}};
        if ($free && !@{$title->{queue}} && rand() < 0.65 && !_closed($day)) {
            $self->_lend($day, $free, $self->_patron);
        }
        elsif ($free || rand() < 0.6) {
            $self->_place_hold($day, $title);
        }
    }
    return;
}

sub _place_hold {
    my ($self, $day, $title) = @_;
    my $hold = {
        number => scalar @{$self->{hold}},
        title  => $title,
        patron => $self->_patron,
        branch => $self->_branch,
        placed => $day,
    };
    $hold->{suspended_until} = $day + 14 + int(rand 46)                 if rand() < 0.03;
    $hold->{item_level}      = $title->{items}[rand @{$title->{items}}] if rand() < 0.03;
    delete $hold->{item_level} if $hold->{item_level} && $hold->{item_level}{state} eq 'lost';
    push @{$self->{hold}},   $hold;
    push @{$title->{queue}}, $hold;
    for my $item (grep { $_->{state} eq 'free' } @{$title->{items}}) {
        last if defined $hold->{caught};
        $self->_dispatch($day, $item, 1 + int(rand 3));
    }
    return;
}

# Gives a copy that is in hand to the next hold, or leaves it on the open shelf.
sub _dispatch {
    my ($self, $day, $item, $delay) = @_;
    my @able
        = grep { !$_->{suspended_until} && (!$_->{item_level} || $_->{item_level} == $item) } @{$item->{title}{queue}};
    my $hold;
    $hold = first { $_->{branch} eq $item->{home} } @able if $self->{local_priority};
    $hold //= $able[0];
    if (!$hold) {
        $item->{state} = 'free';
        return;
    }
    $hold->{caught} = $item;
    $item->{state}  = 'moving';
    @{$item->{title}{queue}} = grep { $_ != $hold } @{$item->{title}{queue}};
    $delay //= rand() < 0.85 ? 0 : 1;
    $delay += 1 + int(rand 3) + (rand() < 0.2 ? 3 : 0) if $item->{at} ne $hold->{branch};
    my $arrival = _open_day($day + $delay);
    return $self->on_arrival($day, $item, $hold) if $arrival == $day;
    $self->_plan($arrival, 'on_arrival', $item, $hold);
    return;
}

sub on_arrival {
    my ($self, $day, $item, $hold) = @_;
    $item->{at}   = $hold->{branch};
    $hold->{item} = $item;
    if (rand() < 0.02) {
        $hold->{closed} = $day;
        return $self->_lend($day, $item, $hold->{patron});
    }
    $hold->{waiting} = $day;
    $item->{state}   = 'shelf';
    if (rand() < 0.08) {
        $self->_plan(_open_day($day + PICKUP_DAYS + 1), 'on_uncollected', $item, $hold);
    }
    else {
        $self->_plan(_open_day($day + min(PICKUP_DAYS, int(-2.5 * log(1 - rand)))), 'on_collected', $item, $hold);
    }
    return;
}

sub on_collected {
    my ($self, $day, $item, $hold) = @_;
    $hold->{closed} = $day;
    return $self->_lend($day, $item, $hold->{patron});
}

sub on_uncollected {
    my ($self, $day, $item, $hold) = @_;
    @{$hold}{qw(cancelled closed)} = ($day, $day);
    return $self->_dispatch($day, $item);
}

sub _lend {
    my ($self, $day, $item, $patron) = @_;
    my $period = PERIOD->{$item->{title}{itemtype}};
    my $loan   = {
        item     => $item,
        patron   => $patron,
        out      => $day,
        due      => $day + $period + (_summer($day) && $period > 7 ? 14 : 0),
        renewals => 0,
        branch   => $item->{at},
    };
    push @{$self->{loan}}, $loan;
    $item->{state} = 'loan';
    my $wanted = max(1, int($period * 0.8 * $item->{title}{pace} * exp(0.55 * _gauss())));
    if ($day + $wanted < $loan->{due}) {
        $self->_plan(_open_day($day + $wanted), 'on_return', $loan);
    }
    else {
        $self->_plan($loan->{due}, 'on_due', $loan);
    }
    return;
}

sub on_due {
    my ($self, $day, $loan) = @_;
    my $luck = rand;
    if ($luck < 0.005) {
        $self->_plan($day + 90, 'on_lost', $loan);
    }
    elsif ($luck < 0.55 && !@{$loan->{item}{title}{queue}} && $loan->{renewals} < MAX_RENEWALS) {
        my $period = PERIOD->{$loan->{item}{title}{itemtype}};
        $loan->{renewals}++;
        $loan->{renewed} = $day;
        $loan->{due} += $period;
        my $more = 1 + int(rand($period * 1.6));
        $self->_plan($more < $period ? (_open_day($day + $more), 'on_return', $loan) : ($loan->{due}, 'on_due', $loan));
    }
    elsif ($luck < 0.8) {
        $self->_plan(_open_day($day + int(rand 2)), 'on_return', $loan);
    }
    else {
        $self->_plan(_open_day($day + 1 + int(-9 * log(1 - rand))), 'on_return', $loan);
    }
    return;
}

sub on_return {
    my ($self, $day, $loan) = @_;
    $loan->{in} = $day;
    my $item = $loan->{item};
    $item->{at} = $self->_branch if rand() < 0.15;
    return $self->_dispatch($day, $item);
}

sub on_lost {
    my ($self, $day, $loan) = @_;
    $loan->{in}          = $day;
    $loan->{item}{state} = 'lost';
    $loan->{item}{until} = $day;
    return;
}

sub _plan {
    my ($self, $day, $method, @args) = @_;
    push @{$self->{agenda}{$day}}, [$method, @args];
    return;
}

sub _branch {
    my ($self) = @_;
    my $branches = $self->{branches};
    return $branches->[int(@{$branches} * rand()**1.5)];
}

sub _patron {
    my ($self) = @_;
    return int(rand $self->{patrons});
}

sub _closed { return shift() % 7 == SUNDAY }

sub _open_day {
    my ($day) = @_;
    return _closed($day) ? $day + 1 : $day;
}

# Roughly June and July.
sub _summer {
    my ($day) = @_;
    my $of_year = ($day - 1) % 365.2425;
    return $of_year >= 151 && $of_year < 212;
}

sub _gauss { return sqrt(-2 * log(1 - rand)) * cos(6.283185307 * rand) }

sub _poisson {
    my ($mean) = @_;
    my ($limit, $count, $product) = (exp(-$mean), 0, rand);
    while ($product > $limit) {
        $count++;
        $product *= rand;
    }
    return $count;
}

1;
