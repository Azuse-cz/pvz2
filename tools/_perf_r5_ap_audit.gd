extends Node

## R5 · T37 AnimationPlayer 逐实例归因（开发期探针，不进游戏）。
##
## 回答 R4 T34 遗留的问题：禁用全部 AP 后帧时间 16.03 → 6.25ms（≈9.8ms），
## 但这 266 个 active AP **到底属于谁**，R4 没有逐个查证（当时的"全在植物侧"是推断）。
##
## 本探针做三件事：
##   1. **逐实例清单**：NodePath、所属实体类型、active / is_playing / 当前动画 /
##      autoplay / speed_scale / process_mode、动画资源、轨道数与类型分布、
##      **是否真的在推进**（两次采样 current_animation_position 是否变化）；
##   2. **分组统计**：按"所属实体类别 + 路径模式"聚合，不预设分类；
##   3. **隔离测量**：no_tick 基线下，逐组禁用 AP，各采样 3 次长窗（≥25 帧）。
##
## 运行（单独跑，不要与其它 Godot 进程并行）：
##   "D:/godot/本体/Godot_v4.7-stable_win64_console.exe" --path . res://tools/_perf_r5_ap_audit.tscn
## 环境变量：PERF_R5_N=1000  PERF_R5_S=2.5  PERF_R5_MIN_FRAMES=25  PERF_R5_REPS=3

const ZOMBIE_ID := &"zombie_basic"
const PLANT_ID := &"sunflower"
const ZOMBIE_SPACING := 44.0

var _battle: Node = null
var _ctx: BattleContext = null
var _records: Array = []


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	print("== R5 T37 AnimationPlayer 归因 %s ==" % Time.get_datetime_string_from_system())
	_battle = load("res://scenes/battle.tscn").instantiate()
	add_child(_battle)
	_battle.set_process_unhandled_input(false)
	await get_tree().process_frame
	_ctx = _battle.ctx
	_battle.start_battle([&"sunflower"] as Array[StringName])
	await get_tree().process_frame
	_battle.set_process(false)

	var n := 1000
	if OS.has_environment("PERF_R5_N"):
		n = maxi(1, int(OS.get_environment("PERF_R5_N")))
	await _setup(n)
	# no_tick：停逻辑，只留引擎驱动的动画/绘制/物理
	_ctx.set_physics_process(false)
	for i in 4:
		await get_tree().process_frame

	await _audit()
	await _isolation()

	print("\n== done ==")
	get_tree().quit(0)


# ------------------------------------------------------------------
# 1) 逐实例审计
# ------------------------------------------------------------------

func _audit() -> void:
	print("\n---- 逐实例审计（no_tick，节点计数只针对 battle 场景根）----")
	var all := _battle.find_children("*", "AnimationPlayer", true, false)
	_records.clear()
	# 两次采样位置，判断"是否真的在推进"
	var pos_a: Array = []
	for ap in all:
		var pl := ap as AnimationPlayer
		# 没有当前动画时读位置会刷引擎错误：先判 is_playing + 动画名
		pos_a.append(pl.current_animation_position if (pl.is_playing() and pl.current_animation != "") else -1.0)
	for i in 3:
		await get_tree().process_frame
	var groups: Dictionary = {}
	var active := 0
	var playing := 0
	var advancing := 0
	for idx in all.size():
		var ap := all[idx] as AnimationPlayer
		var rec: Dictionary = _describe(ap, pos_a[idx])
		_records.append(rec)
		if bool(rec["active"]):
			active += 1
		if bool(rec["playing"]):
			playing += 1
		if bool(rec["advancing"]):
			advancing += 1
		var key: String = String(rec["group"])
		if not groups.has(key):
			groups[key] = {"count": 0, "active": 0, "playing": 0, "advancing": 0, "paths": []}
		var g: Dictionary = groups[key]
		g["count"] = int(g["count"]) + 1
		if bool(rec["active"]):
			g["active"] = int(g["active"]) + 1
		if bool(rec["playing"]):
			g["playing"] = int(g["playing"]) + 1
		if bool(rec["advancing"]):
			g["advancing"] = int(g["advancing"]) + 1
		var arr: Array = g["paths"]
		if arr.size() < 3:
			arr.append(String(rec["path"]))
	print("   总计 AP=%d  active=%d  is_playing=%d  实际推进=%d" % [
		all.size(), active, playing, advancing])
	print("   分组：")
	var keys: Array = groups.keys()
	keys.sort()
	for k in keys:
		var g: Dictionary = groups[k]
		print("     %-28s 数量=%4d active=%4d playing=%4d 推进=%4d  例：%s" % [
			String(k), int(g["count"]), int(g["active"]), int(g["playing"]),
			int(g["advancing"]), String((g["paths"] as Array)[0] if (g["paths"] as Array).size() > 0 else "")])
	_write_json()
	# 证明纯 GPU 路径不依赖 AP
	var z_no_ap := 0
	var z_total := 0
	var p_no_ap := 0
	var p_total := 0
	for e in _ctx.registry.all():
		if e is ZombieBase:
			z_total += 1
			var zv: VisualComponent = (e as ZombieBase).visual
			if zv != null and zv._sa and zv._art_ap == null:
				z_no_ap += 1
		elif e is PlantBase:
			p_total += 1
			var pv: VisualComponent = (e as PlantBase).visual
			if pv != null and pv._sa and pv._art_ap == null:
				p_no_ap += 1
	print("   纯 GPU 证明：僵尸 %d/%d 走 standalone 且无主 AP；植物 %d/%d 同样" % [
		z_no_ap, z_total, p_no_ap, p_total])


