use v5.30;
use strict;
use warnings;
use utf8;
use Encode qw(encode);
use File::Temp qw(tempdir);
use FindBin;
use JSON::PP qw(decode_json);
use Test::More;

my $root = "$FindBin::Bin/..";
my $tmp = tempdir(CLEANUP => 1);
sub execute {
    my ($limits, $copy) = @_;
    open my $fh, '-|', $^X, "$root/proof.pl", $limits, $copy or die $!;
    binmode $fh, ':raw';
    local $/;
    my $output = <$fh>;
    close $fh;
    my $status = $? >> 8;
    return ($status, length($output // '') ? decode_json($output) : undef);
}
sub file {
    my ($name, $data) = @_;
    open my $fh, '>:raw', "$tmp/$name" or die $!;
    print {$fh} $data;
    close $fh or die $!;
    return "$tmp/$name";
}
my ($status, $data) = execute("$root/examples/rules.tsv", "$root/examples/passing.tsv");
is $status, 0, 'passing handoff exits zero';
is_deeply $data->{findings}, [], 'no passing findings';
is_deeply $data->{measurements}[0]{graphemes_by_line}, [16,9], 'forced newline measured';
($status, $data) = execute("$root/examples/rules.tsv", "$root/examples/broken.tsv");
is $status, 1, 'audit mismatches exit one';
is_deeply [map { $_->{kind} } @{$data->{findings}}],
    [qw(line_count line_length token_count token_count untracked_translation missing_translation)],
    'broken handoff reports length, line count, rename, and coverage';
is $data->{findings}[-1]{line}, 3, 'missing translation is traced to rules row';
my $rh = "key\tlocale\tmax_lines\tmax_graphemes\ttokens\n";
my $ch = "key\tlocale\ttext\n";
my $unicode_rules = file('unicode-rules.tsv', $rh . "badge\taz\t1\t2\t\n");
my $unicode = file('unicode.tsv', encode('UTF-8', $ch . "badge\taz\te\x{301}👩‍💻\n"));
($status, $data) = execute($unicode_rules, $unicode);
is $status, 0, 'decomposed accent and joined emoji fit two clusters';
is_deeply $data->{measurements}[0]{graphemes_by_line}, [2], 'not counted as bytes or code points';
my $dup_rule = file('repeat.tsv', $rh . "counter\ten\t1\t15\tn,n\n");
my $dup_copy = file('text.tsv', $ch . "counter\ten\t{n}\n");
($status, $data) = execute($dup_rule, $dup_copy);
is $status, 1, 'missing repeated placeholder caught';
is $data->{findings}[0]{detail}, '{n}: got 1, expected 2', 'multiplicity explained';
is(((execute($dup_rule, file('double.tsv', $ch . "counter\ten\t{n}\ncounter\ten\t{n}\n")))[0]), 2, 'duplicate row is invalid');
is(((execute($unicode_rules, file('invalid.tsv', $ch . "badge\taz\t\xff\n")))[0]), 2, 'malformed UTF-8 is invalid');
is(((execute($unicode_rules, file('escape.tsv', $ch . "badge\taz\t" . '\\z' . "\n")))[0]), 2, 'unknown escape is invalid');
my $escape_rule = file('backslash-rules.tsv', $rh . "badge\taz\t1\t3\t\n");
($status, $data) = execute($escape_rule, file('backslash.tsv', $ch . "badge\taz\t" . 'x\\\\n' . "\n"));
is $status, 0, 'escaped backslash followed by n is not a forced line break';
is_deeply $data->{measurements}[0]{graphemes_by_line}, [3], 'escaped backslash is one grapheme';
done_testing;
