extends RefCounted
## A source the asset check scans: each path below is on disk with exactly this case.

const NOTE := "res://tests/fixtures/Mixed_Case.txt"
const PICTURE := "res://tests/fixtures/assets/dot.svg"
## A name built from an id: the scan stops at the % and checks the folder.
const BUILT := "res://tests/fixtures/assets/dot_%s.svg"
