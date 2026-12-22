extends Node
## Planted faults: every path here is on disk, so the project runs from source. Three of them are
## not in the exported pack.

const ICON := "res://assets/icon.svg"          # in the pack
const WORDS := "res://data/words.txt"         # not a resource Godot imports, and not in include_filter
const BANNER := "res://store/banner.svg"       # store/ has a .gdignore
const BONUS := "res://extras/bonus.svg"        # the preset's exclude_filter leaves extras/ out
