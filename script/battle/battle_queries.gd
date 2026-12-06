class_name BattleQueries
extends RefCounted

## 战斗的**只读查询**（"问"）：有没有目标 / 谁挡在前面 / 子弹打中谁 / 啃到哪一株。
##
## 与 `BattleContext`（"做"：生成、扣血、移除、结算）分开，目的只有一个：
## **打开文件就能看出哪些接口会改世界**。这里全部只读 —— 不创建、不销毁、不写实体字段。
##
## 不持有可写玩法状态：`grid / registry / board` 都是引用，由 `BattleContext.setup()` 注入一次。
## 所以本类可以脱离场景树单独构造（填假 grid / 假 registry 即可测一条索敌规则）。

var grid: BattleGrid = null
var registry: EntityRegistry = null
var board: BattleBoard = null


func setup(p_grid: BattleGrid, p_registry: EntityRegistry, p_board: BattleBoard) -> void:
	grid = p_grid
	registry = p_registry
	board = p_board


## 同一行前方是否有敌对目标（植物判断该不该开火）。
func has_target_in_row(shooter: CharacterBase, range_cells: int) -> bool:
	# 1) 物理盒：植物的索敌 HitBox（形状由 FireComponent 按射程配置）
	if shooter.hit_box != null and shooter.age > BattleContext.BOX_WARMUP:
		for hb in shooter.hit_box.query_hurt_boxes():
			var c := hb.owner_entity as CharacterBase
			if c == null or not is_instance_valid(c) or not c.is_targetable():
				continue
			if not GameEnums.is_hostile(c.faction, shooter.faction):
				continue
			if c.line != shooter.line:
				continue
			return true
		# 盒子形状只覆盖草坪内 —— 查不到**不能**直接判"没有目标"，
		# 僵尸还没进场（草坪外）时投手也得能瞄准，继续走数学兜底。

	# 2) 兜底：按行 + x 距离（盒子没配/刚生成/目标在草坪外）
	# range_cells = 0 表示整行（含草坪外），不再被草坪右缘截断；
	# 以前 max_x 被 lawn_right 卡住 → 僵尸在草坪外时投手永远"没有目标"。
	var max_x := INF
	if range_cells > 0:
		max_x = shooter.global_position.x + range_cells * grid.cell_size.x
	for e in registry.on_line(shooter.line):
		if e == null or not is_instance_valid(e):
			continue
		if not (e is CharacterBase):
			continue
		var c := e as CharacterBase
		if not c.is_targetable():
			continue
		if not GameEnums.is_hostile(c.faction, shooter.faction):
			continue
		var x := c.global_position.x
		if x > shooter.global_position.x and x <= max_x:
			return true
	return false


## 挡在前面的目标（僵尸判断该不该啃）。只看当前格与左邻格 —— 这是 PvZ 的格子语义，
## 比“扫一遍全世界再 filter”便宜几个数量级。
func find_blocking_target(actor: CharacterBase, reach: float) -> CharacterBase:
	var cell := grid.cell_at(actor.global_position)
	for dx in [0, -1]:
		var p := board.plant_at(Vector2i(cell.x + dx, actor.line))
		if p == null or not is_instance_valid(p) or not p.is_targetable() or not p.melee_selectable:
			continue
		if not GameEnums.is_hostile(p.faction, actor.faction):
			continue
		if absf(actor.global_position.x - p.global_position.x) <= reach:
			return p
	return null


## 投射物命中检测：**完全交给引擎物理** —— 查询子弹 HitBox 当前 overlap 的
## 敌方 HurtBox（参考 PVZ-Godot dream：命中是物理的事，不自研数学距离判定）。
## 物理盒 overlap 至少一帧才建立：子弹连续飞行逼近目标时早已建立，
## 出生第一帧查不到就下一帧再查（直线弹），落地弹到达终点前已在目标身体内。
func projectile_hit_test(p: ProjectileBase) -> ZombieBase:
	if p.data == null or p.hit_box == null:
		return null
	# 大招锁定弹：目标还活着时只认它；目标死亡/失效后自动解除锁（对应 targetLocked）。
	var locked: CharacterBase = null
	if p.lock_target and p.track_target != null and is_instance_valid(p.track_target) \
			and p.track_target.is_targetable():
		locked = p.track_target
	var best: ZombieBase = null
	for hb in p.hit_box.query_hurt_boxes():
		var c := hb.owner_entity as ZombieBase
		if c == null or not is_instance_valid(c) or not c.is_targetable():
			continue
		if not GameEnums.is_hostile(c.faction, p.source_faction):
			continue
		if p.same_lane_only and c.line != p.line:
			continue
		if locked != null and c != locked:
			continue
		if best == null or c.global_position.x < best.global_position.x:
			best = c
	return best


## 僵尸啃食：从 HitBox 重叠的 HurtBox 里挑"最靠右的"植物
## （僵尸从右往左走，最靠右的才是先啃到的那一株）。
func find_plant_in_hitbox(hit_box: HitBox, faction: int) -> PlantBase:
	if hit_box == null:
		return null
	var hit_owner := hit_box.owner_entity as CharacterBase
	var line := hit_owner.line if hit_owner != null else -1
	var best: PlantBase = null
	for hb in hit_box.query_hurt_boxes():
		var c := hb.owner_entity as PlantBase
		if c == null or not is_instance_valid(c) or not c.is_targetable() or not c.melee_selectable:
			continue
		if not GameEnums.is_hostile(c.faction, faction):
			continue
		if line > 0 and c.line != line:
			continue
		if best == null or c.global_position.x > best.global_position.x:
			best = c
	return best
