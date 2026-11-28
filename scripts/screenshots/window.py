"""The Finder window of the screenshot: dmgbuild settings for a throwaway volume.

shoot.sh puts the demo disks, pictures and sounds on a disk image built from
this, mounts it and photographs its window: disks left, pictures in the middle,
sounds right, one kind a column, as the site's legend under the shot expects. On macOS 27 the Finder applies neither AppleScript's view
options nor a .DS_Store written into a local folder it has seen before, while a
fresh volume's .DS_Store, written by dmgbuild, opens as written (the DMGs prove it
every release). No toolbar, sidebar or path bar: they would show this Mac's folders.

    dmgbuild -s window.py -D disks=<folder> -D iff=<folder> "Amiga Files" <out.dmg>
"""
import os.path

_disks = defines["disks"]  # noqa: F821 (dmgbuild provides `defines`)
_iff = defines["iff"]  # noqa: F821
_grid = [["Work Disk.adf", "Sunset.iff", "Pluck Chord.8svx"],
         ["Starfield Demo.adf", "Sunset hires.iff", "Stereo Pad.8svx"]]

format = "UDRW"
files = [os.path.join(_disks if n.endswith(".adf") else _iff, n) for row in _grid for n in row]
default_view = "icon-view"
window_rect = ((200, 140), (620, 470))
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
arrange_by = None
icon_size = 128
text_size = 13
show_icon_preview = True
icon_locations = {n: (110 + 200 * c, 110 + 200 * r) for r, row in enumerate(_grid) for c, n in enumerate(row)}
