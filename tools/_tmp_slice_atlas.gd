extends SceneTree

## 临时工具：按 SubTexture 表从图集精确切图。
## 用法：--script res://tools/_tmp_slice_atlas.gd -- <atlas_png> <slices_json> <out_dir>

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		print("need atlas slices out")
		quit()
		return
	var atlas_path: String = args[0]
	var json_path: String = args[1]
	var out_dir: String = args[2]
	DirAccess.make_dir_recursive_absolute(out_dir)

	var img := Image.load_from_file(atlas_path)
	if img == null:
		print("FAIL load atlas")
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)

	var txt := FileAccess.get_file_as_string(json_path)
	var data: Dictionary = JSON.parse_string(txt)
	print("atlas ", img.get_width(), "x", img.get_height(), " slices ", data["slices"].size())

	for s: Dictionary in data["slices"]:
		var x := int(s["x"]); var y := int(s["y"])
		var w := int(s["w"]); var h := int(s["h"])
		if x < 0 or y < 0 or x + w > img.get_width() or y + h > img.get_height():
			print("SKIP out of bounds ", s["name"], " ", x, ",", y, " ", w, "x", h)
			continue
		var region := img.get_region(Rect2i(x, y, w, h))
		if region.get_width() != w or region.get_height() != h:
			region.resize(w, h, Image.INTERPOLATE_NEAREST)
		var out_name: String = String(s["name"]).replace("/", "_")
		var p := out_dir.path_join(out_name + ".png")
		region.save_png(p)
		print("ok ", out_name, " ", w, "x", h)
	quit()
