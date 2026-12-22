extends RefCounted
## A planted fault: `:=` takes its type from a Dictionary value, which is a Variant.


func total(d: Dictionary) -> int:
	var n := d["n"]
	return n
