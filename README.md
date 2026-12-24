<div align="center">
  <img src="docs/icons/icon-256.png" alt="Floppeek's icon: a floppy disk with an eye on its label" width="128" />

  <h1>Floppeek</h1>

  <p><strong>Quick Look for Amiga disks, pictures and sounds on macOS.</strong><br>
  Press Space on an <code>.adf</code> and the disk opens as a Workbench window; on an IFF picture or an 8SVX sound, it shows or plays.</p>

[![Latest release](https://img.shields.io/github/v/release/gfazioli/floppeek?color=FF8800&label=release)](https://github.com/gfazioli/floppeek/releases/latest)
[![Website](https://img.shields.io/badge/website-floppeek-0055AA)](https://gfazioli.github.io/floppeek/)
![macOS](https://img.shields.io/badge/macOS-15%2B-lightgrey)
![License](https://img.shields.io/badge/license-MIT-green)

**[Visit the website](https://gfazioli.github.io/floppeek/)**: the download, the release notes and how it works, on one page.

</div>

<div align="center">
  <p><img src="https://raw.githubusercontent.com/gfazioli/gfazioli/master/glancecard/floppeek.svg" width="880" alt="floppeek at a glance, refreshed daily: commits, releases, stars, issues and pull requests, a year of commit activity, the weekly rhythm, languages, latest commits and releases, contributors" /><br>
  <sub>Made with <a href="https://github.com/gfazioli/glancecard">glancecard</a> · refreshed daily</sub></p>
</div>

<p align="center">
  <img src="docs/screenshots/finder.png" alt="A Finder window of six Amiga files: two disk images shown as blue floppies with their names on the labels, two IFF pictures of a sunset shown as the pictures with a strip of their palette, two 8SVX sounds shown as small windows with their waves and lengths" width="620" />
</p>

<p align="center">
  <img src="docs/screenshots/preview-work-disk.png" alt="The Quick Look preview of a disk: a Workbench window listing every drawer with sizes, protection bits, dates and comments" width="760" />
</p>

Select an `.adf` in the Finder and press Space: the disk opens as a Workbench window,
every drawer listed with sizes, protection bits, dates and comments, the way AmigaDOS
`List` prints them, with how full the disk is. In the Finder each disk becomes a 3.5"
floppy with its volume name on the label.

## Install

**Download** the DMG from the [latest release](https://github.com/gfazioli/floppeek/releases/latest),
open it and drag Floppeek onto Applications. It is signed and notarized by Apple.

**Or with Homebrew:**

```sh
brew install --cask gfazioli/tap/floppeek
```

Floppeek needs macOS 15 Sequoia or later, on Apple silicon or Intel.

## Use

1. **Open Floppeek once** from Applications. That registers its two extensions with
   macOS; the window says what to do, and you can close it. Nothing keeps running.
2. **Select an `.adf`, an IFF picture or an 8SVX sound in the Finder and press Space**
   for the preview.
3. **Look at a folder in icon view**: each disk is a floppy with its name, each picture
   its own image with its palette, each sound a small window with its wave.

## What it shows

| The disk | The preview |
| --- | --- |
| AmigaDOS, OFS or FFS, long file names included (DOS\6 and DOS\7, AmigaOS 3.1.4 and later), double or high density (dumps up to 84 cylinders) | Every drawer and file, sizes, protection bits (`hsparwed`), dates, comments, links, the blocks used |
| No file system: most games and demos, which boot their own loader | The boot block, in hex, and whether it boots |

<p align="center">
  <img src="docs/screenshots/preview-long-names.png" alt="The preview of a disk with long file names: names of more than thirty characters shown whole, each with its size, protection bits, date and comment" width="620" />
</p>

<p align="center">
  <img src="docs/screenshots/preview-demo.png" alt="The preview of a demo disk with no file system: its boot block in hex, with the text it carries" width="620" />
</p>

| The picture (`.iff`, `.ilbm`, `.lbm`) | The preview |
| --- | --- |
| 2 to 256 colours, Extra Half-Brite, HAM6, HAM8, 24-bit; ILBM or Deluxe Paint's PBM; compressed or not | The picture on its border colour, pixel for pixel, at its screen mode's shape; its size, colours, mode and palette |

<p align="center">
  <img src="docs/screenshots/preview-picture-hires.png" alt="The preview of a hires picture, 640 by 256 in 16 colours: a sunset over mountains and a grid floor, drawn as tall as it was on the monitor, and a Workbench panel under it with the picture's size, colours, screen mode, compression and palette" width="620" />
</p>

| The sound (`.8svx`, `.svx`, `.iff`) | The preview |
| --- | --- |
| 8SVX, mono or stereo, raw or Fibonacci-delta, one-shot and looping parts | The waveform with the looping part apart, Play and Loop, the rate, length, author and notes |

<p align="center">
  <img src="docs/screenshots/preview-sound.png" alt="The preview of a sound: a Workbench window with its waveform, the looping part in orange over a blue and black dither, Play and Loop gadgets, a level meter, and the sound's author and note" width="620" />
</p>

An IFF file is told by its contents, not its name: a sound saved as `.iff` plays. One
that cannot be shown says why, with the chunk at fault.

A damaged disk shows what can still be read, with the problems listed under it:
Floppeek never trusts a pointer on the disk, so loops, blocks outside the disk and bad
checksums are reported, not crashed on.

## If nothing happens

- **Open System Settings › General › Login Items & Extensions › Quick Look** and make
  sure Floppeek is on. The app's **Open Extension Settings** button opens Login Items &
  Extensions. If another app's extension also previews `.adf`, turn off the one you do
  not want there.
- **Reset Quick Look** and relaunch the Finder (Option-right-click its Dock icon,
  Relaunch):

  ```sh
  qlmanage -r && qlmanage -r cache
  ```

## Privacy

The extensions run in Apple's sandbox. They read only the file being previewed, never
the network, and Floppeek collects nothing.

## Coming next

What is planned, and what people have asked for, is in the
[issues](https://github.com/gfazioli/floppeek/issues): Amiga pictures and sounds,
tracker modules, the Commodore 64. Ask for a format there.
[Releases](https://github.com/gfazioli/floppeek/releases) say what each version adds.

## Build from source

Swift 6 and Xcode (its `actool` compiles the icon); there is no Xcode project.

```sh
swift test                      # the reader against amitools' own listings
scripts/bundle.sh --register    # build/Floppeek.app, signed with your Developer ID
scripts/release.sh --dry-run    # the notarized DMG, publishing nothing
```

[AGENTS.md](AGENTS.md) has the layout, the rules and the traps.

## Sponsor

<div align="center">

[<kbd> <br/> ❤️ If Floppeek brought an old disk back to life for you, please consider becoming a sponsor <br/> </kbd>](https://github.com/sponsors/gfazioli?o=esc)

</div>

Sponsorships pay for the time that keeps Floppeek maintained and growing: the next
formats, fixes, and the testing against real-world disks. Even a small monthly
contribution makes a difference. 💚 [Become a sponsor](https://github.com/sponsors/gfazioli?o=esc)

## Credits and licence

Floppeek is MIT-licensed. The Topaz a1200 font is by dMG of Trueschool and Divine
Stylers ([rewtnull/amigafonts](https://github.com/rewtnull/amigafonts)), GPL with the
font exception. Test disks are made with [amitools](https://github.com/cnvogelg/amitools).

Amiga is a trademark of its owner. Floppeek is not affiliated with or endorsed by it.
