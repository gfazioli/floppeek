# Floppeek

Quick Look for Amiga files on macOS 15 and later: an `.adf` previews as a Workbench
window listing every drawer, and its Finder icon becomes a floppy with the volume name
on the label; an IFF picture shows on its own screen, an 8SVX sound plays. Open source, MIT. Planned work and requests are the GitHub issues.

## Layout

- `FloppeekCore`: format readers and what a preview says, Foundation only, so the
  tests read exactly what the view draws. `ADFImage` reads OFS and FFS, long names
  included (DD up to 84 cylinders, HD) and never trusts a pointer: loops, out-of-disk
  blocks and bad checksums become `ADFVolume.problems`, not crashes. `DiskPreview` decides DOS,
  non-DOS or unreadable and builds the lines (`Listing`, AmigaDOS `List` style);
  `DiskPreview.label(for:)` reads the root block only, for thumbnails. `IFFForm` reads
  any FORM, `ILBMPicture` and `SVXSound` decode pictures and sounds, `AmigaFile` tells
  a file by its bytes (never its name), `IFFPresentation.swift` holds every string the
  IFF previews show and `IFFDiagnosis` the Guru alert's.
- `FloppeekUI`: the previews (`DiskPreviewView`, `PicturePreviewView`,
  `SoundPreviewView` with `SoundPlayer`, `GuruPreviewView`), the thumbnails
  (`FloppyIcon`, `IFFThumbnail`), the Workbench 1.3 palette and the Topaz font.
- `FloppeekPreview`, `FloppeekThumbnail`: the extensions, executables entering at
  `_NSExtensionMain`; their principal classes have fixed Objective-C names that their
  Info.plists name.
- `Floppeek`: the host app, which exists so macOS registers the extensions.
- `scripts/bundle.sh`: wraps the executables into `build/Floppeek.app` and signs it
  inside-out (no Xcode project). A release bundle is universal, loses the link's rpaths
  into Xcode and the Metal cryptex, and has each slice's SDK stamped (SwiftPM records
  15.0, which would run the binary in 15's compatibility mode).
- `Brand/`: the icon's masters, drawn by `scripts/icon.swift`, written by
  `scripts/icons.sh` (also `docs/icons/`); bundle.sh makes the `.icns` and compiles
  `Brand/AppIcon.icon` into `Assets.car` for macOS 26+.
- `scripts/release.sh` and `scripts/dmg/`: the DMG and the release;
  `scripts/floppeek.rb`: the Homebrew cask's template.
- `docs/`: the website (gfazioli.github.io/floppeek), published verbatim by
  `.github/workflows/pages.yml`; `scripts/social.swift` draws its share card.
- `scripts/screenshots/`: `disks.sh` writes the demo disks and `iff.sh` the demo
  pictures and sounds (a drawn sunset, SoX instruments, a broken picture), `shoot.sh`
  takes `docs/screenshots/` by window id.

## Commands

```sh
swift test                                   # the readers against independent writers
scripts/make-iff-fixtures.sh                 # the IFF test files (brew install netpbm sox)
scripts/bundle.sh --register                 # build/Floppeek.app, Developer ID, registered
qlmanage -p <file>                           # the preview, in a qlmanage window
swift scripts/thumbnail.swift <file> <out.png> [side]   # the thumbnail, as the Finder asks for it
scripts/release.sh --dry-run                 # test, build, sign, notarize, DMG; publishes nothing
scripts/release.sh --publish                 # the same, then tag, GitHub Release, cask
XDFTOOL=<xdftool> scripts/screenshots/shoot.sh [--only finder|work|long|demo|picture|hires|sound|guru|app]
scripts/icons.sh                             # the icon's masters and the site's icons
swift scripts/social.swift docs/social.png   # the share card, after icons and screenshots
```

Capture a preview by its window id (`screencapture -l<id>`; from the workspace,
`../scripts/uiverify/uiv.sh shot qlmanage <out.png>`), never a screen rectangle.
Local builds are arm64 only; `--release` builds universal.

## Rules

- **Readers are tested against an independent writer**, never our code and never
  copyrighted files: the disk fixtures come from amitools' xdftool
  (`scripts/make-fixtures.sh`, `TZ=UTC`), each beside xdftool's own listing, compared
  line by line by `matchesXdftoolListing`. A fixture change regenerates both. IFF:
  netpbm writes and decodes the pictures, SoX the sounds (`make-iff-fixtures.sh`); EHB
  and PBM, which they cannot write, are written there from the specification and still
  decoded by `ilbmtoppm`.
