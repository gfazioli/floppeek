#!/bin/bash
#
# make-fixtures.sh — build the ADF test disks with amitools' xdftool.
#
# The reader is tested against disks written by an independent implementation,
# never against images made by our own code (a writer and a reader that share a
# misunderstanding of the format agree with each other) and never against
# copyrighted disks.
#
# Needs xdftool from amitools 0.9.1 (0.8.1 on Python 3.9 crashes on `comment`):
#   python3.13 -m venv .venv && .venv/bin/pip install amitools==0.9.1
#   XDFTOOL=.venv/bin/xdftool scripts/make-fixtures.sh
#
# Writes Tests/FloppeekCoreTests/Fixtures/{ofs,ffs,ffs-hd,ffs-82cyl,lnfs-ofs,lnfs-ffs,ndos}.adf
# and, beside
# each DOS disk, xdftool's own listing (<name>.list.txt) for a human to compare.

set -euo pipefail

# AmigaDOS dates are wall-clock days/minutes/ticks with no time zone. xdftool
# converts through the local zone with daylight saving, so a summer date typed
# here would be stored an hour off what an Amiga would store; in UTC there is
# no shift, and its listing matches the naive values the reader returns.
export TZ=UTC

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/Tests/FloppeekCoreTests/Fixtures"
XDFTOOL="${XDFTOOL:-xdftool}"
command -v "$XDFTOOL" >/dev/null || { echo "make-fixtures.sh: no xdftool (set XDFTOOL)" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'trash "$WORK" 2>/dev/null || true' EXIT
mkdir -p "$OUT"

# Deterministic file contents: byte i of a pattern file is (i * 7 + seed) mod 256,
# the same formula the tests use to check what the reader returns.
pattern() { # <path> <size> <seed>
    python3 -c 'import sys; n=int(sys.argv[2]); s=int(sys.argv[3]); open(sys.argv[1],"wb").write(bytes((i*7+s)%256 for i in range(n)))' "$1" "$2" "$3"
}
printf 'Echo "Hello from Floppeek"\nLoadWB\nEndCLI >NIL:\n' > "$WORK/startup"
printf 'Floppeek test disk.\nMade with amitools xdftool for the reader tests.\n' > "$WORK/readme"
: > "$WORK/empty"
pattern "$WORK/small" 1200 1
pattern "$WORK/keymap" 500 2
pattern "$WORK/big50k" 50000 3
pattern "$WORK/big100k" 100000 4

fresh() { [ ! -e "$1" ] || trash "$1"; }

# OFS: nested directories, a file past the 72 data-block pointers of its header
# (OFS blocks carry 488 bytes, so 50 000 bytes need an extension block), an empty
# file, a comment, protection bits and fixed dates.
D="$OUT/ofs.adf"; fresh "$D"
"$XDFTOOL" "$D" create size=880K + format "Floppeek OFS" ofs \
    + makedir c + makedir s + makedir Devs + makedir Devs/Keymaps \
    + write "$WORK/small" c/Dir \
    + write "$WORK/startup" s/Startup-Sequence \
    + write "$WORK/keymap" Devs/Keymaps/i \
    + write "$WORK/readme" ReadMe \
    + write "$WORK/big50k" Big.bin \
    + write "$WORK/empty" Empty \
    + comment ReadMe "Read me first" \
    + protect ReadMe rw \
    + protect c/Dir rwed \
    + time ReadMe "02.01.1990 03:04:05" \
    + time Big.bin "31.12.1999 23:59:59" \
    + time s/Startup-Sequence "29.02.1992 12:00:00"
"$XDFTOOL" "$D" list > "${D%.adf}.list.txt"

# FFS: 80 files in the root, more than the 72 hash slots, so hash chains are
# certain; a 100 000-byte file (FFS blocks carry 512, 72 pointers = 36 864).
D="$OUT/ffs.adf"; fresh "$D"
cmds=(create size=880K + format "Floppeek FFS" ffs + makedir Pictures + makedir Music)
for i in $(seq -w 0 79); do cmds+=(+ write "$WORK/keymap" "file$i"); done
cmds+=(+ write "$WORK/big100k" Music/Long.mod + write "$WORK/readme" Pictures/About.txt
       + comment Music/Long.mod "Not really a module" + time Music/Long.mod "15.06.1987 08:30:00")
"$XDFTOOL" "$D" "${cmds[@]}"
"$XDFTOOL" "$D" list > "${D%.adf}.list.txt"

# FFS on an HD disk: 1760K, 3520 blocks, the root at 1760. xdftool ignores
# size=1760K for an .adf and writes a DD disk; the type option is what works.
D="$OUT/ffs-hd.adf"; fresh "$D"
"$XDFTOOL" "$D" create type=adf_hd + format "Floppeek HD" ffs + write "$WORK/readme" ReadMe
"$XDFTOOL" "$D" list > "${D%.adf}.list.txt"

# FFS formatted over 82 cylinders (1804 blocks): the root at 902, not 880, and the
# bitmap over all of them. Real dumps of 80-cylinder disks with extra cylinders
# keep 880; the tests make those by appending zeros to ffs.adf.
# xdftool ignores chs= for an .adf as it ignores size=, so the disk is made as an
# .hdf with that geometry and copied: the bytes are the same layout. List it in the
# same session: reopened, xdftool guesses the geometry from the size and looks for
# the root at 896.
D="$OUT/ffs-82cyl.adf"; fresh "$D"
"$XDFTOOL" "$WORK/c82.hdf" create chs=82,2,11 + format "Floppeek 82" ffs + makedir Extra \
    + write "$WORK/readme" Extra/ReadMe + write "$WORK/keymap" Last + list > "${D%.adf}.list.txt"
cp "$WORK/c82.hdf" "$D"

# Long file names, OFS (DOS\6) and FFS (DOS\7). Name and comment share 112 bytes, two
# of them lengths: up to 110 characters stay together, one more and the comment moves
# to a block of its own. So: the longest name (107) with and without a comment, a pair
# of exactly 110 and one of 111, a drawer whose comment moved, a Latin-1 name.
C79="Seventy-nine characters, the longest comment that AmigaDOS keeps for one entry."
N107="A name of one hundred and seven characters, the longest that long file name disks of AmigaDOS can hold.text"
N31="Thirty-one characters of a name"
[ "${#C79} ${#N107} ${#N31}" = "79 107 31" ] || { echo "make-fixtures.sh: ${#C79} ${#N107} ${#N31}, not 79 107 31" >&2; exit 1; }
for v in 6:ofs:OFS 7:ffs:FFS; do
    IFS=: read -r flags file name <<< "$v"
    D="$OUT/lnfs-$file.adf"; fresh "$D"
    LONG="A drawer with a name well past the old thirty characters"
    "$XDFTOOL" "$D" create size=880K + format "Floppeek Long $name" "DOS$flags" \
        + makedir "$LONG" + makedir "$LONG/Another drawer whose comment has a block of its own" \
        + write "$WORK/big50k" "$LONG/$N107" \
        + write "$WORK/readme" "$N107" \
        + write "$WORK/small" "$N31" + write "$WORK/keymap" "$N31+" \
        + write "$WORK/readme" "Übersicht der längsten Dateinamen auf dieser Diskette" \
        + write "$WORK/readme" ReadMe + write "$WORK/empty" Empty \
        + comment "$LONG/$N107" "$C79" + comment "$N31" "$C79" + comment "$N31+" "$C79" \
        + comment "$LONG/Another drawer whose comment has a block of its own" "$C79" \
        + comment ReadMe "Read me first" + protect ReadMe rw \
        + time ReadMe "02.01.1990 03:04:05" + time "$N107" "31.12.1999 23:59:59" \
        + time "$LONG/$N107" "29.02.1992 12:00:00"
    "$XDFTOOL" "$D" list > "${D%.adf}.list.txt"
done

# Not a DOS disk: a boot block without "DOS". Most game disks are not this: they
# carry a DOS boot block (Kickstart boots nothing else) and no root block, which
# the tests build from this one by writing DOS\0 and a valid checksum.
D="$OUT/ndos.adf"; fresh "$D"
python3 -c 'import sys; b=bytearray(901120); b[12:28]=b"Not a DOS disk!!"; open(sys.argv[1],"wb").write(bytes(b))' "$D"

ls -l "$OUT"
