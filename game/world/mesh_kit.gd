class_name MeshKit
extends RefCounted
## Accumulates quads into one ArrayMesh. Safe to use from worker threads.

var xf := Transform3D.IDENTITY
var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array()
var col := PackedColorArray()
var custom := PackedFloat32Array()
var idx := PackedInt32Array()
var use_custom := false

func _init(with_custom := false) -> void:
	use_custom = with_custom

func empty() -> bool:
	return idx.is_empty()

## Corners seen from outside: bottom-left, bottom-right, top-right, top-left.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0: Vector2, u1: Vector2, aux: Vector2, tint: Color, info := Color(0, 0, 0, 0)) -> void:
	var i := v.size()
	var nn := (xf.basis * (b - a).cross(d - a)).normalized()
	v.append_array([xf * a, xf * b, xf * c, xf * d])
	n.append_array([nn, nn, nn, nn])
	uv.append_array([Vector2(u0.x, u0.y), Vector2(u1.x, u0.y), Vector2(u1.x, u1.y), Vector2(u0.x, u1.y)])
	uv2.append_array([aux, aux, aux, aux])
	col.append_array([tint, tint, tint, tint])
	if use_custom:
		for k in 4: custom.append_array([info.r, info.g, info.b, info.a])
	idx.append_array([i, i + 2, i + 1, i, i + 3, i + 2])

func tri(a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, aux: Vector2, tint: Color) -> void:
	var i := v.size()
	var nn := (xf.basis * (b - a).cross(c - a)).normalized()
	v.append_array([xf * a, xf * b, xf * c])
	n.append_array([nn, nn, nn])
	uv.append_array([ua, ub, uc])
	uv2.append_array([aux, aux, aux])
	col.append_array([tint, tint, tint])
	if use_custom:
		for k in 3: custom.append_array([0, 3, 0, 0])
	idx.append_array([i, i + 2, i + 1])

## Textured box; faces is a mask: 1 +Z, 2 -Z, 4 +X, 8 -X, 16 +Y, 32 -Y
func box(lo: Vector3, hi: Vector3, layer: float, tint: Color, faces := 63, gloss := 0.0) -> void:
	var a := Vector2(layer, gloss)
	var s := hi - lo
	if faces & 1: quad(Vector3(lo.x, lo.y, hi.z), hi - Vector3(0, s.y, 0), hi, Vector3(lo.x, hi.y, hi.z), Vector2.ZERO, Vector2(s.x, s.y), a, tint)
	if faces & 2: quad(Vector3(hi.x, lo.y, lo.z), lo, Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector2.ZERO, Vector2(s.x, s.y), a, tint)
	if faces & 4: quad(Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), hi, Vector2.ZERO, Vector2(s.z, s.y), a, tint)
	if faces & 8: quad(lo, Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, hi.y, lo.z), Vector2.ZERO, Vector2(s.z, s.y), a, tint)
	if faces & 16: quad(Vector3(lo.x, hi.y, hi.z), hi, Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector2.ZERO, Vector2(s.x, s.z), a, tint)
	if faces & 32: quad(lo, Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z), Vector2.ZERO, Vector2(s.x, s.z), a, tint)

## Flat polygon facing up, UV in world metres.
func floor_poly(poly: PackedVector2Array, y: float, layer: float, tint: Color, gloss := 0.0) -> void:
	var t := Geometry2D.triangulate_polygon(poly)
	var base := v.size()
	for p in poly:
		v.append(Vector3(p.x, y, p.y))
		n.append(Vector3.UP)
		uv.append(p)
		uv2.append(Vector2(layer, gloss))
		col.append(tint)
	for k in range(0, t.size(), 3):
		var a := poly[t[k]]
		var cw := (poly[t[k + 1]] - a).cross(poly[t[k + 2]] - a) > 0.0
		idx.append_array([base + t[k], base + t[k + (1 if cw else 2)], base + t[k + (2 if cw else 1)]])

## Vertical skirt around a polygon (kerbs, embankments).
func skirt(poly: PackedVector2Array, y0: float, y1: float, layer: float, tint: Color) -> void:
	var u := 0.0
	for k in poly.size():
		var a := poly[k]
		var b := poly[(k + 1) % poly.size()]
		var l := a.distance_to(b)
		quad(Vector3(b.x, y0, b.y), Vector3(a.x, y0, a.y), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), Vector2(u + l, 0), Vector2(u, y1 - y0), Vector2(layer, 0), tint)
		u += l

func add_to(mesh: ArrayMesh, mat: Material) -> void:
	if idx.is_empty(): return
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = uv2
	a[Mesh.ARRAY_COLOR] = col
	a[Mesh.ARRAY_INDEX] = idx
	var flags := 0
	if use_custom:
		a[Mesh.ARRAY_CUSTOM0] = custom
		flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, flags)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
