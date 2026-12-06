extends SceneTree

## 临时工具：扫描 PNG，统计"沙漠色"占比，用于在无元数据的图集里定位埃及素材。
## 用法：godot --headless --path <proj> --script res://tools/_tmp_scan_color.gd -- <src_dir>

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit()
		return
	var src: String = args[0]
	var d := DirAccess.open(src)
	var files: PackedStringArray = []
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.to_lower().ends_with(".png"):
			files.append(fn)
		fn = d.get_next()
	d.list_dir_end()

	var rows: Array = []
	for f in files:
		var img := Image.load_from_file(src.path_join(f))
		if img == null:
			continue
		var w := img.get_width()
		var h := img.get_height()
		if maxi(w, h) < 1500:
			continue
		img.convert(Image.FORMAT_RGBA8)
		var step := maxi(1, int(maxf(w, h) / 128.0))
		var sand := 0
		var opaque := 0
		var total := 0
		var y := 0
		while y < h:
			var x := 0
			while x < w:
				var c := img.get_pixel(x, y)
				total += 1
				if c.a > 0.5:
					opaque += 1
					# 沙漠/砂岩：偏暖，红>绿>蓝
					if c.r > 0.45 and c.r > c.g and c.g > c.b * 1.05 and (c.r - c.b) > 0.10:
						sand += 1
				x += step
			y += step
		var ratio := float(sand) / maxf(1.0, float(total))
		rows.append({"f": f, "w": w, "h": h, "sand": ratio, "opaque": float(opaque) / maxf(1.0, float(total))})

	rows.sort_custom(func(a, b): return a["sand"] > b["sand"])
	for i in mini(30, rows.size()):
		var r: Dictionary = rows[i]
		print("sand=%.3f opaque=%.2f %dx%d %s" % [r["sand"], r["opaque"], r["w"], r["h"], r["f"]])
	quit()
