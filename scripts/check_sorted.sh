#!/bin/bash
# check_sorted.sh FILE ... (2026-11-07, the user): every input chunk of a window-screen launch package must be sorted
# (LC_ALL=C, by the g6 string = the first field) so that glue_mac / pool_filter --prefix-reuse can reuse the row levels of
# consecutive graphs (2026-11-07: sorted input ~20-26% faster in glue_mac). Launch packages call this before starting and
# stop if it fails. .zst files are read through zstd -dc. Duplicates are allowed (sort -c, not -u). Streams; constant
# memory. Prints one line per file ("sorted: <file> (<n> lines)" or "NOT SORTED: <file>: <sort's message>"); exit 0 if
# every file is sorted, 1 if any is not, 2 on a usage error or an unreadable file.
set -u
[ $# -ge 1 ] || { echo "usage: check_sorted.sh FILE ..." >&2; exit 2; }
export LC_ALL=C
bad=0
for f in "$@"; do
    [ -r "$f" ] || { echo "UNREADABLE: $f" >&2; exit 2; }
    if [[ "$f" == *.zst ]]; then src() { zstd -dc -- "$f"; }; else src() { cat -- "$f"; }; fi
    msg=$(src | cut -d' ' -f1 | sort -c 2>&1); rc=$?
    if [ $rc -eq 0 ]; then echo "sorted: $f ($(src | wc -l) lines)"; else echo "NOT SORTED: $f: ${msg#sort: }"; bad=1; fi
done
exit $bad
