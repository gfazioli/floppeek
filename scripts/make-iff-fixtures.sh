#!/bin/bash
#
# make-iff-fixtures.sh — build the IFF picture and sound test files.
#
# As for the disks (make-fixtures.sh), the readers are held to independent
# implementations: netpbm's ppmtoilbm writes the pictures and its ilbmtoppm decodes
# each one into the reference (<name>.ppm, and <name>.mask.pbm for a mask); SoX
# writes the sounds and decodes each into signed 8-bit samples (<name>.raw,
# interleaved). Neither writes Extra Half-Brite nor PBM, so those two are written
# here from their specification, by a few lines of Python, and still decoded by
# ilbmtoppm: a writer of ours that misread the format would disagree with it.
# The pictures are a synthetic rainbow, the sounds sine waves: nothing copyrighted.
#
#   brew install netpbm sox && scripts/make-iff-fixtures.sh
#
# Writes Tests/FloppeekCoreTests/Fixtures/iff/ and Fixtures/8svx/.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PICS="$ROOT/Tests/FloppeekCoreTests/Fixtures/iff"
SOUNDS="$ROOT/Tests/FloppeekCoreTests/Fixtures/8svx"
for tool in ppmtoilbm ilbmtoppm ppmrainbow pgmramp pnminvert pgmtoppm pamarith pnmquant pbmmake pnmcat sox; do
    command -v "$tool" >/dev/null || { echo "make-iff-fixtures.sh: no $tool (brew install netpbm sox)" >&2; exit 1; }
done

WORK="$(mktemp -d)"
trap 'trash "$WORK" 2>/dev/null || true' EXIT
mkdir -p "$PICS" "$SOUNDS"

# 37 × 23: an odd width, so every row carries padding bits to a whole word. A
# rainbow across, darkening downwards: hundreds of colours, for HAM and 24-bit.
ppmrainbow -width 37 -height 23 red yellow green cyan blue magenta > "$WORK/hues.ppm" 2>/dev/null
pgmramp -tb 37 23 | pnminvert | pgmtoppm white > "$WORK/shade.ppm"
pamarith -multiply "$WORK/hues.ppm" "$WORK/shade.ppm" > "$WORK/rainbow.ppm"
for n in 2 16 32 256; do pnmquant "$n" "$WORK/rainbow.ppm" > "$WORK/q$n.ppm" 2>/dev/null; done
# The mask: the left half opaque, the right half transparent.
pnmcat -lr <(pbmmake -black 19 23) <(pbmmake -white 18 23) > "$WORK/mask.pbm"

picture() { # <name> <source ppm> <ppmtoilbm options…>
    local name="$1" source="$2"; shift 2
    ppmtoilbm "$@" "$WORK/$source" > "$PICS/$name.iff" 2>/dev/null
    ilbmtoppm "$PICS/$name.iff" > "$PICS/$name.ppm" 2>/dev/null
}
picture ilbm-1plane q2.ppm
picture ilbm-4plane-raw q16.ppm -nocompress
picture ilbm-4plane q16.ppm
picture ilbm-5plane q32.ppm
picture ilbm-8plane q256.ppm -maxplanes 8 -fixplanes 8
picture ilbm-ham6 rainbow.ppm -ham6
picture ilbm-ham8 rainbow.ppm -ham8
picture ilbm-24bit rainbow.ppm -24force
picture ilbm-mask q16.ppm -mmethod maskplane -maskfile "$WORK/mask.pbm"
ilbmtoppm -maskfile "$PICS/ilbm-mask.mask.pbm" "$PICS/ilbm-mask.iff" > /dev/null 2>&1
picture ilbm-transparent q16.ppm -mmethod transparentcolor -transparent black

# Extra Half-Brite (with and without the CAMG flag) and PBM, from the IFF and ILBM
# specifications. EHB: the left half of the picture uses the 32 colours, the right
# half the same indices + 32, which the Amiga shows at half brightness.
python3 -I - "$WORK/q32.ppm" "$WORK/q256.ppm" "$PICS" <<'PY'
import struct, sys

def ppm(path):
    data = open(path, "rb").read()
    fields, i = [], 0
    while len(fields) < 4:
        while data[i:i+1].isspace(): i += 1
        j = i
        while not data[j:j+1].isspace(): j += 1
        fields.append(data[i:j]); i = j
    w, h = int(fields[1]), int(fields[2])
    raw = data[i+1:]
    return w, h, [tuple(raw[k:k+3]) for k in range(0, w * h * 3, 3)]