- **A format the Mac's Amiga apps already name keeps their identifier**, imported, not
  exported: `.adf` is `public.retro.adf` (vAmiga, ADF.inder), IFF pictures
  `com.theblifemovement.amiga-iff-image` (PixDeluxe, IFFViewer; without `.pbm`, which
  is netpbm's bitmap). 8SVX, which nobody names, is our exported
  `com.gfazioli.floppeek.8svx`.
- **Extensions are sandboxed and offline**: read access to the one file they preview.
- **Nothing from Commodore's or Amiga's trademarks in the icon**; "Amiga" is
  descriptive, with the non-affiliation line in NOTICE.md, the README and the app.
- **A DOS boot block does not mean a file system.** Most games and demos have one and
  no root block: `noFileSystem(dosBootBlock: true, bootable: true)`, never an error.
  The root block is looked for at 880 (DD) or 1760 (HD), then in the middle of the
  image (a disk formatted over all its cylinders, `ffs-82cyl`).
- **Names are any Latin-1 bytes**: everything shown goes through `printable`, or a
  line feed in a name fakes a line.
- **A release is `scripts/release.sh --publish` from a clean `main`**, never by hand:
  version in `VERSION`, notes from its `## <version>` section of `CHANGELOG.md`, the
  DMG on this repository's Release, the cask into `gfazioli/homebrew-tap` with the
  sha256 of the file GitHub serves. A dry run notarizes for real. No Sparkle: updates
  come through `brew upgrade` and the page. After a release, the portfolio's
  `refresh-site`.
- **The site is hand-written static HTML.** Topaz from `docs/fonts/` with its licence,
  never Google Fonts. Download links only a `.dmg` the Releases API lists; notes are
  GitHub's HTML. One `h1`, descriptions of 160 characters at most, an honest
  `sitemap.xml`; `404.html` uses absolute URLs (`/floppeek/…`). The footer carries the
  sponsors wall, the donate button and the publisher line.
- **Screenshots are scripted and show demo files only**, never a real disk or this
  Mac's folders.

## Traps

- **`qlmanage -t` does not test the thumbnail extension** (legacy generator path, hung
  for minutes): `scripts/thumbnail.swift` asks `QLThumbnailGenerator`; representation
  type 2 means our extension drew it.
- **Only the root block stores the hash table size** (longword 3 = 72); a user
  directory leaves it 0.
- **xdftool** shifts dates by the local daylight saving (run it with `TZ=UTC`),
  ignores `size=1760K` for an `.adf` (`create type=adf_hd` makes HD), and 0.8.1
  crashes on `comment`: use 0.9.1 on Python 3.13.
- **`Bundle.module` traps inside an extension**: the font is not a SwiftPM resource;
  bundle.sh copies `Resources/Fonts` into every bundle, and `Topaz.name` falls back to
  the system monospaced font.
- **A two-axis `ScrollView` centres content smaller than itself**: the content's
  minimum frame is the viewport (`GeometryReader`), aligned top-leading.
- **DOS\6 and DOS\7 use another header layout** for entries, never for the root block:
  name and comment share 112 bytes and the date moves down (read as the others: blank
  names, 01-Jan-78). An empty comment there may be in a block of its own (type 64).
  Reference: "DCFS and LNFS Low Level Data Structures" on wiki.amigaos.net.
- **On macOS 27 the Finder ignores icon view options and a `.DS_Store` written into
  a local folder it has opened before**; a fresh volume's is honoured, so `shoot.sh`
  photographs the demo disks on a throwaway disk image (`scripts/screenshots/window.py`).
  A local folder's window also shows the whole path, home folder included.
- **The IFF references disagree in three places**, and Floppeek follows netpbm where
  it can: HAM6 and HAM8 keep the held colour's low bits, as AGA does (FFmpeg repeats
  the nibble); a compressed PBM row is exactly the picture's width (a pad byte inside
  its last run is dropped), an uncompressed one is padded to even (FFmpeg; netpbm
  reads none); six planes over 32 colours without `CAMG` are EHB (`ilbmtoppm`
  refuses them).
- **A registered build outlives its worktree**: removing a worktree whose build was
  registered left its `FloppeekThumbnail` process running from the deleted path, and
  launchd kept that bootstrap ("Attempt to re-bootstrap service from different path"):
  every thumbnail request hung, generic icons in the Finder. Registering another build
  and killing the extension is not enough: launchd keeps the path for the process of
  `com.apple.quicklook.ThumbnailsAgent`. A reboot frees it (macOS 27, 2026-12-25);
  logging out and in alone has not been tried. Unregistering the old copy
  (`lsregister -u`) makes the extension crash until that copy is registered again. So
  the worktree goes last: restart the Mac, register `main`'s build before anything draws
  an icon (`scripts/bundle.sh --register` in the `main` checkout: the first copy
  launched is the one kept), draw one with `scripts/thumbnail.swift` (type 2), and
  remove the worktree once `pgrep -fl FloppeekThumbnail` names `main`'s copy.
- **`qlmanage -p` titles its window `[DEBUG] <file>`**: preview shots are cropped
  inside the frame.

Topaz a1200 by dMG (rewtnull/amigafonts) is GPL with the font exception, shipped
unmodified in `Resources/Fonts`; the code is MIT (NOTICE.md).
