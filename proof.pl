#!/usr/bin/env perl
use v5.30;
use strict;
use warnings;
use Encode qw(decode FB_CROAK);
use JSON::PP;
binmode STDOUT, ':raw';
binmode STDERR, ':encoding(UTF-8)';

sub table {
    my ($path, @columns) = @_;
    open my $fh, '<:raw', $path or die "Cannot read $path: $!\n";
    my $header = <$fh> // '';
    $header =~ s/\r?\n\z//;
    $header =~ s/\A\xef\xbb\xbf//;
    die "$path:1: expected header: " . join(' ', @columns) . "\n"
        unless $header eq join("\t", @columns);
    my %result;
    while (my $raw = <$fh>) {
        my $n = $.;
        $raw =~ s/\r?\n\z//;
        my $row = eval { decode('UTF-8', $raw, FB_CROAK) };
        die "$path:$n: invalid UTF-8\n" if $@;
        my @cells = split /\t/, $row, -1;
        die "$path:$n: expected " . scalar(@columns) . " fields\n"
            unless @cells == @columns;
        my ($key, $locale) = @cells;
        die "$path:$n: invalid key or locale\n"
            unless $key =~ /\A[A-Za-z0-9_.-]+\z/ && $locale =~ /\A[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*\z/;
        my $id = "$key\t$locale";
        die "$path:$n: duplicate $key ($locale)\n" if exists $result{$id};
        $result{$id} = [ $n, @cells[2 .. $#cells] ];
    }
    close $fh or die "$path: $!\n";
    return \%result;
}

sub unescape {
    my ($value, $where) = @_;
    die "$where: only \\n and \\\\ escapes are supported\n"
        if $value =~ /\G(?:[^\\]|\\[n\\])*\\(?:[^n\\]|\z)/;
    $value =~ s/\\([n\\])/$1 eq 'n' ? "\n" : "\\"/ge;
    return $value;
}

sub run {
    my ($rules, $copy) = @_;
    my $limits = table($rules, qw(key locale max_lines max_graphemes tokens));
    my $copy_by_id = table($copy, qw(key locale text));
    my @findings;
    my @measurements;
    for my $id (sort keys %{ { %$limits, %$copy_by_id } }) {
        my ($key, $locale) = split /\t/, $id;
        my $entry = $limits->{$id};
        my $translation = $copy_by_id->{$id};
        my $report = sub {
            my ($kind, $detail, $source, $line) = @_;
            push @findings, { key => $key, locale => $locale, kind => $kind,
                              detail => $detail, source => $source, line => $line };
        };
        my ($rule_line, $max_lines, $max_graphemes, $required);
        if ($entry) {
            ($rule_line, $max_lines, $max_graphemes, $required) = @$entry;
            die "$rules:$rule_line: limits must be positive integers up to 1000000\n"
                if grep { !/\A[1-9][0-9]{0,6}\z/ || $_ > 1_000_000 } ($max_lines, $max_graphemes);
            die "$rules:$rule_line: tokens must be comma-separated names\n"
                unless $required =~ /\A(?:[A-Za-z_][A-Za-z0-9_]*(?:,[A-Za-z_][A-Za-z0-9_]*)*)?\z/;
        }
        if (!$translation) {
            $report->('missing_translation', 'No translation for this locale', 'rules', $rule_line);
            next;
        }
        my ($line_no, $raw_value) = @$translation;
        my $value = unescape($raw_value, "$copy:$line_no");
        unless ($entry) {
            $report->('untracked_translation', 'No rule for this key and locale', 'copy', $line_no);
            next;
        }
        my @lines = length($value) ? split(/\n/, $value, -1) : ('');
        my @lengths = map { my $s = $_; my $count = () = $s =~ /\X/g; $count } @lines;
        push @measurements, { key => $key, locale => $locale, graphemes_by_line => \@lengths };
        if ($value !~ /\S/) {
            $report->('blank_translation', 'Translation contains no visible copy', 'copy', $line_no);
        }
        if (@lines > $max_lines) {
            $report->('line_count', scalar(@lines) . " lines (max $max_lines)", 'copy', $line_no);
        }
        for my $index (0 .. $#lengths) {
            next if $lengths[$index] <= $max_graphemes;
            $report->('line_length', 'Explicit line ' . ($index + 1) .
                ": $lengths[$index] graphemes (max $max_graphemes)", 'copy', $line_no);
        }
        my (%expected, %actual);
        $expected{$_}++ for split /,/, $required;
        $actual{$1}++ while $value =~ /\{([A-Za-z_][A-Za-z0-9_]*)\}/g;
        for my $name (sort keys %{ { %expected, %actual } }) {
            my ($needed, $found) = ($expected{$name} // 0, $actual{$name} // 0);
            next if $needed == $found;
            $report->('token_count', "{$name}: got $found, expected $needed", 'copy', $line_no);
        }
    }
    print JSON::PP->new->utf8->canonical->pretty->encode(
        { findings => \@findings, measurements => \@measurements }
    );
    return @findings ? 1 : 0;
}

if (@ARGV != 2) {
    print STDERR "Usage: perl proof.pl rules.tsv copy.tsv\n";
    exit 2;
}
my $status = eval { run(@ARGV) };
if ($@) { print STDERR $@; exit 2; }
exit $status;
