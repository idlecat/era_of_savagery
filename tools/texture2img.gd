## Convert a texture (DDS, PNG, JPG) to a JPG or PNG (by out's extension) at most `max` px
## wide, for models brought in from outside (tools/import_0ad.sh): Godot reads DDS, Blender 5
## no longer does. A baked sprite is a hundred-odd pixels, so 512 is plenty.
##   godot --headless --script res://tools/texture2img.gd -- in.dds out.jpg [max]
extends SceneTree

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var img := Image.new()
	var bytes := FileAccess.get_file_as_bytes(a[0])
	var err: int
	match a[0].get_extension().to_lower():
		"dds": err = img.load_dds_from_buffer(bytes)
		"png": err = img.load_png_from_buffer(bytes)
		_: err = img.load_jpg_from_buffer(bytes)
	if err != OK:
		printerr("texture2img: can't read %s (%s)" % [a[0], error_string(err)])
		quit(1)
		return
	if img.is_compressed(): img.decompress()
	img.clear_mipmaps()
	var mx := int(a[2]) if a.size() > 2 else 512
	if img.get_width() > mx: img.resize(mx, maxi(1, img.get_height() * mx / img.get_width()), Image.INTERPOLATE_LANCZOS)
	img.convert(Image.FORMAT_RGB8) # (opaque: 0 A.D. keeps the player colour mask in the alpha)
	var ok: int = img.save_jpg(a[1], 0.88) if a[1].get_extension().to_lower() == "jpg" else img.save_png(a[1])
	quit(0 if ok == OK else 1)
