"""Build the branded Finder window without Finder, UI scripting or Automation access."""
import os
from pathlib import Path
import subprocess
import sys

import dmgbuild
from ds_store import DSStore
from mac_alias import Alias

# Finder stores icon centers in points measured from the upper-left.
WIDTH, HEIGHT = 660, 440
LEFT, RIGHT, ROW, SIDE = 160, 500, 188, 116
POSITIONS = {"CopyCove.app": (LEFT, ROW), "Applications": (RIGHT, ROW)}
ROOT = Path(__file__).resolve().parent.parent


def render(mode, source, output):
    geometry = [WIDTH, HEIGHT, LEFT, RIGHT, ROW, SIDE]
    subprocess.run(["swift", ROOT / "scripts/installer.swift", mode, source,
                    output, *map(str, geometry)], check=True)


def build(stage):
    app = stage / "CopyCove.app"
    render("background", ROOT / "Resources/Cove.jpg", stage)
    dmgbuild.build_dmg(str(stage / "CopyCove.dmg"), "CopyCove", settings={
        "format": "UDZO", "filesystem": "HFS+", "size": "48M",
        "files": [str(app)],
        "symlinks": {"Applications": "/Applications"},
        # Let Finder choose the label. Forcing a hidden extension adds
        # FinderInfo to the signed app, which breaks strict verification.
        "icon": str(app / "Contents/Resources/CopyCove.icns"),
        "background": str(stage / "Cove.png"),
        "window_rect": ((180, 120), (WIDTH, HEIGHT)),
        "default_view": "icon-view", "arrange_by": None,
        "icon_size": SIDE, "icon_locations": POSITIONS, "text_size": 13,
        "show_status_bar": False, "show_toolbar": False, "show_tab_view": False,
        "show_pathbar": False, "show_sidebar": False,
    })


def verify(volume, preview):
    # Reopen the *compressed* image. A valid app alone doesn't guarantee the
    # saved background points to this volume or that the arrow still lines up.
    def require(condition, message):
        if not condition:
            raise RuntimeError(message)

    require(os.readlink(volume / "Applications") == "/Applications", "Wrong drag target")
    require((volume / "CopyCove.app/Contents/MacOS/CopyCove").is_file(), "App is missing")
    subprocess.run(["codesign", "--verify", "--strict", volume / "CopyCove.app"], check=True)
    bg = volume / ".background.tiff"
    with DSStore.open(str(volume / ".DS_Store"), "r") as store:
        window, icons = store["."]["bwsp"], store["."]["icvp"]
        require(store["."]["icvl"] == (b"type", b"icnv"), "Finder must use icon view")
        require(window["WindowBounds"] == f"{{{{180, 120}}, {{{WIDTH}, {HEIGHT}}}}}", "Wrong window size")
        for option in ("ShowSidebar", "ShowToolbar", "ShowStatusBar", "ShowPathbar"):
            require(not window[option], f"Unexpected Finder option {option}")
        require(icons["iconSize"] == SIDE and icons["arrangeBy"] == "none", "Incorrect icon view")
        for name, center in POSITIONS.items():
            require(store[name]["Iloc"] == center, f"{name} moved")
        require(icons["backgroundType"] == 2, "Missing Finder background")
        ref = Alias.from_bytes(icons["backgroundImageAlias"])
        require(ref.volume.name == "CopyCove" and ref.target.filename == bg.name and
                ref.target.cnid == bg.stat().st_ino, "Invalid on-volume background alias")
    render("preview", bg, preview)
    print("Verified Finder window, icon positions, drag target and both background resolutions.")


if __name__ == "__main__":
    if sys.argv[1] == "build":
        build(Path(sys.argv[2]).resolve())
    elif sys.argv[1] == "verify":
        verify(Path(sys.argv[2]).resolve(), Path(sys.argv[3]).resolve())
    else:
        raise SystemExit("Expected build or verify")
