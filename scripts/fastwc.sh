#!/usr/bin/env bash
# Fast line count for files where every line is the same length (e.g. g6
# pool files for a fixed n -- g6 encoding is fixed-width per size). Avoids
# a full scan (wc -l) by dividing the file size by the first line's byte
# length (including its trailing newline), which is O(1) regardless of
# file size.
#
# Not valid for files with mixed line lengths (e.g. multi-size g6 pools,
# or the last line missing a trailing newline) -- use plain `wc -l` there.
#
# Usage: fastwc.sh FILE [FILE...]

set -u

for f in "$@"; do
    if [ ! -f "$f" ]; then
        echo "fastwc.sh: $f: No such file" >&2
        continue
    fi
    # -L: follow symlinks -- gluing/data/ has several symlinked pool files
    # (e.g. ge7_7_7/), and plain `stat -c%s` reports the SYMLINK's own
    # size (the byte length of the target path string) rather than the
    # target file's real size, while `head -1` below transparently
    # follows the link to the real content -- that mismatch silently
    # produced nonsense (a 10MB/158,274-line file reported as "1 line",
    # caught 2026-09-01 when it disagreed with a real `wc -l`).
    size=$(stat -L -c%s "$f")
    if [ "$size" -eq 0 ]; then
        echo "0 $f"
        continue
    fi
    linelen=$(head -1 "$f" | wc -c)
    if [ "$linelen" -eq 0 ]; then
        echo "0 $f"
        continue
    fi
    echo "$((size / linelen)) $f"
done