func _describe(ap: AnimationPlayer, pos_before: float) -> Dictionary:
	var path := String(_battle.get_path_to(ap))
	var owner_node := ap.get_parent()
	var kind := "unknown"
	var entity_kind := ""
	var depth := 0
	while owner_node != null and depth < 12:
		if owner_node is ZombieBase:
			kind = "zombie"
			entity_kind = String((owner_node as ZombieBase).data.id) if (owner_node as ZombieBase).data != null else ""
			break
		if owner_node is PlantBase:
			kind = "plant"
			entity_kind = String((owner_node as PlantBase).data.id) if (owner_node as PlantBase).data != null else ""
			break
		if owner_node is EntityBase:
			kind = "other_entity"
			break
		owner_node = owner_node.get_parent()
		depth += 1
	if kind == "unknown":
		if path.find("HUD") >= 0 or path.find("UI") >= 0:
			kind = "ui"
		elif path.find("Stage") >= 0 or path.find("Backdrop") >= 0:
			kind = "stage"
		else:
			kind = "unowned"
	# 路径模式：去掉数字后缀，便于分组
	var pattern := _pattern(path)
	var group := "%s | %s" % [kind, pattern]
	# 轨道统计
	var lib_names: Array = []
	var tracks := 0
	var ttypes: Dictionary = {}
	for lib in ap.get_animation_library_list():
		var libobj: AnimationLibrary = ap.get_animation_library(lib)
		if libobj == null:
			continue
		for an in libobj.get_animation_list():
			lib_names.append(String(an))
			var a: Animation = libobj.get_animation(an)
			if a == null:
				continue
			tracks += a.get_track_count()
			for t in a.get_track_count():
				var tt := int(a.track_get_type(t))
				ttypes[tt] = int(ttypes.get(tt, 0)) + 1
	var playing: bool = ap.is_playing()
	var has_anim: bool = playing and ap.current_animation != ""
	var pos_after: float = ap.current_animation_position if has_anim else -1.0
	var rec := {
		"path": path,
		"group": group,
		"kind": kind,
		"entity_id": entity_kind,
		"scene": String(ap.owner.scene_file_path) if ap.owner != null and ap.owner.scene_file_path != "" else "",
		"active": ap.active,
		"playing": playing,
		"anim": String(ap.current_animation),
		"autoplay": String(ap.autoplay),
		"speed_scale": ap.speed_scale,
		"process_mode": ap.process_mode,
		"callback_mode": ap.callback_mode_process,
		"advancing": has_anim and pos_before >= 0.0 and absf(pos_after - pos_before) > 0.000001,
		"animations": lib_names.size(),
		"tracks": tracks,
		"track_types": _tt_text(ttypes),
	}
	return rec


func _tt_text(d: Dictionary) -> String:
	var names := {0: "value", 1: "method", 2: "bezier", 3: "audio", 4: "anim", 5: "pos2d", 6: "rot2d", 7: "scale2d", 8: "blend", 9: "disp", 10: "pos3d", 11: "rot3d", 12: "scale3d", 13: "xform3d"}
	var out: Array = []
	for k in d.keys():
		out.append("%s=%d" % [String(names.get(int(k), String(k))), int(d[k])])
	out.sort()
	return ",".join(out)


static func _pattern(path: String) -> String:
	var parts := path.split("/")
	var out: Array = []
	for p in parts:
		var s := String(p)
		s = s.trim_suffix("Zombie_basic_0")
		# 去掉纯数字/带大编号的段，避免 1000 个实例各成一类
		if s.is_valid_int():
			continue
		if s.find("_") >= 0:
			var idx := s.rfind("_")
			var tail := s.substr(idx + 1)
			if tail.is_valid_int():
				s = s.substr(0, idx) + "_*"
		out.append(s)
	return "/".join(out)


func _write_json() -> void:
	var dir := "res://docs/reports"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var f := FileAccess.open(dir + "/AP_AUDIT_R5_20261129.json", FileAccess.WRITE)
	if f == null:
		print("   !! JSON 写入失败：%s" % dir)
		return
	f.store_string(JSON.stringify(_records, "  "))
	f.close()
	print("   逐实例清单写入 res://docs/reports/AP_AUDIT_R5_20261129.json（%d 条）" % _records.size())


