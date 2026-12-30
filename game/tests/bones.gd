extends SceneTree
func _init() -> void:
	var r: Node = load("res://assets/characters/marcus.glb").instantiate()
	var k: Skeleton3D = r.find_children("*", "Skeleton3D", true, false)[0]
	for i in k.get_bone_count(): print(i, " ", k.get_bone_name(i), " <", k.get_bone_name(k.get_bone_parent(i)) if k.get_bone_parent(i) >= 0 else "", " ", k.get_bone_global_rest(i).origin.snapped(Vector3.ONE * .001))
	for m: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		var mt := m.mesh.surface_get_material(0) as BaseMaterial3D
		print(m.name, " ", m.mesh.get_surface_count(), " rough ", mt.roughness, " nrm ", mt.normal_enabled, " tex ", mt.albedo_texture.get_size() if mt.albedo_texture else null)
	for v: String in ["coupe"]:
		var c: Node = load("res://assets/vehicles/%s.glb" % v).instantiate()
		for m: Node3D in c.find_children("*", "Node3D", true, false): print(m.name, " ", m.transform, " ", (m as MeshInstance3D).mesh.get_aabb() if m is MeshInstance3D else "")
	quit()
