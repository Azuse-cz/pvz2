extends SceneTree

## 临时工具：把资产目录里的 PNG 拼成缩略图联系表，便于人工辨认。
## 用法：godot --headless --path <proj> --script res://tools/_tmp_contact_sheet.gd -- <src_dir> <out_dir>

const CELL := 120
const COLS := 10
const ROWS := 10
const GAP := 4

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("need src_dir out_dir")
		quit()
		return
	var src: String = args[0]
	var out: String = args[1]
	DirAccess.make_dir_recursive_absolute(out)

	var files: PackedStringArray = []
	var d := DirAccess.open(src)
	if d == null:
		print("cannot open ", src)
		quit()
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.to_lower().ends_with(".png"):
			files.append(fn)
		fn = d.get_next()
	d.list_dir_end()
	files.sort()

	var per_sheet := COLS * ROWS
	var sheet_count := int(ceil(float(files.size()) / per_sheet))
	var index_lines: PackedStringArray = []

	for s in sheet_count:
		var img := Image.create(COLS * (CELL + GAP), ROWS * (CELL + GAP), false, Image.FORMAT_RGBA8)
		img.fill(Color(0.15, 0.16, 0.18, 1.0))
		for k in per_sheet:
			var fi := s * per_sheet + k
			if fi >= files.size():
				break
			var path := src.path_join(files[fi])
			var src_img := Image.load_from_file(path)
			if src_img == null:
				continue
			src_img.convert(Image.FORMAT_RGBA8)
			var ow := src_img.get_width()
			var oh := src_img.get_height()
			var scale := minf(float(CELL) / maxf(ow, 1), float(CELL) / maxf(oh, 1))
			var tw := maxi(1, int(ow * scale))
			var th := maxi(1, int(oh * scale))
			src_img.resize(tw, th, Image.INTERPOLATE_LANCZOS)
			var col := k % COLS
			var row := k / COLS
			var px := col * (CELL + GAP) + (CELL - tw) / 2
			var py := row * (CELL + GAP) + (CELL - th) / 2
			img.blit_rect(src_img, Rect2i(0, 0, tw, th), Vector2i(px, py))
			index_lines.append("%d,%d\t%s\t%dx%d" % [s, k, files[fi], ow, oh])
		var out_path := out.path_join("sheet_%02d.png" % s)
		img.save_png(out_path)
		print("wrote ", out_path, " ", img.get_width(), "x", img.get_height())

	var f := FileAccess.open(out.path_join("index.txt"), FileAccess.WRITE)
	for line in index_lines:
		f.store_line(line)
	f.close()
	print("total files ", files.size(), " sheets ", sheet_count)
	quit()