# ------------------------------------------------------------------
# 2) 分组隔离测量
# ------------------------------------------------------------------

func _isolation() -> void:
	var reps: int = maxi(1, int(OS.get_environment("PERF_R5_REPS"))) if OS.has_environment("PERF_R5_REPS") else 3
	print("\n---- 隔离测量（no_tick 基线，每组 %d 次长窗）----" % reps)
	var kinds := ["<all>", "zombie", "plant", "ui", "stage", "unowned", "other_entity"]
	var results: Dictionary = {}
	for k in kinds:
		results[k] = []
	# 恢复全部 AP
	for ap in _battle.find_children("*", "AnimationPlayer", true, false):
		(ap as AnimationPlayer).active = true
	for r in reps:
		for k in kinds:
			# 每次先全部启用，再只禁用目标组（避免 cumulative 污染）
			_set_all_active()
			if String(k) != "<all>":
				_set_kind_active(String(k), false)
			await _sample(0.3, 1)
			var s := await _sample(_secs(), _min_frames())
			var cnt := _count_state()
			(results[k] as Array).append(float(s["avg"]) / 1000.0)
			print("   rep%d %-14s %7.2f ms  p50=%7.2f -> %4.0f fps  (AP active=%d playing=%d 推进=%d)" % [
				r, String(k), float(s["avg"]) / 1000.0, float(s["p50"]) / 1000.0,
				float(s["fps"]), int(cnt[0]), int(cnt[1]), int(cnt[2])])
	print("   -- 汇总（ms/帧）--")
	for k in kinds:
		var vals: Array = results[k]
		print("   %-14s avg=%7.2f p50=%7.2f min=%7.2f max=%7.2f" % [
			String(k), _avg(vals), _pct(vals, 0.5), _min_val(vals), _max_val(vals)])
	_set_all_active()


func _set_all_active() -> void:
	for ap in _battle.find_children("*", "AnimationPlayer", true, false):
		(ap as AnimationPlayer).active = true


func _set_kind_active(kind: String, active: bool) -> void:
	for rec in _records:
		if String(rec["kind"]) == kind:
			var node := _battle.get_node_or_null(NodePath(String(rec["path"])))
			if node is AnimationPlayer:
				(node as AnimationPlayer).active = active


func _count_state() -> Array:
	var a := 0
	var p := 0
	var adv := 0
	for ap in _battle.find_children("*", "AnimationPlayer", true, false):
		var player := ap as AnimationPlayer
		if player.active:
			a += 1
		if player.is_playing():
			p += 1
			if player.current_animation_position > 0.0:
				adv += 1
	return [a, p, adv]


# ------------------------------------------------------------------

func _setup(n: int) -> void:
	var right: float = _ctx.grid.lawn_right()
	var lines: int = _ctx.grid.rows
	for entry in (_ctx.level.pre_plants if _ctx.level != null else []):
		if entry != null:
			_ctx.spawn_plant(entry.plant_id, entry.cell, false)
	for i in n:
		_ctx.spawn_zombie(ZOMBIE_ID, (i % lines) + 1, right + 60.0 + float(i / lines) * ZOMBIE_SPACING)
	for i in 6:
		await get_tree().process_frame
	print("   负载：植物=%d 僵尸=%d" % [
		_ctx.registry.count_kind(GameEnums.KIND_PLANT),
		_ctx.registry.count_kind(GameEnums.KIND_ZOMBIE)])


func _secs() -> float:
	return maxf(0.5, float(OS.get_environment("PERF_R5_S"))) if OS.has_environment("PERF_R5_S") else 2.5


func _min_frames() -> int:
	return maxi(1, int(OS.get_environment("PERF_R5_MIN_FRAMES"))) if OS.has_environment("PERF_R5_MIN_FRAMES") else 25


func _sample(seconds: float, min_frames: int) -> Dictionary:
	var dt_us: Array = []
	var t0 := Time.get_ticks_usec()
	var t_end := t0 + int(seconds * 1e6)
	var hard := t0 + int(25.0 * 1e6)
	var prev := t0
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dt_us.append(float(now - prev))
		prev = now
		if now >= hard:
			break
		if now >= t_end and dt_us.size() >= min_frames:
			break
	return {"frames": dt_us.size(), "avg": _avg(dt_us), "p50": _pct(dt_us, 0.5), "fps": 1e6 / maxf(_avg(dt_us), 1.0)}


func _avg(a: Array) -> float:
	var s := 0.0
	for v in a:
		s += float(v)
	return s / maxf(a.size(), 1)


func _pct(a: Array, p: float) -> float:
	var b := a.duplicate()
	b.sort()
	if b.is_empty():
		return 0.0
	return float(b[clampi(int(float(b.size()) * p), 0, b.size() - 1)])


func _min_val(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var m := float(a[0])
	for v in a:
		m = minf(m, float(v))
	return m


func _max_val(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var m := float(a[0])
	for v in a:
		m = maxf(m, float(v))
	return m