def chunk(cid, body):
    return cid + struct.pack(">I", len(body)) + body + (b"\0" if len(body) & 1 else b"")

def form(kind, chunks):
    body = kind + b"".join(chunks)
    return b"FORM" + struct.pack(">I", len(body)) + body

def byterun1(row):
    # Repeats of three or more as runs, everything else as literals of up to 128.
    out, i = bytearray(), 0
    while i < len(row):
        j = i
        while j + 1 < len(row) and row[j + 1] == row[i] and j - i < 127: j += 1
        if j - i >= 2:
            out += bytes([(257 - (j - i + 1)) & 0xFF, row[i]]); i = j + 1
        else:
            k = i
            while k < len(row) and k - i < 128 and not (k + 2 < len(row) and row[k] == row[k+1] == row[k+2]): k += 1
            k = max(k, i + 1)
            out += bytes([k - i - 1]) + row[i:k]; i = k
    return bytes(out)

def bmhd(w, h, planes, compression):
    return struct.pack(">HHhhBBBBHBBhh", w, h, 0, 0, planes, 0, compression, 0, 0, 10, 11, w, h)

def cmap(colors):
    return b"".join(bytes(c) for c in colors)

q32, q256, out = sys.argv[1], sys.argv[2], sys.argv[3]

w, h, pixels = ppm(q32)
palette = sorted(set(pixels))
assert len(palette) <= 32, len(palette)
palette += [(0, 0, 0)] * (32 - len(palette))
index = {c: n for n, c in enumerate(palette)}
row_bytes = (w + 15) // 16 * 2
body = bytearray()
for y in range(h):
    values = [index[pixels[y * w + x]] + (32 if x >= w // 2 else 0) for x in range(w)]
    for plane in range(6):
        row = bytearray(row_bytes)
        for x, v in enumerate(values):
            if v >> plane & 1: row[x >> 3] |= 0x80 >> (x & 7)
        body += row
for name, camg in (("ilbm-ehb", [chunk(b"CAMG", struct.pack(">I", 0x80))]), ("ilbm-ehb-nocamg", [])):
    open(f"{out}/{name}.iff", "wb").write(form(b"ILBM", [chunk(b"BMHD", bmhd(w, h, 6, 0)), *camg, chunk(b"CMAP", cmap(palette)), chunk(b"BODY", bytes(body))]))

w, h, pixels = ppm(q256)
palette = sorted(set(pixels))
index = {c: n for n, c in enumerate(palette)}
# Each row compressed on its own, as long as the picture is wide (ilbmtoppm reads
# no padding in a compressed PBM row); the -padded variant compresses each row with
# a pad byte to an even length, inside the row's last run, as Deluxe Paint did, and
# a reader must decode it the same way.
for name, pad in (("pbm-8bit", b""), ("pbm-8bit-padded", b"\0" if w & 1 else b"")):
    rows = b"".join(byterun1(bytes(index[pixels[y * w + x]] for x in range(w)) + pad) for y in range(h))
    open(f"{out}/{name}.iff", "wb").write(form(b"PBM ", [chunk(b"BMHD", bmhd(w, h, 8, 1)), chunk(b"CMAP", cmap(palette)), chunk(b"BODY", rows)]))
PY
# ilbm-ehb-nocamg has no reference of its own: ilbmtoppm reads six planes over
# 32 colours without the flag as indices past the palette. Floppeek shows it as
# EHB, so its test holds it to ilbm-ehb.ppm; pbm-8bit-padded is held to
# pbm-8bit.ppm, since ilbmtoppm refuses the padding.
for name in ilbm-ehb pbm-8bit; do
    ilbmtoppm "$PICS/$name.iff" > "$PICS/$name.ppm" 2>/dev/null
done

# Sounds: a mono sine at the ProTracker C-3 rate and a stereo pair at 16 kHz.
sound() { # <name> <rate> <channels> <synth arguments…>
    local name="$1" rate="$2" channels="$3"; shift 3
    sox -n -r "$rate" -c "$channels" -b 8 -e signed "$SOUNDS/$name.8svx" synth "$@"
    sox "$SOUNDS/$name.8svx" -t s8 "$SOUNDS/$name.raw"
}
sound mono 8363 1 0.05 sine 440
sound stereo 16000 2 0.02 sine 440 sine 660

ls -l "$PICS" "$SOUNDS"
