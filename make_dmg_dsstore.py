#!/usr/bin/env python3
"""Create the Finder layout used by the GPT Usage installer DMG.

The bundled ``ds_store`` and ``mac_alias`` modules are small, pure-Python
libraries.  Keeping the generator in the repository makes the DMG layout
repeatable on another Mac without relying on Finder automation permissions.
"""

from __future__ import annotations

import argparse
import datetime
import os
import sys
from pathlib import Path


SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR / "vendor"))

from ds_store import DSStore  # noqa: E402
from mac_alias import (  # noqa: E402
    ALIAS_EJECTABLE_DISK,
    ALIAS_HFS_VOLUME_SIGNATURE,
    ALIAS_KIND_FILE,
    ALIAS_NO_CNID,
    Alias,
    TargetInfo,
    VolumeInfo,
)


def create_dsstore(
    output: Path,
    volume_name: str,
    app_name: str,
    background_image: str,
    window_width: int,
    window_height: int,
) -> None:
    # The alias is resolved when Finder opens the mounted volume.  It must use
    # the final volume name and the path inside that volume.
    reproducible_date = datetime.datetime(
        2000, 5, 7, 21, 10, 0, tzinfo=datetime.timezone.utc
    )
    volume = VolumeInfo(
        name=volume_name,
        creation_date=reproducible_date,
        fs_type=ALIAS_HFS_VOLUME_SIGNATURE,
        disk_type=ALIAS_EJECTABLE_DISK,
        attribute_flags=0,
        fs_id=b"\x00\x00",
        posix_path=f"/Volumes/{volume_name}",
    )
    background_path = Path(background_image)
    target = TargetInfo(
        kind=ALIAS_KIND_FILE,
        filename=background_path.name,
        folder_cnid=ALIAS_NO_CNID,
        cnid=ALIAS_NO_CNID,
        creation_date=reproducible_date,
        creator_code=b"\x00\x00\x00\x00",
        type_code=b"\x00\x00\x00\x00",
        folder_name=None,
        posix_path=background_image,
        carbon_path=(
            f"{volume_name}:{background_path.parent.as_posix().lstrip('/').replace('/', ':')}:{background_path.name}"
        ),
    )

    alias_bytes = Alias(volume=volume, target=target).to_bytes()
    bounds = f"{{{{240, 180}}, {{{window_width}, {window_height}}}}}"
    bwsp = {
        "ShowStatusBar": False,
        "WindowBounds": bounds,
        "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
        "SidebarWidth": 180,
        "ShowTabView": False,
        "ShowToolbar": False,
        "ShowPathbar": False,
        "ShowSidebar": False,
    }
    icvp = {
        "viewOptionsVersion": 1,
        "backgroundType": 2,
        "backgroundImageAlias": alias_bytes,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 100.0,
        "arrangeBy": "none",
        "showIconPreview": True,
        "showItemInfo": False,
        "labelOnBottom": True,
        "textSize": 12.0,
        "iconSize": 112.0,
        "backgroundColorRed": 1.0,
        "backgroundColorGreen": 1.0,
        "backgroundColorBlue": 1.0,
    }

    output.parent.mkdir(parents=True, exist_ok=True)
    with DSStore.open(str(output), "w+") as store:
        store["."]["vSrn"] = ("long", 1)
        store["."]["bwsp"] = bwsp
        store["."]["icvp"] = icvp
        store["."]["icvl"] = (b"type", b"icnv")
        # Keep the two installer icons on one horizontal line.  The symlink is
        # named Applications in our staging directory, so use that exact key.
        # The extra single-space record covers Finder versions that use the
        # historical pkg-dmg symlink key.
        store[app_name]["Iloc"] = (190, 220)
        store["Applications"]["Iloc"] = (570, 220)
        store[" "]["Iloc"] = (570, 220)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--volume-name", default="GPT Usage")
    parser.add_argument("--app-name", default="GPT Usage.app")
    parser.add_argument("--background-image", default="/.background/install.png")
    parser.add_argument("--window-width", type=int, default=760)
    parser.add_argument("--window-height", type=int, default=460)
    args = parser.parse_args()
    create_dsstore(
        args.output,
        args.volume_name,
        args.app_name,
        args.background_image,
        args.window_width,
        args.window_height,
    )
    print(f"Created {args.output}")


if __name__ == "__main__":
    main()
