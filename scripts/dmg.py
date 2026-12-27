# dmgbuild settings. Coordinates are Finder points measured from top left.
format = "ULFO"
filesystem = "APFS"
size = "96m"
files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
background = defines["background"]
window_rect = ((180, 160), (600, 410))
icon_locations = {"Occulter.app": (150, 140), "Applications": (450, 140)}
icon_size = 112
text_size = 14
