#!/bin/bash
#
# iff.sh — the demo pictures and sounds the screenshots show, made here from nothing.
#
#   scripts/screenshots/iff.sh <out-dir>        (brew install netpbm sox)
#
# A sunset drawn by a few lines of Python (sky bands as the copper drew them, a
# striped sun, three ridges, a grid floor), saved by netpbm's ppmtoilbm as a 32-colour
# lores picture and, drawn twice as wide, as a 16-colour hires one; a plucked chord
# and a stereo pad synthesised by SoX as 8SVX instruments; and a picture whose body
# uses a compression that does not exist, for the Guru alert. Nothing in them is
# anyone's art or music.

set -euo pipefail

OUT="${1:?usage: iff.sh <out-dir>}"
for tool in ppmtoilbm pnmquant sox python3; do
    command -v "$tool" >/dev/null || { echo "iff.sh: no $tool (brew install netpbm sox)" >&2; exit 1; }
done
mkdir -p "$OUT"
WORK="$(mktemp -d)"
trap 'trash "$WORK" 2>/dev/null || true' EXIT

# The sunset as a PPM, <width> × 256: 320 for lores, 640 for hires (the same scene,
# twice as many pixels across, as a hires screen had).
sunset() { # <out.ppm> <width>
    python3 -I - "$1" "$2" <<'PY'
import math, sys
W, H = int(sys.argv[2]), 256
k = W / 320                      # hires pixels are half as wide
horizon = 150
def mix(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))
sky = [(10, 8, 40), (60, 20, 90), (170, 40, 110), (250, 110, 70), (255, 200, 90)]
def sky_at(y):
    t = y / horizon * (len(sky) - 1)
    i = min(int(t), len(sky) - 2)
    # bands, as a copper list steps a colour every few lines
    return mix(sky[i], sky[i + 1], round((t - i) * 6) / 6)
ridges = [(0.018, 0.0, 26, 118, (40, 18, 70)), (0.031, 1.7, 18, 132, (28, 12, 52)), (0.047, 3.1, 12, 144, (16, 8, 34))]
px = bytearray()
for y in range(H):
    for xx in range(W):
        x = xx / k
        if y < horizon:
            c = sky_at(y)
            # the sun: a disc whose lower half is cut by dark gaps widening downwards
            dx, dy = x - 160, y - 112
            if dx * dx + dy * dy < 58 * 58:
                gap = y > 84 and (y - 84) % 8 < 1 + (y - 84) // 8
                c = sky_at(y) if gap else mix((255, 225, 100), (255, 80, 120), (y - 54) / 70)
            for f, ph, amp, base, col in ridges:
                top = base - amp * (0.6 * math.sin(x * f + ph) + 0.4 * math.sin(x * f * 2.3 + ph * 1.7))
                if y > top:
                    c = col
        else:
            # the floor: a grid in perspective, one-pixel lines where a world cell
            # boundary falls between this pixel and the next; none where they crowd
            d = (y - horizon + 1) / (H - horizon)
            c = mix((14, 4, 30), (34, 8, 62), d)
            z0, z1 = 1 / d, 1 / ((y - horizon + 2) / (H - horizon))
            # a line only where the next one falls at least two rows lower
            line_h = math.floor(z0 * 3) != math.floor(z1 * 3) and (z0 - z1) * 3 < 0.5
            # and only where the columns are at least four pixels apart
            w0, w1 = (xx - 160 * k) / d / (22 * k), (xx + 1 - 160 * k) / d / (22 * k)
            line_v = math.floor(w0) != math.floor(w1) and 22 * k * d >= 4
            if line_h or line_v:
                c = mix((110, 40, 200), (255, 90, 210), d)
        px += bytes(c)
open(sys.argv[1], "wb").write(b"P6\n%d %d\n255\n" % (W, H) + px)
PY
}

# An IFF FORM rewritten: Python edits `chunks`, a list of (id, bytes), in between.
reform() { # <in> <out> <python>
    python3 -I - "$1" "$2" "$3" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
kind, i, chunks = d[8:12], 12, []
while i + 8 <= len(d):
    cid, n = d[i:i+4], struct.unpack(">I", d[i+4:i+8])[0]
    chunks.append((cid, d[i+8:i+8+n])); i += 8 + n + (n & 1)
exec(sys.argv[3])
body = kind + b"".join(c + struct.pack(">I", len(x)) + x + (b"\0" if len(x) & 1 else b"") for c, x in chunks)
open(sys.argv[2], "wb").write(b"FORM" + struct.pack(">I", len(body)) + body)
PY
}

# Pictures: CAMG says the screen mode (ppmtoilbm writes one for HAM only).
sunset "$WORK/sunset.ppm" 320
pnmquant 32 "$WORK/sunset.ppm" 2>/dev/null | ppmtoilbm > "$WORK/sunset.iff" 2>/dev/null
reform "$WORK/sunset.iff" "$OUT/Sunset.iff" 'chunks.insert(1, (b"CAMG", struct.pack(">I", 0)))'
sunset "$WORK/sunset-hires.ppm" 640
pnmquant 16 "$WORK/sunset-hires.ppm" 2>/dev/null | ppmtoilbm > "$WORK/sunset-hires.iff" 2>/dev/null
reform "$WORK/sunset-hires.iff" "$OUT/Sunset hires.iff" 'chunks.insert(1, (b"CAMG", struct.pack(">I", 0x8000)))'

# A picture whose BODY says compression 7: the Guru alert's file.
reform "$OUT/Sunset.iff" "$OUT/Broken.iff" '
h = bytearray(dict(chunks)[b"BMHD"]); h[10] = 7
chunks = [(c, bytes(h) if c == b"BMHD" else x) for c, x in chunks]'

# Sounds: a plucked chord whose last 60% loops while a note is held, and a stereo pad.
sox -n -r 16726 -c 1 -b 8 -e signed "$WORK/chord.8svx" synth 1.6 pluck C3 pluck E3 pluck G3 remix - fade 0 1.6 0.7 norm -1 2>/dev/null
reform "$WORK/chord.8svx" "$OUT/Pluck Chord.8svx" '
v = bytearray(dict(chunks)[b"VHDR"]); total = struct.unpack(">I", v[0:4])[0]; one = total * 2 // 5
struct.pack_into(">II", v, 0, one, total - one)
chunks = [(b"VHDR", bytes(v)), (b"NAME", b"Pluck Chord"), (b"AUTH", b"Floppeek demo"),
          (b"ANNO", b"C, E and G plucked together, made with SoX for Floppeek\x27s screenshots.")] + \
         [(c, x) for c, x in chunks if c not in (b"VHDR", b"ANNO")]'
sox -n -r 16000 -c 2 -b 8 -e signed "$WORK/pad.8svx" synth 1.4 sine 220 sine 330 tremolo 3 40 fade 0.25 1.4 0.4 norm -2 2>/dev/null
reform "$WORK/pad.8svx" "$OUT/Stereo Pad.8svx" '
chunks = [(c, x) for c, x in chunks if c != b"ANNO"]
chunks.insert(1, (b"NAME", b"Stereo Pad"))'

ls -l "$OUT"
