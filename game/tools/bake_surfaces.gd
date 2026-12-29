extends SceneTree
## Packs Surfaces.LIST into BC1/BC3 texture arrays.
## godot --headless --path game -s tools/bake_surfaces.gd
func _init() -> void:
	for kind: String in ["albedo", "normal"]:
		var imgs: Array[Image] = []
		for s: Array in Surfaces.LIST:
			var img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/%s/%s.jpg" % [s[1], kind]))
			img.convert(Image.FORMAT_RGB8)
			img.resize(1024, 1024, Image.INTERPOLATE_LANCZOS)
			img.generate_mipmaps(kind == "normal")
			img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_GENERIC)
			imgs.append(img)
		var arr := Texture2DArray.new()
		var err := arr.create_from_images(imgs)
		print(kind, " layers=", imgs.size(), " fmt=", imgs[0].get_format(), " err=", err, " save=", ResourceSaver.save(arr, "res://assets/surfaces_%s.res" % kind, ResourceSaver.FLAG_COMPRESS))
	quit()
