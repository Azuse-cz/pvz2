class_name EntityFactory
extends RefCounted

## 实体工厂：**查表 -> 实例化预制体 -> 注入上下文**。
##
## 它不再"组装"组件 —— 组件已经在预制体里摆好了。
## 工厂只做三件事：
##   1. 启动时扫描数据目录，建立 id -> Resource 的索引；
##   2. 按 id 找到预制体并 instantiate；
##   3. 注入 data / ctx / 格位，挂进场景、登记到注册表。
##
## 于是"加一种植物"的完整流程是：
##   1. 复制一个植物预制体，改组件参数（或加减组件）；
##   2. 在 game/data/plants/ 下新建一个 PlantData，id 填好、prefab 拖过去；
##   3. 完成 —— 不需要改任何代码。

const PLANT_DATA_DIR := "res://game/data/plants"
const ZOMBIE_DATA_DIR := "res://game/data/zombies"
const PROJECTILE_DATA_DIR := "res://game/data/projectiles"

var ctx: BattleContext = null

var _plant_datas: Dictionary[StringName, PlantData] = {}
var _zombie_datas: Dictionary[StringName, ZombieData] = {}
var _projectile_datas: Dictionary[StringName, ProjectileData] = {}


# ------------------------------------------------------------------
# 数据加载
# ------------------------------------------------------------------

## 扫描数据目录并建立索引。ctx.setup() 里调用一次。
func load_all() -> void:
	_scan_dir(PLANT_DATA_DIR, _plant_datas)
	_scan_dir(ZOMBIE_DATA_DIR, _zombie_datas)
	_scan_dir(PROJECTILE_DATA_DIR, _projectile_datas)
	if _plant_datas.is_empty():
		push_error("没有加载到任何植物数据：%s" % PLANT_DATA_DIR)
	if _projectile_datas.is_empty():
		push_error("没有加载到任何投射物数据：%s" % PROJECTILE_DATA_DIR)


func _scan_dir(dir_path: String, out: Dictionary) -> void:
	var names := ResourceLoader.list_directory(dir_path)
	if names.is_empty():
		var dir := DirAccess.open(dir_path)
		if dir == null:
			push_error("数据目录不存在：%s" % dir_path)
			return
		names = dir.get_files()
	for entry in names:
		var file := String(entry).trim_suffix(".remap")
		if not (file.ends_with(".tres") or file.ends_with(".res")):
			continue
		var res := load(dir_path.path_join(file))
		if res == null:
			push_error("加载失败：%s/%s" % [dir_path, file])
			continue
		if res is CharacterData:
			var data := res as CharacterData
			if data.id == &"":
				push_error("数据缺少 id：%s/%s" % [dir_path, file])
				continue
			out[data.id] = data
		elif res is ProjectileData:
			var pdata := res as ProjectileData
			if pdata.id == &"":
				push_error("投射物数据缺少 id：%s/%s" % [dir_path, file])
				continue
			out[pdata.id] = pdata


func get_plant_data(id: StringName) -> PlantData:
	return _plant_datas.get(id)


func get_zombie_data(id: StringName) -> ZombieData:
	return _zombie_datas.get(id)


func get_projectile_data(id: StringName) -> ProjectileData:
	return _projectile_datas.get(id)


func plant_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for k in _plant_datas.keys():
		out.append(k)
	return out


func zombie_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for k in _zombie_datas.keys():
		out.append(k)
	return out


# ------------------------------------------------------------------
# 创建
# ------------------------------------------------------------------

func create_plant(plant_id: StringName, cell: Vector2i) -> PlantBase:
	var data := get_plant_data(plant_id)
	if data == null:
		push_error("未注册的植物 id：%s（检查 game/data/plants/）" % plant_id)
		return null
	if data.prefab == null:
		push_error("植物数据 %s 没有配置 prefab" % plant_id)
		return null
	if ctx.board.has_plant(cell):
		return null

	var p := data.prefab.instantiate() as PlantBase
	if p == null:
		push_error("植物预制体根节点不是 PlantBase：%s" % data.prefab.resource_path)
		return null

	p.name = "Plant_%s_%d_%d" % [plant_id, cell.x, cell.y]
	p.data = data
	# add_child 触发 _ready -> 收集并 bind 预制体里的组件
	ctx.entity_root.add_child(p)
	p.spawn(ctx, cell)
	p.global_position = ctx.grid.cell_plant_point(cell)

	ctx.registry.add(p)
	ctx.stats.plants_planted += 1
	return p


func create_zombie(zombie_id: StringName, line: int, start_x: float = -1.0) -> ZombieBase:
	var data := get_zombie_data(zombie_id)
	if data == null:
		push_error("未注册的僵尸 id：%s（检查 game/data/zombies/）" % zombie_id)
		return null
	if data.prefab == null:
		push_error("僵尸数据 %s 没有配置 prefab" % zombie_id)
		return null

	var z := data.prefab.instantiate() as ZombieBase
	if z == null:
		push_error("僵尸预制体根节点不是 ZombieBase：%s" % data.prefab.resource_path)
		return null

	z.name = "Zombie_%s_%d" % [zombie_id, Engine.get_physics_frames()]
	z.data = data
	ctx.entity_root.add_child(z)
	z.spawn(ctx, Vector2i(ctx.grid.columns, line))

	var x := ctx.grid.lawn_right() + 30.0 if start_x < 0.0 else start_x
	z.global_position = Vector2(x, ctx.grid.line_center_y(line) + ctx.grid.cell_size.y * 0.26)

	ctx.registry.add(z)
	ctx.stats.zombies_spawned += 1
	return z

