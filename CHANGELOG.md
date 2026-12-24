# Changelog

Each release's notes are its section here: `scripts/release.sh` publishes the
section under the version it releases.

## 0.3.0

Disks with long file names.

- **DOS\6 and DOS\7.** Disks formatted with long file names (AmigaOS 3.1.4 and later)
  now open like any other: names of up to 107 characters, with sizes, protection bits,
  dates and comments. Until now Floppeek only said it could not read them.
- **Names are never cut.** A long name is shown whole, and the window scrolls sideways
  when a line needs it.
- **Damaged ones too.** A long-name disk with something wrong on it still lists what can
  be read, with the problems underneath.

## 0.2.0

Amiga pictures and sounds, as well as disks.

- **IFF pictures.** Press Space on an `.iff`, `.ilbm` or `.lbm`: the picture fills
  its own screen on its border colour, pixel for pixel, at the shape it had on the
  monitor (a hires picture is not squashed), with its size, colours, screen mode and
  palette underneath. Point at a colour to read its value.
- **Every Amiga mode.** 2 to 256 colours, Extra Half-Brite, HAM6 and HAM8, 24-bit,
  and Deluxe Paint's PBM pictures, compressed or not.
- **8SVX sounds.** An `.8svx` or `.iff` sample opens as a Workbench window with its
  waveform, the part that loops shown apart. Play it, and with Loop on hold the note
  as an Amiga instrument would. Nothing plays until you press Play.
- **In the Finder.** A picture's icon is the picture with a strip of its palette; a
  sound's is a small window with its wave and its length.
- **Broken files say why.** A file Floppeek cannot show gets a Guru Meditation with
  a real number and the chunk at fault, instead of a blank page.

## 0.1.0

The first release: Amiga disk images in the Finder.

- **Quick Look for `.adf`.** Select a disk image and press Space: it opens as a
  Workbench window listing every drawer, with sizes, protection bits, dates and
  comments, the way AmigaDOS `List` prints them, and how full the disk is.
- **A floppy for every disk.** In the Finder each `.adf` becomes a 3.5" floppy with
  the volume's name on its label.
- **Game and demo disks.** Disks that boot their own loader, with no file system,
  show their boot block and whether it boots.
- **What it reads:** OFS and FFS disks, double and high density, dumps up to 84
  cylinders. Long-name disks (OS 3.2) are recognised and not read yet.
- **Offline and sandboxed.** The extensions read the one file being previewed and
  nothing else, and never touch the network.

Universal (Apple silicon and Intel), macOS 15 Sequoia or later.
