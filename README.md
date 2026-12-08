# Translation Layout Proof

Preflight translated UI strings before importing them from a translation handoff. For each key and locale, the tool verifies hard line breaks, grapheme budgets per line, and exact placeholder names and multiplicities. It reports missing and untracked locales, with source row numbers for correcting the handoff. Runs offline with core Perl 5.30+ modules.

```sh
perl proof.pl examples/rules.tsv examples/passing.tsv
perl proof.pl examples/rules.tsv examples/broken.tsv
prove -v t
```

The passing Canadian French checkout copy fits on two explicit lines and keeps `{amount}`. The broken handoff uses three lines, exceeds one line's budget, renames the placeholder, omits the receipt translation, and includes an untracked legacy key. Reports are deterministic JSON: exit 0 means no findings, 1 means the input was read but failed the checks, and 2 means invalid input or an I/O error (diagnostic on stderr).

## Input format

Export a UTF-8 TSV with these exact headers (columns separated by actual tabs):

- Rules: `key locale max_lines max_graphemes tokens`
- Copy: `key locale text`

Each key and locale pair must occur only once per file. Use exact-case key and locale names. Both caps are inclusive, positive integers; the grapheme cap applies to each explicit line. The final rules field is empty for no placeholders, or lists names separated by commas, e.g. `member,member,total` requires two occurrences of `{member}` and one of `{total}`. Both missing and unexpected placeholders are reported; ordering is unrestricted. Names use ASCII letters, digits and underscores, and do not start with a digit.

In the text field, write literal backslash + `n` for a forced line break, and double backslashes to represent a literal backslash. Raw tabs, quoted multiline TSV, and other escape sequences are not supported. A trailing line break counts as an empty line. UTF-8 BOMs and CRLF record endings are accepted.

A grapheme is a Unicode text cluster, not a UTF-8 byte or a terminal column: a decomposed accent or supported emoji sequence can count as one cluster. This is a preflight, not a layout engine. It does not render fonts, calculate pixel widths, wrap text, expand variable values, or parse ICU MessageFormat. Use conservative budgets and verify rendered screens separately. Cluster segmentation follows the Unicode data bundled with the installed Perl version.
