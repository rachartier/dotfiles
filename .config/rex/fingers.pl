#!/usr/bin/perl
# tmux-fingers for Rex: init.lua's fingers action runs this in a floating layer
# laid over a pane. It shows the pane's screen dimmed, with a hint on every
# match. Typing a hint copies the match (OSC 52); typing it in uppercase also
# types it into the pane. Escape cancels.
# Usage: fingers.pl BLOCK_ID ROWS COLUMNS (the pane's size)
use strict;
use warnings;
use utf8;
use Encode qw(decode);

my ($block, $rows, $columns) = @ARGV;
die "usage: fingers.pl BLOCK_ID ROWS COLUMNS\n"
    unless defined $columns && "$rows $columns" =~ /^\d+ \d+$/;

my $rex_here = "$ENV{HOME}/.config/rex/rex-here";

# The @fingers-* settings from tmux.conf.
my $ALPHABET = 'qsdfjklmazeruiopwxcvbn';    # azerty
my $HINT = "\e[30;44;1m";                     # fg=black,bg=blue,bold
my $HIGHLIGHT = "\e[37m";                     # fg=white
my $BACKDROP = "\e[90m";                      # fg=colour8
my $RESET = "\e[0m";

# fingers' built-ins plus the @fingers-pattern-* from tmux.conf, scanned as one
# regex: the leftmost match wins and matches don't overlap; at the same
# column, the earlier pattern wins. Each pattern has exactly one capture group,
# the part to copy.
my @patterns = (
    q{(?<match>(?:https?|git|ssh|ftp|file)://[^\s"'<>()\[\]]+)},
    q{\b(?<match>[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b},
    q{\b(?<match>\d{1,3}(?:\.\d{1,3}){3})\b},
    q{(?<match>[\w./-]+:\d+(?::\d+)?)},
    q{(?<match>(?:~|\.{1,2})?(?:/[\w.@~-]+)+/?)},
    q{(?<match>[a-zA-Z0-9_-]+\.[a-zA-Z0-9]+)(?:\s|$)},
    q{^[A-Z0-9_]+=(?<match>.*)},
    q{"(?<match>[^"]+)"},
    q{(?<match>git push --set-upstream .*)},
    q{\b(?<match>[0-9a-f]{7,40})\b},
);
my $joined = join '|', map {"(?:$_)"} @patterns;
my $ANY = qr/$joined/;

# The pane's visible screen: the last ROWS lines of its capture.
sub read_screen {
    open my $capture, '-|', $rex_here, 'capture', '-b', $block
        or die "fingers: cannot run rex-here: $!\n";
    my @lines = map { chomp; decode('UTF-8', $_) } <$capture>;
    close $capture or die "fingers: rex capture failed\n";
    splice @lines, 0, @lines - $rows if @lines > $rows;
    return @lines;
}

# Matches as { row, start, end, text }, top to bottom.
sub find_matches {
    my @lines = @_;
    my @found;
    for my $row (0 .. $#lines) {
        local $_ = $lines[$row];
        while (/$ANY/g) {
            for my $group (1 .. $#-) {
                next unless defined $-[$group];
                my ($start, $end) = ($-[$group], $+[$group]);
                push @found, { row => $row, start => $start, end => $end,
                    text => substr($_, $start, $end - $start) }
                    if $end - $start > 2;
                last;
            }
        }
    }
    return @found;
}

# Prefix-free hints: one letter each while they suffice, else two letters each.
sub hint_labels {
    my ($count) = @_;
    my @letters = split //, $ALPHABET;
    return @letters[0 .. $count - 1] if $count <= @letters;
    my @pairs = map { my $first = $_; map {"$first$_"} @letters } @letters;
    return @pairs[0 .. ($count <= @pairs ? $count : @pairs) - 1];
}

my @lines = read_screen();
my @matches = find_matches(@lines);
exit 0 unless @matches;

# Like fingers: the same text gets the same hint, and the shortest hints go to
# the bottom of the screen, where the latest output is.
my (%hint_of, %text_of, @texts);
for my $match (reverse @matches) {
    push @texts, $match->{text} unless exists $hint_of{ $match->{text} };
    $hint_of{ $match->{text} } = undef;
}
my @labels = hint_labels(scalar @texts);
for my $i (0 .. $#labels) {
    $hint_of{ $texts[$i] } = $labels[$i];
    $text_of{ $labels[$i] } = $texts[$i];
}

sub draw {
    my $width = $columns;
    # Drawing more lines than the layer has scrolls it, which shifts every row.
    my ($own_rows) = split ' ', `stty size </dev/tty 2>/dev/null` || "$rows";
    my $last = $#lines < $own_rows - 1 ? $#lines : $own_rows - 1;
    my %spans;
    for my $match (@matches) {
        push @{ $spans{ $match->{row} } }, $match if defined $hint_of{ $match->{text} };
    }
    my $out = "\e[H\e[2J";
    for my $row (0 .. $last) {
        my $line = substr($lines[$row], 0, $width);
        my $column = 0;
        my $text = '';
        for my $span (@{ $spans{$row} || [] }) {
            last if $span->{start} >= length $line;
            my $hint = $hint_of{ $span->{text} };
            my $rest = substr($line, $span->{start} + length $hint, $span->{end} - $span->{start} - length $hint);
            $text .= $BACKDROP . substr($line, $column, $span->{start} - $column)
                . $HINT . $hint . $RESET . $HIGHLIGHT . $rest . $RESET;
            $column = $span->{end};
        }
        $text .= $BACKDROP . substr($line, $column) if $column < length $line;
        $out .= $text . $RESET . ($row < $last ? "\r\n" : '');
    }
    print encode_line($out);
}

sub encode_line { return Encode::encode('UTF-8', $_[0]) }

sub copy {
    my ($text) = @_;
    require MIME::Base64;
    my $data = MIME::Base64::encode_base64(Encode::encode('UTF-8', $text), '');
    open my $tty, '>', '/dev/tty' or die "fingers: /dev/tty: $!\n";
    print {$tty} "\e]52;c;$data\a";
    close $tty;
}

$| = 1;
# -isig: Ctrl-C arrives as a key, so the exit below still runs END.
system 'stty', '-echo', '-icanon', '-isig', 'min', '1';

# Closing the layer would focus whichever pane Rex picks; give focus back
# first, so the layer closes unfocused.
END {
    system 'stty', 'sane';
    system $rex_here, 'focus', '--', $block;
}
print "\e[?25l";    # hide the cursor

# The layer gets its real size a moment after it opens.
$SIG{WINCH} = \&draw;
draw();

my $typed = '';
while (1) {
    my $read = sysread STDIN, my $key, 1;
    # The WINCH redraw interrupts the read; that isn't the end of input.
    next if !defined $read && $!{EINTR};
    last unless $read;
    exit 0 if $key eq "\e" || $key eq "\cC";
    $typed .= $key;
    my $hint = lc $typed;
    if (exists $text_of{$hint}) {
        my $text = $text_of{$hint};
        copy($text);
        system $rex_here, 'send', '-b', $block, '--', $text if $typed =~ /[A-Z]/;
        exit 0;
    }
    $typed = '' unless grep { index($_, $hint) == 0 } keys %text_of;
}
