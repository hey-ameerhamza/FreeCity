extends Node
## Loads every script and scene so type errors surface in one fast pass.
func _ready() -> void:
	var bad := 0
	var n := 0
	var dirs := ["res://"]
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for s in DirAccess.get_directories_at(d):
			if not s in [".godot", "assets"]: dirs.append(d.path_join(s))
		for f in DirAccess.get_files_at(d):
			if f.get_extension() in ["gd", "gdshader"]:
				n += 1
				var r := load(d.path_join(f))
				if r == null or (r is GDScript and not r.can_instantiate() and not r.is_abstract()):
					bad += 1
					print("BAD ", d.path_join(f))
	print("COMPILED %d files, %d bad" % [n, bad])
	get_tree().quit(bad)
