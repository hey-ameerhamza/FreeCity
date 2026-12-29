extends SceneTree
## Draws the app icon (asphalt tile, painted F with one yellow bar) and packs a
## multi-size .ico. godot --headless --path game -s res://tools/make_icon.gd
func _init() -> void:
	var S := 1024
	var im := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var bars := [[Rect2(300, 210, 140, 604), Color("f2efe6")], [Rect2(300, 210, 450, 140), Color("f2efe6")], [Rect2(480, 455, 200, 130), Color("f4b62c")]]
	for y in S:
		for x in S:
			var p := Vector2(x + .5, y + .5)
			var q := (p - Vector2(512, 512)).abs() - Vector2(512 - 190, 512 - 190)
			if Vector2(maxf(q.x, 0), maxf(q.y, 0)).length() > 190: continue
			var c := Color("1b2024")
			for b: Array in bars: if (b[0] as Rect2).has_point(p): c = b[1]
			im.set_pixel(x, y, c)
	var blobs: Array[PackedByteArray] = []
	var sizes := [256, 128, 64, 48, 32, 16]
	for s: int in sizes:
		var c := im.duplicate() as Image
		c.resize(s, s, Image.INTERPOLATE_LANCZOS)
		if s == 256: c.save_png("res://assets/icon.png")
		blobs.append(c.save_png_to_buffer())
	var f := FileAccess.open("res://assets/icon.ico", FileAccess.WRITE)
	f.store_16(0); f.store_16(1); f.store_16(sizes.size())
	var at := 6 + 16 * sizes.size()
	for i in sizes.size():
		f.store_8(sizes[i] % 256); f.store_8(sizes[i] % 256); f.store_16(0); f.store_16(1); f.store_16(32)
		f.store_32(blobs[i].size()); f.store_32(at)
		at += blobs[i].size()
	for b in blobs: f.store_buffer(b)
	quit()
