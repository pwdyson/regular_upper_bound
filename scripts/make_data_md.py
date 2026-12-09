#!/usr/bin/env python3
"""make_data_md.py (2026-12-08) -- write the data release's DATA.md from the staging manifest.

Usage: python3 -I scripts/make_data_md.py MANIFEST.tsv HEAD.md NOTES.tsv [--data DIR] [--stored DIR] [--xz DIR] > DATA.md

  MANIFEST.tsv  the staging manifest (header line, then: file, bytes_uncompressed, lines, md5_uncompressed, stored_as,
                md5_stored); file = <family>/<name>, family = ge6_s_t or eq6_s_t
  HEAD.md       hand-written text printed first (what the files are, formats, how to check them)
  NOTES.tsv     file <TAB> one-line description [<TAB> order], for files not named <family>_n<order>.g6 (result
                lists); with an order the file is shown as that order's complete catalogue
  --data DIR    the data directory holding <family>/<family>_counts.txt ("COUNT <order> <graphs>" lines): orders
                counted there but not in the manifest are listed as "not stored (counted; too large to keep)" with
                their counts; an order between known ones with no count as "not generated"
  --stored DIR  the staging directory: the size of each stored compressed file is shown
  --xz DIR      a directory of xz alternatives (<family>/<name>.xz): their size is shown beside the zstd one

One table per family (R_ge6 first, then R_eq6; by s, t): order or file, graphs, bytes, md5 of the uncompressed file, and
where it is stored (the bundle small_files.tar.zst, or its own compressed file). Files under 50 MB are also on GitHub
(uncompressed). Every row of the manifest appears exactly once; the totals line checks that.
"""
import os
import re
import sys

SMALL = 50 * 1000 * 1000


def usage():
    sys.exit(__doc__.split("\n\n")[1])


def main(argv):
    pos, opt = [], {}
    i = 0
    while i < len(argv):
        if argv[i] in ("--data", "--stored", "--xz"):
            if i + 1 >= len(argv):
                usage()
            opt[argv[i]] = argv[i + 1]
            i += 2
        else:
            pos.append(argv[i])
            i += 1
    if len(pos) != 3:
        usage()
    man, head, notes_f = pos
    notes = {}
    with open(notes_f) as f:
        for ln in f:
            if ln.startswith("#") or not ln.strip():
                continue
            p = ln.rstrip("\n").split("\t")
            notes[p[0]] = (p[1] if len(p) > 1 else "", int(p[2]) if len(p) > 2 and p[2] else None)
    fams = {}
    nrows = 0
    with open(man) as f:
        hdr = f.readline().rstrip("\n").split("\t")
        if hdr[:5] != ["file", "bytes_uncompressed", "lines", "md5_uncompressed", "stored_as"]:
            sys.exit("make_data_md: unexpected manifest header: %s" % hdr)
        for ln in f:
            c = ln.rstrip("\n").split("\t")
            if len(c) < 5:
                sys.exit("make_data_md: short manifest line: %r" % ln)
            fam = c[0].split("/")[0]
            if not re.fullmatch(r"(ge6|eq6)_[0-9]+_[0-9]+", fam):
                sys.exit("make_data_md: file outside a family directory: %s" % c[0])
            fams.setdefault(fam, []).append(c)
            nrows += 1

    def fam_key(fm):
        r, s, t = fm.split("_")
        return (0 if r == "ge6" else 1, int(s), int(t))

    def order(name):
        m = re.search(r"_n([0-9]+)\.g6$", name)
        return int(m.group(1)) if m else None

    def gb(b):
        return "%.2f GB" % (b / 1e9) if b >= 1e8 else "%.1f MB" % (b / 1e6)

    out = sys.stdout
    with open(head) as f:
        out.write(f.read().rstrip("\n") + "\n")
    tot_files = tot_bytes = tot_lines = 0
    for fam in sorted(fams, key=fam_key):
        r, s, t = fam.split("_")
        out.write("\n### %s: (%s,%s)-graphs of R_%s\n\n" % (fam, s, t, r))
        out.write("| order / file | graphs | bytes | md5 (uncompressed) | stored |\n|---|---|---|---|---|\n")
        rows = fams[fam]
        cat = {order(c[0].split("/")[1]): c for c in rows
               if re.fullmatch(r"%s_n[0-9]+\.g6" % fam, c[0].split("/")[1])}
        other = [c for c in rows if order(c[0].split("/")[1]) not in cat or cat[order(c[0].split("/")[1])] is not c]
        counted = {}
        # counts only for a family whose counts file is itself in the manifest (a family shipped as a catalogue)
        if "--data" in opt and any(c[0] == "%s/%s_counts.txt" % (fam, fam) for c in rows):
            cf = os.path.join(opt["--data"], fam, fam + "_counts.txt")
            if os.path.exists(cf):
                with open(cf) as f:
                    for ln in f:
                        p = ln.split()
                        if len(p) == 3 and p[0] == "COUNT":
                            counted[int(p[1])] = int(p[2])
        # a NOTES order column marks a differently named file as that order's complete catalogue
        named = {notes[c[0]][1]: c for c in other if c[0] in notes and notes[c[0]][1] is not None}
        known = set(cat) | set(counted) | set(named)
        span = set(range(min(known), max(known) + 1)) if known and counted else known
        for n in sorted(span):
            if n not in known:   # an order between stored ones with no count line
                out.write("| %d | -- | -- | -- | not generated |\n" % n)
            elif n in cat:
                out.write(row(cat[n], str(n), opt, gb))
            elif n in named:
                c = named[n]
                out.write(row(c, "%d: `%s`, %s" % (n, c[0].split("/")[1], notes[c[0]][0]), opt, gb))
            elif counted[n] == 0:
                out.write("| %d | 0 | -- | -- | none exist |\n" % n)
            else:
                out.write("| %d | %s | -- | -- | not stored (counted; too large to keep) |\n" % (n, format(counted[n], ",")))
        for c in sorted(other, key=lambda c: c[0]):
            if any(c is v for v in named.values()):
                continue
            name = c[0].split("/")[1]
            label = "`%s`" % name + (": " + notes[c[0]][0] if c[0] in notes else "")
            out.write(row(c, label, opt, gb))
        for c in rows:
            tot_files += 1
            tot_bytes += int(c[1])
            tot_lines += int(c[2])
    if tot_files != nrows:
        sys.exit("make_data_md: %d rows written, manifest has %d" % (tot_files, nrows))
    out.write("\nIn all: %d files, %s graphs and count lines, %s uncompressed.\n"
              % (tot_files, format(tot_lines, ","), gb(tot_bytes)))


def row(c, label, opt, gb):
    b = int(c[1])
    stored = c[4]
    if stored == "small_files.tar.zst":
        where = "GitHub; Zenodo bundle" if b < SMALL else "Zenodo bundle"
    else:
        where = "Zenodo `%s`" % os.path.basename(stored)
        if "--stored" in opt:
            p = os.path.join(opt["--stored"], stored)
            if os.path.exists(p):
                where += " (%s)" % gb(os.path.getsize(p))
        if "--xz" in opt and stored.endswith(".zst"):
            p = os.path.join(opt["--xz"], stored[:-4] + ".xz")
            if os.path.exists(p):
                where += "; xz: %s" % gb(os.path.getsize(p))
        if b < SMALL:
            where = "GitHub; " + where
    return "| %s | %s | %s | `%s` | %s |\n" % (label, format(int(c[2]), ","), format(b, ","), c[3], where)


if __name__ == "__main__":
    main(sys.argv[1:])
