"""Finder uses real icons. Only the landscape and crop selection are artwork."""

format = "UDZO"
compression_level = 9
files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
# Hiding the extension would add FinderInfo to the already-signed bundle.
background = defines["art"]
window_rect = ((180, 120), (660, 450))
icon_locations = {"Still.app": (204, 201), "Applications": (456, 201)}
icon_size = 136
text_size = 15
default_view = "icon-view"
show_toolbar = False
show_status_bar = False
show_sidebar = False
show_pathbar = False
show_icon_preview = False
arrange_by = None
