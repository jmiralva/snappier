# dmgbuild settings for Snappier.dmg, used by scripts/package-dmg.sh.
# dmgbuild writes the Finder window layout directly, so packaging never has to
# script Finder (which would need Automation permission).
import os.path

app = defines["app"]  # noqa: F821 (provided by dmgbuild)
root = defines["root"]  # noqa: F821

volume_name = "Snappier"
format = "UDZO"
compression_level = 9
filesystem = "HFS+"
size = None

files = [app]
symlinks = {"Applications": "/Applications"}
hide_extensions = ["Snappier.app"]

# background@2x.png next to it is picked up for Retina displays.
background = os.path.join(root, "Resources", "dmg", "background.png")

# Must match Resources/dmg/background.svg (660 x 420 points).
window_rect = ((200, 160), (660, 420))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
include_icon_view_settings = True

icon_size = 128
text_size = 13
arrange_by = None
icon_locations = {
    "Snappier.app": (170, 190),
    "Applications": (490, 190),
}
