"""GitHub Actions では Finder の AppleEvent を使わずに DMG の表示設定を作成する。"""

import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias, Bookmark


volume = Path(sys.argv[1])
background = volume / ".background" / "background.png"
if not volume.is_mount() or not background.is_file() or not (volume / "MacClipy.app").is_dir():
    raise SystemExit("Invalid MacClipy disk image")
if (volume / "Applications").readlink() != Path("/Applications"):
    raise SystemExit("Invalid Applications link")

# scripts/package-release.sh の Finder 版と同じ寸法・座標にする。
positions = {"MacClipy.app": (185, 238), "Applications": (475, 238)}
window = {
    "WindowBounds": "{{120, 120}, {660, 400}}",
    "ShowToolbar": False,
    "ShowSidebar": False,
    "ContainerShowSidebar": False,
    "ShowStatusBar": False,
    "ShowTabView": False,
}
icons = {
    "viewOptionsVersion": 1,
    "backgroundType": 2,
    "backgroundImageAlias": Alias.for_file(str(background)).to_bytes(),
    "backgroundColorBlue": 1.0,
    "backgroundColorGreen": 1.0,
    "backgroundColorRed": 1.0,
    "gridOffsetX": 0.0,
    "gridOffsetY": 0.0,
    "gridSpacing": 100.0,
    "showItemInfo": False,
    "iconSize": 112.0,
    "textSize": 12.0,
    "labelOnBottom": True,
    "arrangeBy": "none",
    "showIconPreview": True,
}
store = str(volume / ".DS_Store")
with DSStore.open(store, "w+") as db:
    db["."]["vSrn"] = ("long", 1)
    db["."]["vstl"] = ("type", b"icnv")
    db["."]["bwsp"] = window
    db["."]["icvp"] = icons
    db["."]["pBBk"] = Bookmark.for_file(str(background))
    for name, position in positions.items():
        db[name]["Iloc"] = position

with DSStore.open(store, "r") as db:
    if db["."]["bwsp"] != window or db["."]["icvp"] != icons:
        raise SystemExit("DMG window settings did not persist")
    for name, position in positions.items():
        if db[name]["Iloc"] != position:
            raise SystemExit(f"Unexpected DMG position for {name}")
print("Verified DMG window, background and icon positions")
