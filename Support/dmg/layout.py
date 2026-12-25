"""Writes the Finder layout of the DMG window: size, icon positions, background.

    python layout.py /path/to/mounted/disk

Finder normally saves this file itself, but then a window has to open on screen.
"""
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias

WIDTH, HEIGHT, TITLE_BAR = 640, 400, 32
ICON = 128
POSITIONS = {"ScreenShelf.app": (170, 186), "Applications": (470, 186)}

VOLUME = "ScreenShelf"

# macOS temporary folders are behind a symlink, and the alias needs the real path.
disk = Path(sys.argv[1]).resolve()
background = Alias.for_file(str(disk / ".background" / "background.tiff"))
# On other Macs the disk opens in /Volumes, not in the temporary folder of this build.
background.volume.posix_path = f"/Volumes/{VOLUME}"
if background.target.posix_path != b"/.background/background.tiff":
    sys.exit(f"The background path is wrong: {background.target.posix_path}")

with DSStore.open(str(disk / ".DS_Store"), "w+") as store:
    store["."]["vSrn"] = ("long", 1)
    store["."]["bwsp"] = {
        "WindowBounds": f"{{{{200, 200}}, {{{WIDTH}, {HEIGHT + TITLE_BAR}}}}}",
        "ShowToolbar": False,
        "ShowStatusBar": False,
        "ShowPathbar": False,
        "ShowTabView": False,
        "ShowSidebar": False,
        "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
        "SidebarWidth": 0,
    }
    store["."]["icvl"] = ("type", b"icnv")
    store["."]["icvp"] = {
        "viewOptionsVersion": 1,
        "arrangeBy": "none",
        "iconSize": float(ICON),
        "textSize": 13.0,
        "gridSpacing": 100.0,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "labelOnBottom": True,
        "showIconPreview": True,
        "showItemInfo": False,
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
        "backgroundType": 2,
        "backgroundColorRed": 0.96,
        "backgroundColorGreen": 0.96,
        "backgroundColorBlue": 0.97,
        "backgroundImageAlias": background.to_bytes(),
    }
    for name, position in POSITIONS.items():
        store[name]["Iloc"] = position
