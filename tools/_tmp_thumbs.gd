extends SceneTree

## 临时工具：把指定 PNG 缩放到便于查看的尺寸。
## 用法：--script res://tools/_tmp_thumbs.gd -- <src_dir> <out_dir> <max_side> [name1,name2,...]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		quit()
		return
	var src: String = args[0]
	var out: String = args[1]
	var max_side := int(args[2])
	DirAccess.make_dir_recursive_absolute(out)
	var wanted: PackedStringArray = []
	if args.size() > 3:
		wanted = args[3].split(",")

	var files: PackedStringArray = []
	var d := DirAccess.open(src)
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.to_lower().ends_with(".png"):
			files.append(fn)
		fn = d.get_next()
	d.list_dir_end()

	for f in files:
		if not wanted.is_empty() and not (f in wanted):
			continue
		var img := Image.load_from_file(src.path_join(f))
		if img == null:
			continue
		img.convert(Image.FORMAT_RGBA8)
		var w := img.get_width()
		var h := img.get_height()
		var s := minf(float(max_side) / maxf(w, h), 1.0)
		if s < 1.0:
			img.resize(maxi(1, int(w * s)), maxi(1, int(h * s)), Image.INTERPOLATE_LANCZOS)
		var p := out.path_join(f.get_basename() + ".png")
		img.save_png(p)
		print("thumb ", p, " ", img.get_width(), "x", img.get_height())
	quit()
