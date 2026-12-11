"""Write the Finder view stored at the root of the mounted installer."""
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias

volume = Path(sys.argv[1])
background = Alias.for_file(str(volume / '.background' / 'Install.tiff')).to_bytes()

with DSStore.open(str(volume / '.DS_Store'), 'w+') as layout:
    layout['.']['vSrn'] = ('long', 1)
    layout['.']['icvl'] = ('type', 'icnv')
    layout['.']['bwsp'] = {
        'WindowBounds': '{{180, 120}, {640, 360}}',
        'ShowToolbar': False,
        'ShowSidebar': False,
        'ContainerShowSidebar': False,
        'ShowStatusBar': False,
        'ShowPathbar': False,
        'ShowTabView': False,
        'PreviewPaneVisibility': False,
        'SidebarWidth': 0,
    }
    layout['.']['icvp'] = {
        'viewOptionsVersion': 1,
        'backgroundType': 2,
        'backgroundColorRed': 1.0,
        'backgroundColorGreen': 1.0,
        'backgroundColorBlue': 1.0,
        'backgroundImageAlias': background,
        'arrangeBy': 'none',
        'showIconPreview': False,
        'showItemInfo': False,
        'labelOnBottom': True,
        'iconSize': 88.0,
        'textSize': 13.0,
        'gridOffsetX': 0.0,
        'gridOffsetY': 0.0,
        'gridSpacing': 100.0,
        'scrollPositionX': 0.0,
        'scrollPositionY': 0.0,
    }
    layout['LidSleep.app']['Iloc'] = (160, 207)
    layout['Applications']['Iloc'] = (480, 207)
    # Keep packaging resources outside the installation layout even with hidden files shown.
    layout['.background']['Iloc'] = (160, 900)
    layout['.VolumeIcon.icns']['Iloc'] = (480, 900)
